'''Hybrid rule and learned ranking for API recommendation results.'''
import json
import math
from dataclasses import dataclass
from datetime import date, datetime
from functools import lru_cache
from pathlib import Path

import joblib

import config
import content_based
import mapping
from interaction_store import behavior_profile
from schemas import RecommendationOut, SectionsOut
from service import _josa, diversify, format_distance, timing_reason


RULE_WEIGHT = 0.65
CONTENT_WEIGHT = 0.35

# 추천 이유 문구에 행동 근거를 붙이는 기준. 유사도는 문자 n-gram 코사인이라
# 제목이 절반쯤 겹쳐야 0.3 을 넘고, 선호도는 카테고리별 [-1, 1] 정규화 값이다.
SIMILARITY_EXPLAIN_MIN = 0.3
PREFERENCE_EXPLAIN_MIN = 0.5
PREFERENCE_EXPLAIN_MIN_BEHAVIORS = 3
NEARBY_EXPLAIN_KM = 2.0
ANCHOR_TITLE_MAX = 16


def _shorten(title: str, limit: int = ANCHOR_TITLE_MAX) -> str:
    title = ' '.join(title.split())
    return title if len(title) <= limit else title[:limit - 1].rstrip() + '…'


def explain_basis(
    item: RecommendationOut,
    *,
    behavior_count: int,
    preference: float,
    similarity: float,
    anchor_title: str | None,
) -> tuple[str, str] | None:
    """왜 이 카드가 올라왔는지, 사용자 행동 근거 한 가지를 (종류, 문구)로 고른다.

    카드의 인용 박스는 두 줄이라 근거는 하나만 고른다. 호출 쪽이 뒤에 시점
    문구('오늘 하루만 열려요')를 붙이거나, 종류에 맞춰 콘텐츠 한 줄 소개와
    한 문장으로 잇는다(content_blurbs.compose). 우선순위는 개인적인 근거 순:
    비슷한 이력 > 자주 본 카테고리 > (기존) 관심사 > 가까운 거리.
    None 이면 service 가 만든 기존 문구를 유지한다.
    """
    # 날씨 때문에 오늘이 마지막인 카드는 그 사실이 가장 중요한 이유다.
    # 천문 카드는 service 가 전용 문구를 만든다.
    if item.weather_last_chance or item.id.startswith('astro:'):
        return None
    label = mapping.APP_CATEGORY_LABELS.get(item.category, '')
    if anchor_title and similarity >= SIMILARITY_EXPLAIN_MIN:
        # 찜하거나 눌러 본 바로 그 콘텐츠가 다시 올라온 경우다. 자기 자신과
        # "비슷하다"고 하면 이상하니 다시 만난 사실을 말한다.
        if ' '.join(anchor_title.split()) == ' '.join(item.title.split()):
            what = f"{label}{_josa(label, '이에요', '예요')}" if label else "콘텐츠예요"
            return 'revisit', f"최근 관심 있게 본 {what}"
        anchor = _shorten(anchor_title)
        return 'similar', f"최근 본 '{anchor}'{_josa(anchor, '과', '와')} 비슷해요"
    if (
        label
        and preference >= PREFERENCE_EXPLAIN_MIN
        and behavior_count >= PREFERENCE_EXPLAIN_MIN_BEHAVIORS
    ):
        return 'frequent', f"최근 {label}{_josa(label, '을', '를')} 자주 보셨어요"
    if item.explicit_interest_match:
        return None
    if item.distance_km is not None and item.distance_km <= NEARBY_EXPLAIN_KM:
        return 'nearby', f"지금 위치에서 {format_distance(item.distance_km)}"
    return None


@lru_cache(maxsize=1)
def _load_bundle():
    model_path = Path(config.LAMBDAMART_MODEL_PATH)
    if not model_path.is_file():
        return None
    try:
        loaded = joblib.load(model_path)
        if isinstance(loaded, dict) and loaded.get('model') is not None:
            return loaded
        return {'model': loaded, 'model_version': 'unknown', 'synthetic_training': False}
    except Exception:
        return None


def ready() -> bool:
    # Content-based personalization is built in. LambdaMART is an optional
    # learned re-ranker and is reported separately in each response.
    return True


def ranker_status() -> tuple[bool, str | None, bool]:
    '''Expose learned-ranker readiness separately from the safe rule fallback.'''
    bundle = _load_bundle()
    if bundle is None:
        return False, None, False
    return (
        True,
        str(bundle.get('model_version') or 'unknown'),
        bool(bundle.get('synthetic_training', False)),
    )


@dataclass
class PersonalizationContext:
    user_id: str
    behavior_count: int
    preferences: dict[str, float]
    model: object | None
    model_version: str | None = None
    synthetic_training_data: bool = False
    content_based_applied: bool = False
    ranker_applied: bool = False

    @property
    def mode(self) -> str:
        return 'hybrid' if self.behavior_count > 0 else 'rules'

    def score(
        self,
        base_score: int,
        category: str,
        source: str,
        section: str,
        payload: dict,
        interest_matched: bool,
        distance_km: float | None,
        end_date: date | None,
    ) -> tuple[int, int, float | None]:
        preference = self.preferences.get(category, 0.0)
        rule_score = max(0, min(100, round(base_score + preference * 12)))
        return rule_score, rule_score, None


def build_context(user_id: str, event_conn) -> PersonalizationContext:
    count, preferences = behavior_profile(user_id, event_conn)
    bundle = _load_bundle()
    if bundle is None:
        return PersonalizationContext(user_id, count, preferences, None)
    return PersonalizationContext(
        user_id,
        count,
        preferences,
        bundle['model'],
        str(bundle.get('model_version') or 'unknown'),
        bool(bundle.get('synthetic_training', False)),
    )


def personalize_sections(
    context: PersonalizationContext,
    sections: SectionsOut,
    event_conn,
    interests: set[str],
) -> None:
    groups = [sections.only_today, sections.from_today, sections.maybe_today]
    items = [item for group in groups for item in group]
    ids = [item.id for item in items if not item.id.startswith('astro:')]
    event_rows: dict[str, object] = {}
    if ids:
        marks = ','.join('?' for _ in ids)
        rows = event_conn.execute(
            f'SELECT event_id AS id, title, category, source, payload FROM events '
            f'WHERE event_id IN ({marks})',
            ids,
        ).fetchall()
        event_rows = {row['id']: row for row in rows}

    candidates = [(item, event_rows.get(item.id)) for item in items]
    try:
        matches = content_based.content_matches(
            context.user_id,
            event_conn,
            candidates,
        )
    except Exception:
        # A vectorizer or interaction-store problem must not make the home feed
        # unavailable. Rule ranking remains the safe fallback.
        matches = {}
    similarities = {event_id: score for event_id, (score, _) in matches.items()}
    anchors = {event_id: anchor for event_id, (_, anchor) in matches.items()}
    context.content_based_applied = bool(similarities)

    for item in items:
        row = event_rows.get(item.id)
        if row is None:
            is_astro = item.id.startswith('astro:')
            category = 'astronomy' if is_astro else item.category
            source = 'astro' if is_astro else 'unknown'
            payload = {}
        else:
            category = row['category'] or item.category
            source = row['source'] or 'unknown'
            try:
                payload = json.loads(row['payload'] or '{}')
            except (TypeError, ValueError):
                payload = {}
        # 서비스 규칙에서 이미 적용된 날씨 감점을 잠시 복원한 뒤 개인화하고,
        # 마지막에 한 번만 다시 빼서 모델이 악천후 감점을 덮어쓰지 못하게 한다.
        base_without_adverse_weather = min(
            100,
            item.today_score + item.weather_penalty,
        )
        _score, rule_score_without_weather, _probability = context.score(
            base_score=base_without_adverse_weather,
            category=category,
            source=source,
            section=item.section,
            payload=payload,
            interest_matched=item.category in interests,
            distance_km=item.distance_km,
            end_date=item.end_date,
        )
        rule_score = max(0, rule_score_without_weather - item.weather_penalty)
        item.rule_score = rule_score
        similarity = similarities.get(item.id, 0.0)
        item.content_similarity = round(similarity, 4) if similarities else None
        item.behavior_preference = round(
            context.preferences.get(category, 0.0),
            4,
        )
        item.explicit_interest_match = item.category in interests
        if context.behavior_count > 0:
            basis = explain_basis(
                item,
                behavior_count=context.behavior_count,
                preference=context.preferences.get(category, 0.0),
                similarity=similarity,
                anchor_title=anchors.get(item.id),
            )
            if basis:
                kind, text = basis
                item.reason_basis = text
                item.reason_basis_kind = kind
                timing = timing_reason(
                    item.section, start=item.start_date, end=item.end_date,
                )
                item.reason = f"{text} · {timing}"

        if context.model is not None and context.behavior_count > 0:
            today = datetime.now(config.KST).date()
            days_until_end = max(0, (item.end_date - today).days) if item.end_date else 30
            rank_features = [{
                'category': category,
                'source': source,
                'section': (
                    'weatherLastChance'
                    if item.weather_last_chance
                    else item.section
                ),
                'weather_type': str(
                    payload.get('weather_type')
                    or payload.get('weatherType')
                    or 'unknown'
                ),
                'weather_last_chance': int(item.weather_last_chance),
                'weather_adverse': int(item.weather_adverse),
                'weather_penalty': float(item.weather_penalty),
                'explicit_interest_match': int(item.category in interests),
                'behavior_preference': float(
                    context.preferences.get(category, 0.0)
                ),
                'content_similarity': float(similarity),
                'rule_score': float(rule_score),
                'distance_km': float(
                    item.distance_km if item.distance_km is not None else 100.0
                ),
                'days_until_end': float(days_until_end),
                'hour': float(datetime.now(config.KST).hour),
            }]
            try:
                ranker_score = float(context.model.predict(rank_features)[0])
            except Exception:
                ranker_score = None
            if ranker_score is not None:
                item.ranker_score = round(ranker_score, 6)
                # LambdaMART emits an unbounded ordering score. A sigmoid keeps
                # the displayed Today Score monotonic with the learned order.
                bounded = max(-20.0, min(20.0, ranker_score))
                item.today_score = max(
                    0,
                    round(100 / (1 + math.exp(-bounded)))
                    - item.weather_penalty,
                )
                context.ranker_applied = True
                continue

        if similarities:
            item.today_score = max(0, min(100, round(
                RULE_WEIGHT * rule_score_without_weather
                + CONTENT_WEIGHT * similarity * 100
            ) - item.weather_penalty))
        else:
            item.today_score = rule_score
        item.ml_probability = None

    for group in groups:
        # 표시 점수는 정수라 서로 다른 모델 점수가 같은 값으로 반올림될 수 있다.
        # 정렬에는 반올림 전 모델 점수(날씨 감점 포함)를 사용한다.
        def ordering_score(item) -> float:
            if item.ranker_score is None:
                return float(item.today_score)
            bounded = max(-20.0, min(20.0, item.ranker_score))
            return 100 / (1 + math.exp(-bounded)) - item.weather_penalty

        group.sort(
            key=lambda item: (
                -ordering_score(item),
                item.distance_km if item.distance_km is not None else float('inf'),
                item.title,
            )
        )
        # 개인화 점수로 다시 세우면 service 에서 해둔 카테고리 분산이 풀린다.
        # 공연 편중이 되살아나므로 여기서 한 번 더 섞는다.
        group[:] = diversify(group)
        for index, item in enumerate(group):
            item.is_highlighted = index == 0
