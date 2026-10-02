"""'오늘만?' 에 고정으로 붙이는 큐레이션 콘텐츠.

날씨 판정 배치는 예보에 따라 결과가 매일 바뀌어, 발표·시연처럼 "그날 반드시
보여야 하는" 자연현상은 여기서 직접 넣는다. JSON 한 파일이 원본이고 서버는
요청 때마다 읽는다(파일이 작다). 항목마다 until 을 두어 시연이 끝난 뒤에는
자동으로 사라지게 할 수 있다.

파일 형식(api/pinned_maybe_today.json):
[
  {"id": "pinned:...", "title": "...", "category": "nature",
   "place": "...", "lat": 37.6, "lng": 127.0,
   "reason": "...", "badge": "...", "weather_reason": "...",
   "source_url": "https://...", "image_url": null,
   "image_file": "kkotmurut-ansan.jpg",   # api/pinned_images/ 안의 고정 이미지
   "days_left": 1, "until": "2026-10-12"}
]
category 는 앱 카테고리(nature, astronomy, festival …). lat/lng 가 없으면
전국 공통(천문)으로 보고 거리 필터를 건너뛴다.
"""
import json
import os
import re
from datetime import date, timedelta
from pathlib import Path

import config
import mapping
from schemas import RecommendationOut

PATH = Path(os.getenv(
    "PINNED_MAYBE_TODAY_PATH",
    str(Path(__file__).with_name("pinned_maybe_today.json")),
))

# 날씨 승격(86) 위에 올린다. 시연용 카드는 섹션 맨 앞에 보여야 한다.
BASE_SCORE = 90

# 발표까지 그림이 바뀌면 안 되는 카드는 이미지를 저장소에 넣어 두고
# image_file 로 가리킨다. 서버가 매번 새로 생성하면 그림이 달라진다.
IMAGE_DIR = Path(__file__).with_name("pinned_images")
_SAFE_FILENAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,80}\.jpg")


def image_path(filename: str) -> Path | None:
    if not _SAFE_FILENAME.fullmatch(filename):
        return None
    path = IMAGE_DIR / filename
    return path if path.is_file() else None


def load(path: Path | None = None) -> list[dict]:
    """파일이 없거나 깨져도 빈 목록. 큐레이션 파일 때문에 홈이 죽으면 안 된다."""
    target = path or PATH
    try:
        raw = json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    return [entry for entry in raw if isinstance(entry, dict)] if isinstance(raw, list) else []


def _active(entry: dict, today: date) -> bool:
    until = entry.get("until")
    if not until:
        return True
    try:
        return date.fromisoformat(until) >= today
    except ValueError:
        return True


def items(
    today: date,
    origin: tuple[float, float],
    interests: set[str],
    *,
    haversine_km,
    path: Path | None = None,
) -> list[RecommendationOut]:
    out: list[RecommendationOut] = []
    for entry in load(path):
        if not _active(entry, today):
            continue
        content_id = str(entry.get("id") or "").strip()
        title = str(entry.get("title") or "").strip()
        category = str(entry.get("category") or "nature")
        if not content_id or not title or category not in mapping.APP_CATEGORIES:
            continue

        lat, lng = entry.get("lat"), entry.get("lng")
        has_point = isinstance(lat, (int, float)) and isinstance(lng, (int, float))
        distance = haversine_km(origin[0], origin[1], lat, lng) if has_point else None

        # 고정 이미지 → 없으면 포스터 워커가 만든 것을 쓰거나 앱 기본 그림.
        image_url = entry.get("image_url")
        ai_generated = False
        image_file = str(entry.get("image_file") or "").strip()
        if not image_url and image_file and image_path(image_file) is not None:
            image_url = f"{config.PUBLIC_BASE_URL}/api/v1/pinned-images/{image_file}"
            ai_generated = True

        liked = category in interests
        score = BASE_SCORE + (8 if liked else 0) - (min(12.0, distance * 0.6) if distance else 0)

        days_left = entry.get("days_left")
        end_date = (
            today + timedelta(days=int(days_left))
            if isinstance(days_left, int) and days_left >= 0 else None
        )

        out.append(RecommendationOut(
            id=content_id,
            title=title,
            category=category,
            place=str(entry.get("place") or ("전국" if not has_point else "")),
            section="maybeToday",
            reason=str(entry.get("reason") or "오늘이 마지막 기회일 수 있어요"),
            today_score=max(0, min(99, int(round(score)))),
            start_date=None,
            end_date=end_date,
            badge=entry.get("badge"),
            distance_km=round(distance, 1) if distance is not None else None,
            lat=lat if has_point else None,
            lng=lng if has_point else None,
            image_url=image_url,
            is_ai_generated=ai_generated,
            weather_last_chance=True,
            weather_reason=entry.get("weather_reason"),
            is_highlighted=True,
            source_url=entry.get("source_url"),
        ))
    return out
