"""
KOPIS 공연예술통합전산망 수집기.

TourAPI와의 차이:
- XML 응답 (JSON 미지원) → xml.etree로 파싱
- 목록 응답에 좌표 없음 → 공연장명을 카카오 지오코딩(키워드 폴백)으로 좌표 파생
- 기간 검색(stdate~eddate) 지원 → 진행 중 공연을 정확히 조회 가능
"""
import xml.etree.ElementTree as ET
from datetime import datetime, date, timedelta

import requests

import config
import re, time

from collectors.base import BaseCollector
from enrichers.geocoder import geocode
from enrichers.link_scheme import normalize as normalize_link
from schemas.event import Event, Category, GeoPoint

DETAIL_URL = "http://www.kopis.or.kr/openApi/restful/pblprfr/{mt20id}"
DETAIL_HORIZON_DAYS = 7   # 종료 D-7 이내만 상세 호출 (WAF 부담 최소화)
BASE_URL = "http://www.kopis.or.kr/openApi/restful/pblprfr"
HEADERS = {"User-Agent": "onlytoday-pipeline/1.0 (SSAFY student project)"}
PAGE_DELAY = 0.3   # 페이지 간 지연 (초)

def _https(url: str | None) -> str | None:
    """KOPIS 포스터는 전부 http:// — 안드로이드가 평문 HTTP를 차단하므로 https로 정규화"""
    if not url:
        return None
    return url.replace("http://", "https://", 1) if url.startswith("http://") else url

def _fetch_kopis_detail(mt20id: str) -> dict:
    """예매처 목록·줄거리 보강 (임박 공연만 호출, raw_data 캐시로 재호출 방지)"""
    r = requests.get(DETAIL_URL.format(mt20id=mt20id), params={"service": config.KOPIS_API_KEY},
                      headers=HEADERS, timeout=15)
    r.raise_for_status()
    root = ET.fromstring(r.content)
    # 예매처 링크는 스킴이 없거나 http 인 것이 섞여 온다. 안드로이드가 평문
    # HTTP 를 막으므로 https 를 지원하는 호스트만 골라 올린다(link_scheme).
    relates = [{"name": rel.findtext("relatenm", "").strip(),
                "url": normalize_link(rel.findtext("relateurl", "").strip())}
               for rel in root.iter("relate") if rel.findtext("relateurl", "").strip()]
    sty = (root.findtext(".//sty") or "").strip()
    return {"relates": relates, "sty": sty or None}

class KopisCollector(BaseCollector):
    source_name = "kopis"

    def fetch_raw(self) -> list[dict]:
        all_items: list[dict] = []
        page = 1
        today = config.today_kst()          # 서버 UTC 대응 (팀 규칙)
        base_params = {
            "service": config.KOPIS_API_KEY,
            "stdate": (today - timedelta(days=7)).strftime("%Y%m%d"),
            "eddate": (today + timedelta(days=90)).strftime("%Y%m%d"),
            "rows": 100,
        }

        while True:
            # ── 페이지 단위 재시도 (최대 3회, 5→10초 점증 대기) ──
            resp = None
            for attempt in range(3):
                try:
                    resp = requests.get(BASE_URL, params={**base_params, "cpage": page},
                                        headers=HEADERS, timeout=30)
                    resp.raise_for_status()
                    break
                except requests.exceptions.RequestException as e:
                    r = getattr(e, "response", None)
                    body = (r.text[:120].replace("\n", " ") if r is not None else "")
                    print(f"    페이지 {page} 실패 ({type(e).__name__}) {body!r}")
                    if attempt < 2:
                        time.sleep(5 * (attempt + 1))
                    else:
                        print(f"    페이지 {page} 최종 실패 → 여기까지 {len(all_items)}건으로 종료 (DB 기존 데이터 유지)")
                        return all_items
            if resp is None:
                return all_items

            root = ET.fromstring(resp.content)  # <dbs><db>...</db></dbs>
            page_items = [{child.tag: (child.text or "").strip() for child in db} for db in root.iter("db")]
            all_items.extend(page_items)
            print(f"    페이지 {page}: {len(page_items)}건 (누적 {len(all_items)}건)")

            if len(page_items) < 100:  # KOPIS는 totalCount가 없어 마지막 페이지로 판단
                break
            page += 1
            time.sleep(PAGE_DELAY)      # 서버 부담 완화 (WAF 차단 예방)

        return all_items

    def to_event(self, raw: dict) -> Event:
        # KOPIS 날짜 형식: "2026.08.31"
        start = datetime.strptime(raw["prfpdfrom"], "%Y.%m.%d").date()
        end = datetime.strptime(raw["prfpdto"], "%Y.%m.%d").date()

        # 좌표 파생: 공연장명 정제 후 지오코딩
        venue = raw.get("fcltynm", "")
        venue_query = re.sub(r"[\[\]()]", " ", venue).strip()
        venue_query = re.sub(r"\s+", " ", venue_query)

        point = geocode(venue_query)
        if point is None:
            bare_name = re.sub(r"\s*[\[(].*?[\])]\s*", "", venue).strip()
            if bare_name and bare_name != venue_query:
                point = geocode(bare_name)
        if point is None:
            raise ValueError(f"공연장 지오코딩 실패: {venue}")

        days_left = (end - config.today_kst()).days

        if not raw.get("detail_checked") and days_left <= DETAIL_HORIZON_DAYS:
            try:
                detail = _fetch_kopis_detail(raw["mt20id"])
                raw["relates"] = detail["relates"]
                if detail["sty"]:
                    raw["sty"] = detail["sty"]
            except requests.exceptions.RequestException as e:
                print(f"    상세 호출 실패 (mt20id={raw['mt20id']}): {type(e).__name__}")
            raw["detail_checked"] = True
            time.sleep(PAGE_DELAY)

        return Event(
            event_id=f"kopis:{raw['mt20id']}",
            title=raw["prfnm"],
            category=Category.PERFORMANCE,
            start_date=start,
            end_date=end,
            location_point=point,
            location_name=venue,
            source=self.source_name,
            source_url=f"https://www.kopis.or.kr/por/db/pblprfr/pblprfrView.do?menuId=MNU_00020&mt20Id={raw['mt20id']}",
            crawled_at=datetime.now(),
            image_url=_https(raw.get("poster")),
            booking_info=raw.get("prfstate") or None,
            description=raw.get("sty") or None,
            tags=[raw.get("genrenm", "")],
            raw_data=raw,
        )


if __name__ == "__main__":
    # 단독 테스트: python -m collectors.kopis
    c = KopisCollector()
    events, failed = c.collect()
    print(f"\n수집 {len(events)}건 / 실패 {len(failed)}건")
    for e in events[:5]:
        print(f"  {e.title} @ {e.location_name} ({e.start_date}~{e.end_date})")
    if failed:
        print("실패 샘플:", failed[0]["error"][:100])