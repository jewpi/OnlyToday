"""
섹션 조회 · 점수 계산 · 이유 문구 생성.

섹션 판정 SQL 은 data/demo.py 의 것을 그대로 옮겼다. 데모와 API 가 서로 다른
결과를 내면 어느 쪽이 맞는지 아무도 모르게 되므로 판정 기준은 한 곳에 둔다.
"""
import json
import math
import sqlite3
from datetime import date, datetime, timedelta

import config
import mapping
from schemas import RecommendationOut

SECTION_BASE = {"onlyToday": 80, "fromToday": 62, "maybeToday": 86}
RAIN_PENALTY = 12
HEATWAVE_PENALTY = 10
RAIN_HEATWAVE_PENALTY = 16
OUTDOOR_CATEGORIES = {"축제", "관광지", "스포츠", "대학축제"}
DIVERSITY_MAX_SCORE_GAP = 4


def today_kst() -> date:
    return datetime.now(config.KST).date()


# KASI 천문현상 중 '눈으로 볼 수 있는 것' 만 카드로 낸다.
#   합삭        달이 태양과 같은 방향 — 그날 밤은 달이 안 보인다
#   유(留)      겉보기 운동이 멈추는 순간 — 눈으로 확인할 변화가 없다
#   근지점/원지점  달-지구 거리의 극값 — 특정 시각에 '관측'할 대상이 아니다
# 이 필터가 없으면 '합삭' 이 "오늘 밤 관측" 배지를 달고 홈 화면에 뜬다.
_ASTRO_NOT_OBSERVABLE = ("합삭", "유(", "근지점", "원지점")


def _is_observable(event: str) -> bool:
    return not any(k in event for k in _ASTRO_NOT_OBSERVABLE)


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    r = 6371.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return round(2 * r * math.asin(math.sqrt(a)), 1)


def _score(
    section: str,
    distance_km: float,
    *,
    same_day: bool,
    liked: bool,
    weather_last_chance: bool = False,
    weather_penalty: int = 0,
) -> int:
    s = SECTION_BASE[section]
    if same_day:
        s += 4                                   # 당일 공연은 더 급하다
    if liked:
        s += 8                                   # 관심 카테고리
    if weather_last_chance:
        s += 4                                   # 이후 관람 불가 예보로 오늘이 마지막 기회
    s -= weather_penalty                         # 악천후 감점은 야외 콘텐츠에만 저장됨
    s -= min(12.0, distance_km * 0.6)            # 멀면 감점
    return max(0, min(99, int(round(s))))


def _josa(word: str, with_jong: str, without_jong: str) -> str:
    """
    앞 글자의 받침 유무로 조사를 고른다. '공연을' / '전시를'.

    "을(를)" 같은 병기는 카드에 그대로 노출된다. 화면에 쓰이는 문구이므로
    서버가 골라서 보낸다.

    한글 음절은 0xAC00 부터 (초성·중성·종성) 순서로 배열돼 있어, 28 로 나눈
    나머지가 종성 인덱스다. 0 이면 받침이 없다.

    영문·숫자로 끝나면 받침 없는 쪽을 쓴다 ('E-SPORTS를'). 발음을 따지면
    예외가 생기지만, 카테고리 라벨은 11개로 고정이고 전부 이 규칙에 맞는다.
    """
    if not word:
        return without_jong
    ch = word[-1]
    if not ("가" <= ch <= "힣"):
        return without_jong
    return with_jong if (ord(ch) - 0xAC00) % 28 else without_jong


def _reason(section: str, app_category: str, *, liked: bool, end: date | None,
            same_day: bool, weather_reason: str | None = None) -> str:
    label = mapping.APP_CATEGORY_LABELS.get(app_category, "")
    prefix = f"{label}{_josa(label, '을', '를')} 좋아하고 " if liked and label else ""
    if weather_reason:
        return f"{prefix}{weather_reason}" if prefix else weather_reason
    if section == "onlyToday":
        body = "오늘 하루만 열려요" if same_day else "오늘이 마지막 날이에요"
    elif section == "fromToday":
        # 종료일은 카드 배지(endDate)가 이미 보여준다. 문구에 또 넣으면
        # 한 줄을 넘겨 잘린다.
        body = "오늘 시작해요"
    else:
        body = "오늘 조건이 좋아요"
    return f"{prefix}{body}"


def timing_reason(section: str, *, start: date | None, end: date | None) -> str:
    """관심사 접두 없이 '오늘 하루만 열려요' 같은 시점 문구만 돌려준다.

    개인화 단계가 행동 근거('최근 본 …와 비슷해요')를 앞에 붙일 때 뒤에 이어 쓴다.
    """
    same_day = bool(start and end and start == end)
    return _reason(section, "", liked=False, end=end, same_day=same_day)


def format_distance(distance_km: float) -> str:
    """0.9 → '900m', 1.4 → '1.4km'. 문구에 넣는 거리 표기."""
    if distance_km < 1.0:
        return f"{int(round(distance_km * 100)) * 10}m"
    return f"{distance_km:.1f}km"


def _weather_penalty(*, rain_expected: bool, heatwave: bool) -> int:
    if rain_expected and heatwave:
        return RAIN_HEATWAVE_PENALTY
    if rain_expected:
        return RAIN_PENALTY
    if heatwave:
        return HEATWAVE_PENALTY
    return 0


def _is_outdoor(category: str, payload: dict) -> bool:
    explicit = payload.get("is_outdoor")
    if isinstance(explicit, bool):
        return explicit
    return category in OUTDOOR_CATEGORIES


def _row_to_item(row: sqlite3.Row, section: str, origin: tuple[float, float],
                 interests: set[str], *, weather_reason: str | None = None,
                 adverse_reason: str | None = None,
                 rain_expected: bool = False,
                 heatwave: bool = False,
                 ) -> RecommendationOut:
    payload = json.loads(row["payload"])
    app_cat = mapping.to_app_category(row["category"], payload.get("tags") or [])
    liked = app_cat in interests

    dist = haversine_km(origin[0], origin[1], row["lat"], row["lng"])
    start = date.fromisoformat(row["start_date"]) if row["start_date"] else None
    end = date.fromisoformat(row["end_date"]) if row["end_date"] else None
    same_day = bool(start and end and start == end)
    penalty = _weather_penalty(
        rain_expected=rain_expected,
        heatwave=heatwave,
    ) if adverse_reason and _is_outdoor(row["category"], payload) else 0

    place = payload.get("location_name") or payload.get("address") or "장소 미정"

    return RecommendationOut(
        id=row["event_id"],
        title=row["title"],
        category=app_cat,
        place=place,
        distance_km=dist,
        lat=row["lat"],
        lng=row["lng"],
        section=section,
        reason=_reason(section, app_cat, liked=liked, end=end,
                       same_day=same_day, weather_reason=weather_reason),
        today_score=_score(
            section,
            dist,
            same_day=same_day,
            liked=liked,
            weather_last_chance=weather_reason is not None,
            weather_penalty=penalty,
        ),
        start_date=start,
        end_date=end,
        source_url=payload.get("source_url"),
        image_url=payload.get("image_url"),
        weather_last_chance=weather_reason is not None,
        weather_adverse=penalty > 0,
        weather_penalty=penalty,
        weather_reason=adverse_reason or weather_reason,
    )


def _weather_adverse_columns_available(conn: sqlite3.Connection) -> bool:
    from db import table_exists
    if not table_exists(conn, "weather_verdict"):
        return False
    columns = {
        row[1] for row in conn.execute("PRAGMA table_info(weather_verdict)")
    }
    return {
        "is_adverse_today", "rain_expected", "heatwave", "adverse_reason"
    }.issubset(columns)


def _adverse_kwargs(row: sqlite3.Row) -> dict:
    keys = set(row.keys())
    if "is_adverse_today" not in keys or not row["is_adverse_today"]:
        return {}
    return {
        "adverse_reason": row["adverse_reason"],
        "rain_expected": bool(row["rain_expected"]),
        "heatwave": bool(row["heatwave"]),
    }


def _apply_filters(items: list[RecommendationOut], *, radius_km: float | None,
                   category: str | None) -> list[RecommendationOut]:
    """
    거리·카테고리 필터.

    앱의 '활동 거리'(3·5·10·20·30·50km 또는 무제한, 기본 10km)와 카테고리 칩에
    대응한다. 필터는 서버에서 걸어야 한다 — 앱이 받아서 거르면 반경 밖 데이터를
    실어 보낸 뒤 버리는 낭비가 되고, 페이지네이션을 붙일 때 개수가 어긋난다.

    단, 좌표가 없는 항목(천문현상: distance_km=None, 전국 공통)은 거리 필터에서
    제외하지 않는다. 전국에서 보이는 현상이므로 반경 개념이 적용되지 않는다.
    """
    out = items
    if radius_km is not None:
        out = [i for i in out
               if i.distance_km is None or i.distance_km <= radius_km
               or i.category == "astronomy"]
    if category:
        out = [i for i in out if i.category == category]
    return out


def diversify(items: list[RecommendationOut]) -> list[RecommendationOut]:
    """점수가 비슷한 후보끼리만 카테고리 다양성을 적용한다.

    최고 후보와 4점 이내인 후보 중 지금까지 덜 노출된 카테고리를 고른다.
    따라서 품질 차이는 보존하면서 한 카테고리의 화면 독점만 줄인다.
    비·폭염 감점은 10~16점이므로 이 단계에서 다시 승격되지 않는다.
    """
    if len(items) < 2:
        return items
    if len({item.category for item in items}) < 2:
        return items

    # 단순 라운드로빈은 84점 다음에 다른 카테고리의 60점이 나오게 만들 수 있다.
    # 매 순간 최고점과 4점 이내인 후보끼리만 다양성을 적용하면 큰 품질 차이는
    # 보존하면서 비슷한 후보가 한 카테고리로 도배되는 것만 줄일 수 있다.
    remaining = sorted(items, key=lambda item: item.today_score, reverse=True)
    category_counts: dict[str, int] = {}
    out: list[RecommendationOut] = []
    while remaining:
        best_score = remaining[0].today_score
        eligible = [
            item for item in remaining
            if best_score - item.today_score <= DIVERSITY_MAX_SCORE_GAP
        ]
        fewest = min(category_counts.get(item.category, 0) for item in eligible)
        chosen = next(
            item for item in eligible
            if category_counts.get(item.category, 0) == fewest
        )
        remaining.remove(chosen)
        out.append(chosen)
        category_counts[chosen.category] = category_counts.get(chosen.category, 0) + 1
    return out


def _finalize(items: list[RecommendationOut]) -> list[RecommendationOut]:
    """Today Score 내림차순 → 카테고리 분산. 1등만 강조 표시."""
    items.sort(key=lambda i: i.today_score, reverse=True)
    items = diversify(items)
    if items:
        items[0].is_highlighted = True
    return items


# ── 오늘부터! : 오늘 시작하는 2일 이상 행사 (당일치기는 '오늘만!'으로) ──
def from_today(conn, today: date, origin, interests, *,
               radius_km=None, category=None) -> list[RecommendationOut]:
    if _weather_adverse_columns_available(conn):
        rows = conn.execute(
            "SELECT e.*, w.is_adverse_today, w.rain_expected, w.heatwave, "
            "       w.adverse_reason "
            "FROM events e LEFT JOIN weather_verdict w "
            "  ON w.event_id=e.event_id AND w.base_date=? "
            "WHERE e.start_date = ? AND e.end_date > ?",
            (today.isoformat(), today.isoformat(), today.isoformat()),
        ).fetchall()
    else:
        rows = conn.execute(
            "SELECT * FROM events WHERE start_date = ? AND end_date > ?",
            (today.isoformat(), today.isoformat()),
        ).fetchall()
    items = [
        _row_to_item(r, "fromToday", origin, interests, **_adverse_kwargs(r))
        for r in rows
    ]
    return _finalize(_apply_filters(items, radius_km=radius_km, category=category))


# ── 오늘만! : 오늘이 공식 마지막인 행사 (당일치기 포함) ──
def only_today(conn, today: date, origin, interests, *,
               radius_km=None, category=None) -> list[RecommendationOut]:
    booking_filter = (
        "AND (json_extract(e.payload, '$.booking_info') IS NULL "
        "     OR json_extract(e.payload, '$.booking_info') != '공연완료')"
    )
    if _weather_adverse_columns_available(conn):
        rows = conn.execute(
            "SELECT e.*, w.is_adverse_today, w.rain_expected, w.heatwave, "
            "       w.adverse_reason "
            "FROM events e LEFT JOIN weather_verdict w "
            "  ON w.event_id=e.event_id AND w.base_date=? "
            "WHERE e.end_date = ? " + booking_filter,
            (today.isoformat(), today.isoformat()),
        ).fetchall()
    else:
        rows = conn.execute(
            "SELECT e.* FROM events e WHERE e.end_date = ? " + booking_filter,
            (today.isoformat(),),
        ).fetchall()
    items = [
        _row_to_item(r, "onlyToday", origin, interests, **_adverse_kwargs(r))
        for r in rows
    ]
    return _finalize(_apply_filters(items, radius_km=radius_km, category=category))


# ── 오늘만? : 날씨 판정 승격 + 오늘 밤 천문현상 ──────────────
def maybe_today(conn, today: date, origin, interests, *,
                radius_km=None, category=None) -> tuple[list[RecommendationOut], list[str]]:
    """
    날씨 판정은 배치가 미리 계산해 weather_verdict 테이블에 넣는다.

    API 요청마다 judge_last_chance() 를 호출하면 야외 행사 1건당 최대 5일치
    provider.get_forecast() 가 돌아간다. 야외 50건이면 요청 1번에 외부 API
    250회 → 무료 티어 초과 + 앱 타임아웃. 그래서 여기서는 읽기만 한다.
    """
    notes: list[str] = []
    items: list[RecommendationOut] = []

    from db import table_exists
    if table_exists(conn, "weather_verdict"):
        horizon = (today + timedelta(days=config.MAYBE_HORIZON_DAYS)).isoformat()
        adverse_select = (
            ", w.is_adverse_today, w.rain_expected, w.heatwave, "
            "w.adverse_reason"
            if _weather_adverse_columns_available(conn) else ""
        )
        rows = conn.execute(
            "SELECT e.*, w.reason AS verdict_reason" + adverse_select +
            " FROM events e JOIN weather_verdict w ON w.event_id = e.event_id "
            "WHERE w.base_date = ? AND w.is_last_chance = 1 "
            "  AND (e.start_date IS NULL OR e.start_date <= ?) "
            "  AND e.end_date BETWEEN ? AND ?",
            (
                today.isoformat(), today.isoformat(),
                (today + timedelta(days=1)).isoformat(), horizon,
            ),
        ).fetchall()
        items += [
            _row_to_item(r, "maybeToday", origin, interests,
                         weather_reason=r["verdict_reason"],
                         **_adverse_kwargs(r))
            for r in rows
        ]
    else:
        notes.append("weather_verdict 테이블 없음 — 날씨 승격 판정은 준비 중입니다")

    # 천문현상: 전국 공통이라 좌표가 없다 (astro_events 테이블에 lat/lng 컬럼 없음).
    # 앱의 distanceKm 이 non-nullable 이라 0.0 을 넣는다. 앱에서 nullable 로
    # 바꿔주면 '전국' 카드에서 거리 라벨을 숨길 수 있다. → 앱 담당과 협의 필요
    if table_exists(conn, "astro_events"):
        now = datetime.now(config.KST)

        def _pick(rows):
            """관측 불가 항목과, 오늘 건 중 시각이 이미 지난 항목을 걸러낸다."""
            out = []
            for r in rows:
                if not _is_observable(r["event"]):
                    continue
                d = date.fromisoformat(r["locdate"])
                # 03:13 현상을 오후 2시에 "오늘 관측 가능" 이라고 하면 거짓말이다.
                if d == today and r["event_time"]:
                    hh, mm = (r["event_time"].split(":") + ["0"])[:2]
                    if now.hour * 60 + now.minute > int(hh) * 60 + int(mm):
                        continue
                out.append(r)
            return out

        rows = _pick(conn.execute(
            "SELECT locdate, seq, event, event_time FROM astro_events "
            "WHERE locdate = ? ORDER BY event_time",
            (today.isoformat(),),
        ).fetchall())
        if not rows:
            # 폴백으로 이번 주 예정을 끌어온다. 필터를 통과한 3건이 남도록
            # 넉넉히 읽고 나서 자른다 (LIMIT 3 을 먼저 걸면 관측 불가 항목이
            # 3자리를 다 차지해 카드가 하나도 안 남는다).
            rows = _pick(conn.execute(
                "SELECT locdate, seq, event, event_time FROM astro_events "
                "WHERE locdate > ? AND locdate <= ? ORDER BY locdate, event_time LIMIT 20",
                (today.isoformat(), (today + timedelta(days=7)).isoformat()),
            ).fetchall())[:3]
            if rows:
                notes.append("오늘 천문현상 없음 — 이번 주 예정으로 대체 표시")

        liked = "astronomy" in interests
        for r in rows:
            when = r["event_time"] or ""
            when_date = date.fromisoformat(r["locdate"])

            # 폴백으로 이번 주 예정을 끌어온 경우 날짜를 명시한다.
            # 여기서 "오늘"이라고 쓰면 3일 뒤 현상을 오늘 볼 수 있다고 거짓말하게 된다.
            # 03:13 같은 시각은 '밤' 이 아니라 새벽이다. "오늘 밤" 이라고 쓰면
            # 오늘 저녁에 나가면 볼 수 있다는 오해를 준다.
            dawn = bool(when) and int(when.split(":")[0]) < 6

            if when_date == today:
                badge = "오늘 새벽 관측" if dawn else "오늘 밤 관측"
                body = f"오늘 {when} 관측 가능해요" if when else "오늘 관측 가능해요"
                penalty = 0
            else:
                md = f"{when_date.month}/{when_date.day}"
                badge = f"{md} 관측"
                body = f"{md} {when} 관측 예정이에요" if when else f"{md} 관측 예정이에요"
                penalty = 20      # 오늘이 아니면 '오늘만?' 의 긴급도가 아니다

            items.append(RecommendationOut(
                id=f"astro:{r['locdate']}:{r['seq']}",
                title=r["event"],
                category="astronomy",
                place="전국",
                distance_km=None,   # 전국 공통 — 기준점이 없다
                section="maybeToday",
                reason=(f"천문{_josa('천문', '을', '를')} 좋아하고 " if liked else "") + body,
                today_score=max(0, _score("maybeToday", 0.0, same_day=False,
                                          liked=liked) - penalty),
                badge=badge,
                start_date=when_date if when_date != today else None,
            ))

    # 고정 큐레이션(시연·발표용). 날씨 판정과 무관하게 붙는다. 파일이 없으면 빈 목록.
    import pinned
    pinned_items = pinned.items(today, origin, interests, haversine_km=haversine_km)
    known = {i.id for i in items}
    items += [p for p in pinned_items if p.id not in known]

    return _finalize(_apply_filters(items, radius_km=radius_km, category=category)), notes


def category_counts(conn, today: date) -> dict[str, int]:
    """앱 카테고리별 '진행 중/예정' 건수. 칩 활성화 판단에 쓴다."""
    counts = {c: 0 for c in mapping.APP_CATEGORIES}
    rows = conn.execute(
        "SELECT category, payload FROM events WHERE end_date >= ?",
        (today.isoformat(),),
    ).fetchall()
    for r in rows:
        tags = (json.loads(r["payload"]).get("tags") or [])
        counts[mapping.to_app_category(r["category"], tags)] += 1

    from db import table_exists
    if table_exists(conn, "astro_events"):
        counts["astronomy"] += conn.execute(
            "SELECT COUNT(*) FROM astro_events WHERE locdate >= ?", (today.isoformat(),)
        ).fetchone()[0]
    return counts
