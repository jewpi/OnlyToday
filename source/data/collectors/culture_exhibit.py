"""
문화데이터광장 전시정보(통합) 수집기 — 국립기관 23곳의 전시.

실물 스펙 (2026-08 확인):
- XML, totalCount 제공 (TourAPI식 페이징)
- PERIOD: "2026-08-27~2027-02-09" 형식
- EVENT_SITE는 지역명 수준 → CNTC_INSTT_NM(기관명)을 지오코딩
- DESCRIPTION은 HTML → 태그 제거
- 같은 전시의 수집일별 스냅샷 중복 → LOCAL_ID 기반 event_id로 upsert 해결
"""
import re
import xml.etree.ElementTree as ET
from datetime import datetime, date

import requests

import config
from collectors.base import BaseCollector
from enrichers.geocoder import geocode
from schemas.event import Event, Category, GeoPoint

BASE_URL = "https://api.kcisa.kr/openapi/API_CCA_145/request"


def strip_html(text: str) -> str:
    """DESCRIPTION의 HTML 태그/엔티티 제거."""
    if not text:
        return ""
    text = re.sub(r"<[^>]+>", " ", text)          # 태그 제거
    text = re.sub(r"&[a-z]+;|&#\d+;", " ", text)  # 남은 엔티티
    return re.sub(r"\s+", " ", text).strip()


def parse_period(period: str) -> tuple[date, date]:
    """다양한 PERIOD 변형을 흡수하는 파서.
    지원: '2026-08-27~2027-02-09' / '... 00:00:00 ~ ...' / '20260828~20261010'
          / '2026-07-29 2026-10-25' / '2009-03-31 - 2009-05-10'
    """
    p = period.strip()
    if not p:
        raise ValueError("PERIOD 빈값")

    # 날짜 패턴 2개를 순서대로 추출 (구분자 무관: ~, -, 공백, 시간 접미 무시)
    dates = re.findall(r"(\d{4})[-.]?(\d{2})[-.]?(\d{2})", p)
    if len(dates) >= 2:
        start = date(int(dates[0][0]), int(dates[0][1]), int(dates[0][2]))
        end = date(int(dates[1][0]), int(dates[1][1]), int(dates[1][2]))
        return start, end
    raise ValueError(f"PERIOD 파싱 실패: '{p[:40]}'")

def _https(url: str | None) -> str | None:
    """이미지 URL을 https로 정규화 — 안드로이드가 평문 HTTP를 차단"""
    if not url:
        return None
    return url.replace("http://", "https://", 1) if url.startswith("http://") else url


class CultureExhibitCollector(BaseCollector):
    source_name = "culture_exhibit"

    def fetch_raw(self) -> list[dict]:
        all_items, page = [], 1
        max_retries = 2          # 페이지당 재시도 횟수
        failed_pages = []

        while True:
            # ── 페이지 단위 재시도 루프 ──
            resp = None
            for attempt in range(1 + max_retries):
                try:
                    resp = requests.get(BASE_URL, params={
                        "serviceKey": config.CULTURE_EXHIBIT_API_KEY,
                        "numOfRows": 100, "pageNo": page,
                    }, timeout=60)
                    resp.raise_for_status()
                    break                                    # 성공 → 루프 탈출
                except requests.exceptions.RequestException as e:
                    if attempt < max_retries:
                        wait = 5 * (attempt + 1)             # 5초, 10초
                        print(f"    페이지 {page} 실패({type(e).__name__}) → {wait}초 후 재시도 ({attempt + 1}/{max_retries})")
                        import time
                        time.sleep(wait)
                    else:
                        print(f"    페이지 {page} 최종 실패 → 건너뜀")
                        failed_pages.append(page)
                        resp = None

            if resp is None:                                 # 3번 다 실패한 페이지
                page += 1
                if len(failed_pages) >= 5:                   # 연속 대량 실패 = 서버 다운 판정
                    print(f"    실패 페이지 {len(failed_pages)}개 누적 — 서버 장애로 판단, 수집 중단")
                    break
                continue

            root = ET.fromstring(resp.content)
            page_items = [
                {c.tag: (c.text or "").strip() for c in item}
                for item in root.iter("item")
            ]
            all_items.extend(page_items)

            total = int(root.findtext(".//totalCount", "0"))
            print(f"    페이지 {page}: {len(page_items)}건 (전체 {total}건 중 {len(all_items)}건)")
            if len(all_items) >= total or not page_items:
                break
            page += 1

        if failed_pages:
            print(f"    ⚠ 건너뛴 페이지: {failed_pages} (다음 배치에서 재수집됨)")

        # ── 이하 기존 정제 로직 그대로 ──
        latest: dict[str, dict] = {}
        for it in all_items:
            lid = it.get("LOCAL_ID", "")
            if not lid:
                continue
            if lid not in latest or it.get("COLLECTED_DATE", "") > latest[lid].get("COLLECTED_DATE", ""):
                latest[lid] = it
        deduped = list(latest.values())

        recent = [
            it for it in deduped
            if it.get("PERIOD", "")[:4].isdigit() and int(it.get("PERIOD", "")[:4]) >= 2024
        ]
        print(f"    정제: 원본 {len(all_items)}건 → 중복 제거 {len(deduped)}건 → 2024년 이후 {len(recent)}건")
        return recent

    def to_event(self, raw: dict) -> Event:
        start, end = parse_period(raw.get("PERIOD", ""))

        # 기관명 지오코딩 (23개 고정이라 캐시 효율 최고)
        venue = raw.get("CNTC_INSTT_NM", "")
        point = geocode(venue)
        if point is None:
            raise ValueError(f"기관 지오코딩 실패: {venue}")

        return Event(
            event_id=f"culture:{raw['LOCAL_ID']}",
            title=raw["TITLE"],
            category=Category.EXHIBITION,
            start_date=start,
            end_date=end,
            location_point=point,
            location_name=venue,
            source=self.source_name,
            source_url=raw.get("URL") or f"https://www.culture.go.kr/search/search.do?keyword={raw['TITLE']}",
            crawled_at=datetime.now(),
            description=strip_html(raw.get("DESCRIPTION", ""))[:2000] or None,
            price=raw.get("CHARGE") or None,          # (기존)
            booking_info="무료 관람" if "무료" in (raw.get("CHARGE") or "") else None,
            contact=raw.get("CONTACT_POINT") or None,
            image_url=_https(raw.get("IMAGE_OBJECT")),
            operating_hours=raw.get("EVENT_PERIOD") or None,
            tags=[t for t in [raw.get("GENRE", "")] if t],
            raw_data=raw,
        )


if __name__ == "__main__":
    c = CultureExhibitCollector()
    events, failed = c.collect()
    print(f"\n수집 {len(events)}건 / 실패 {len(failed)}건")

    # 실패 원인 분포 진단
    from collections import Counter
    reasons = Counter()
    period_samples = set()
    for f in failed:
        err = f["error"]
        if "PERIOD 파싱 실패" in err:
            val = err.split("'")[1] if "'" in err else "?"
            if val == "":
                reasons["PERIOD 빈값"] += 1
            else:
                reasons["PERIOD 형식 다름"] += 1
                if len(period_samples) < 15:
                    period_samples.add(val)
        elif "지오코딩" in err:
            reasons["지오코딩 실패"] += 1
        else:
            reasons["기타"] += 1
    print("\n실패 원인 분포:", dict(reasons))
    print("다른 형식 샘플:", period_samples)