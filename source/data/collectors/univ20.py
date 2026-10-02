"""
univ20 FunCalendar 크롤러 — 팝업·전시·대학축제 등 (크롤링 소스 1호)

수집 원칙: robots.txt 확인 완료(전체 Allow) / 사실 정보만 저장 / 원문 링크 연결 / 요청 간 0.7초 지연
"""
import html as html_mod
import re
import time
from datetime import datetime, date

import requests

from collectors.base import BaseCollector
from enrichers.geocoder import geocode
from schemas.event import Event, Category

LIST_URL = "https://www.univ20.com/FunCalendar"
HEADERS = {"User-Agent": "onlytoday-pipeline (SSAFY student project)"}

CATEGORY_MAP = {
    "팝업": Category.POPUP,
    "전시": Category.EXHIBITION,
    "축제": Category.FESTIVAL,
    "공연·페스티벌": Category.PERFORMANCE,
    "페어·박람회": Category.EXHIBITION,
}

PREFIX_TOKENS = r"^(썸네일|북마크|D-\d+|운영 중|예약 중|팝업|전시|축제|공연·페스티벌|페어·박람회|모임·이벤트|기타)\s*"


class Univ20Collector(BaseCollector):
    source_name = "univ20"

    def fetch_raw(self) -> list[dict]:
        detail_meta: dict[str, str] = {}
        page = 1
        while True:
            resp = requests.get(
                LIST_URL,
                params={"pageidx": page} if page > 1 else None,
                headers=HEADERS,
                timeout=15,
            )
            resp.raise_for_status()
            page_html = html_mod.unescape(resp.text)
            pairs = re.findall(
                r'href="[^"]*FunCalendar/Detail/(\d+)"[^>]*>(.*?)</a>',
                page_html,
                re.DOTALL,
            )
            new = 0
            for did, inner in pairs:
                if did not in detail_meta:
                    label = re.sub(r"<[^>]+>", " ", inner)
                    detail_meta[did] = re.sub(r"\s+", " ", label).strip()
                    new += 1
            if new == 0:
                break
            print(f"    목록 페이지 {page}: 누적 {len(detail_meta)}건")
            page += 1
            time.sleep(0.7)

        items = []
        for i, (did, label) in enumerate(detail_meta.items(), 1):
            url = f"https://www.univ20.com/FunCalendar/Detail/{did}"
            try:
                resp = requests.get(url, headers=HEADERS, timeout=15)
                resp.raise_for_status()
                text = html_mod.unescape(resp.text)
                text = re.sub(r"<[^>]+>", " ", text)
                text = re.sub(r"\s+", " ", text)

                period_m = re.search(
                    r"운영 기간\s*(\d{4}\.\d{2}\.\d{2})\s*~\s*(\d{4}\.\d{2}\.\d{2})", text
                )
                place_m = re.search(
                    r"장소\s+(.{5,80}?)(?=\s+(?:방문자|상세|이벤트|지도|D-\d|운영)|$)", text
                )
                type_m = re.search(r"이벤트 유형\s+(\S+)", text)

                items.append({
                    "detail_id": did,
                    "url": url,
                    "list_label": label,
                    "start": period_m.group(1) if period_m else None,
                    "end": period_m.group(2) if period_m else None,
                    "place": place_m.group(1).strip() if place_m else None,
                    "event_type": type_m.group(1) if type_m else None,
                })
            except Exception as e:
                items.append({"detail_id": did, "url": url, "error": str(e)[:100]})
            if i % 20 == 0:
                print(f"    상세 {i}/{len(detail_meta)}건")
            time.sleep(0.7)
        return items

    def to_event(self, raw: dict) -> Event:
        if raw.get("error"):
            raise ValueError(f"상세 페이지 실패: {raw['error']}")
        if not raw.get("start") or not raw.get("end"):
            raise ValueError(f"운영 기간 없음: {raw.get('list_label', '')[:30]}")

        cat = CATEGORY_MAP.get(raw.get("event_type", ""))
        if cat is None:
            raise ValueError(f"대상 외 유형: {raw.get('event_type')}")

        point = geocode(raw.get("place", ""))
        if point is None:
            raise ValueError(f"지오코딩 실패: {raw.get('place')}")

        title = raw.get("list_label", "")
        for _ in range(4):
            title = re.sub(PREFIX_TOKENS, "", title).strip()
        title = title or f"univ20 행사 {raw['detail_id']}"

        return Event(
            event_id=f"univ20:{raw['detail_id']}",
            title=title,
            category=cat,
            start_date=date.fromisoformat(raw["start"].replace(".", "-")),
            end_date=date.fromisoformat(raw["end"].replace(".", "-")),
            location_point=point,
            location_name=raw.get("place"),
            source=self.source_name,
            source_url=raw["url"],
            crawled_at=datetime.now(),
            raw_data=raw,
        )


if __name__ == "__main__":
    from collections import Counter

    c = Univ20Collector()
    events, failed = c.collect()
    print(f"\n수집 {len(events)}건 / 실패 {len(failed)}건")
    for e in events[:8]:
        print(f"  [{e.category.value}] {e.title[:35]} ({e.start_date}~{e.end_date}) @ {e.location_name}")

    reasons = Counter(f["error"].split(":")[0] for f in failed)
    print("\n실패 사유 분포:", dict(reasons))
    print("실패 샘플 3건:")
    for f in failed[:3]:
        print(f"  - {f['error'][:100]}")