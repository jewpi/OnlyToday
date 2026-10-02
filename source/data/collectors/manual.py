"""수동 큐레이션 수집기 — 자동 수집이 불가/부적법한 카테고리의 입력 경로.
(스포츠: KBO robots.txt 차단·K리그 약관 저장금지 → 데모 범위 수동 등록)
CSV로 사람이 등록하되, 검증·지오코딩은 다른 소스와 동일하게 통과한다."""
import csv
from datetime import datetime, date
from pathlib import Path

from collectors.base import BaseCollector
from enrichers.geocoder import geocode
from schemas.event import Event, Category

CSV_PATH = Path("manual_events.csv")

CATEGORY_MAP = {
    "스포츠": Category.SPORTS,
    "대학축제": Category.UNIV_FESTIVAL,
    "팝업": Category.POPUP,
    "축제": Category.FESTIVAL,
    "전시": Category.EXHIBITION,
    "자연": Category.ATTRACTION,      # 단풍·자연현상 → 관광지 Enum → 앱 "자연" 칩
    "기타": Category.ETC,
}


class ManualCollector(BaseCollector):
    source_name = "manual"

    def fetch_raw(self) -> list[dict]:
        if not CSV_PATH.exists():
            print("    manual_events.csv 없음 — 건너뜀")
            return []
        with open(CSV_PATH, encoding="utf-8-sig") as f:
            rows = list(csv.DictReader(f))
        print(f"    CSV에서 {len(rows)}건 로드")
        return rows

    def to_event(self, raw: dict) -> Event:
        point = geocode(raw.get("address", "")) or geocode(raw.get("location_name", ""))
        if point is None:
            raise ValueError(f"지오코딩 실패: {raw.get('address')} / {raw.get('location_name')}")

        cat = CATEGORY_MAP.get(raw.get("category", "").strip())
        if cat is None:
            raise ValueError(f"알 수 없는 카테고리: {raw.get('category')}")

        return Event(
            event_id=f"manual:{raw['title'].strip()}:{raw['start_date'].strip()}",
            title=raw["title"].strip(),
            category=cat,
            start_date=date.fromisoformat(raw["start_date"].strip()),
            end_date=date.fromisoformat(raw["end_date"].strip()),
            location_point=point,
            location_name=raw.get("location_name") or None,
            source=self.source_name,
            source_url=raw.get("source_url") or "manual",
            crawled_at=datetime.now(),
            description=raw.get("description") or None,
            raw_data=dict(raw),
        )


if __name__ == "__main__":
    c = ManualCollector()
    events, failed = c.collect()
    print(f"\n수집 {len(events)}건 / 실패 {len(failed)}건")
    for e in events:
        print(f"  [{e.category.value}] {e.title} ({e.start_date}) @ {e.location_name}")
    for f in failed[:3]:
        print(f"  실패: {f['error'][:80]}")