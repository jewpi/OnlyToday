"""
한국관광공사 TourAPI 수집기.

내일(키 활성화 후) 할 일:
1. BASE_URL 뒤 상세기능 endpoint 확인 (searchFestival2, detailCommon2 등 — 버전 접미사는 문서 확인)
2. fetch_raw() 안의 TODO 채우기
3. python main.py 로 첫 수집 실행

주의:
- 공공데이터포털 키는 Encoding/Decoding 두 종류. requests의 params에 넣을 땐
  보통 Decoding 키를 쓴다. 인증 오류(SERVICE_KEY_IS_NOT_REGISTERED)가 나면
  다른 쪽 키로 바꿔볼 것.
- 신청 직후엔 키 활성화가 안 됐을 수 있음 (몇 시간~하루).
"""
import requests
import config, time
from collectors.base import BaseCollector
from schemas.event import Event, Category, GeoPoint
from datetime import datetime, date, timedelta
from urllib.parse import quote   

BASE_URL = "https://apis.data.go.kr/B551011/KorService2"  # 문서에서 최신 서비스명 확인
HEADERS = {"User-Agent": "onlytoday-pipeline/1.0 (SSAFY student project)"}
PAGE_DELAY = 0.3
DETAIL_URL = "http://apis.data.go.kr/B551011/KorService2/detailCommon2"

def _https(url: str | None) -> str | None:
    """이미지 URL을 https로 정규화 — 안드로이드가 평문 HTTP를 차단"""
    if not url:
        return None
    return url.replace("http://", "https://", 1) if url.startswith("http://") else url

def _fetch_detail(contentid: str) -> dict:
    """공식 홈페이지·개요 보강 (건당 1회, raw_data 캐시로 재호출 방지)"""
    params = {
        "serviceKey": config.TOUR_API_KEY, "contentId": contentid,
        "MobileOS": "ETC", "MobileApp": "onlytoday", "_type": "json",
        "numOfRows": 1, "pageNo": 1,
    }
    r = requests.get(DETAIL_URL, params=params, headers=HEADERS, timeout=15)
    r.raise_for_status()
    items = r.json()["response"]["body"]["items"]
    if not items:
        return {}
    item = items["item"][0]
    return {"homepage": item.get("homepage") or None, "overview": item.get("overview") or None}

class TourApiFestivalCollector(BaseCollector):
    """행사정보조회(searchFestival) 기반 축제/행사 수집."""
    source_name = "tourapi"

    def fetch_raw(self) -> list[dict]:
        all_items: list[dict] = []
        page = 1
        today = config.today_kst()
        base_params = {
            "serviceKey": config.TOUR_API_KEY,
            "MobileOS": "ETC",
            "MobileApp": "onlytoday",
            "_type": "json",
            "numOfRows": 100,
            "eventStartDate": (today - timedelta(days=180)).strftime("%Y%m%d"),
        }

        while True:
            # ── 페이지 단위 재시도 (최대 3회, 5→10초 점증 대기) ──
            resp = None
            for attempt in range(3):
                try:
                    resp = requests.get(f"{BASE_URL}/searchFestival2",
                                        params={**base_params, "pageNo": page},
                                        headers=HEADERS, timeout=30)
                    resp.raise_for_status()
                    break
                except requests.exceptions.RequestException as e:
                    r = getattr(e, "response", None)
                    body_txt = (r.text[:120].replace("\n", " ") if r is not None else "")
                    print(f"    페이지 {page} 실패 ({type(e).__name__}) {body_txt!r}")
                    if attempt < 2:
                        time.sleep(5 * (attempt + 1))
                    else:
                        print(f"    페이지 {page} 최종 실패 → 여기까지 {len(all_items)}건으로 종료 (DB 기존 데이터 유지)")
                        return all_items
            if resp is None:
                return all_items

            body = resp.json()["response"]["body"]
            items = body.get("items") or {}
            page_items = items.get("item", []) if isinstance(items, dict) else []
            all_items.extend(page_items)

            total = body.get("totalCount", 0)
            print(f"    페이지 {page}: {len(page_items)}건 (전체 {total}건 중 {len(all_items)}건)")

            if len(all_items) >= total or not page_items:
                break
            page += 1
            time.sleep(PAGE_DELAY)

        return all_items

    def to_event(self, raw: dict) -> Event:
        # TourAPI 필드 매핑 (문서 기준, 내일 실응답으로 검증할 것)
        #   title / eventstartdate / eventenddate / mapx(경도) / mapy(위도)
        #   addr1 / firstimage / contentid

        # 상세 API로 공식 홈페이지·개요 보강 (건당 1회, raw_data 캐시로 재호출 방지)
        if not raw.get("homepage_checked"):
            try:
                detail = _fetch_detail(raw["contentid"])
                raw["homepage"] = detail.get("homepage")
                raw["overview"] = detail.get("overview")
            except requests.exceptions.RequestException as e:
                print(f"    상세 호출 실패 (contentid={raw['contentid']}): {type(e).__name__}")
            raw["homepage_checked"] = True
            time.sleep(PAGE_DELAY)

        # 링크 우선순위: 공식 홈페이지(A+) > kfes 상세(A, kfes_ok로 판정된 것) > 네이버 검색(B)
        if raw.get("homepage"):
            source_url = raw["homepage"]
        elif raw.get("kfes_ok") is not False:
            source_url = f"https://korean.visitkorea.or.kr/kfes/detail/fstvlDetail.do?cmsCntntsId={raw['contentid']}"
        else:
            source_url = f"https://search.naver.com/search.naver?query={quote(raw['title'])}"

        return Event(
            event_id=f"tourapi:{raw['contentid']}",
            title=raw["title"],
            category=Category.FESTIVAL,
            end_date=datetime.strptime(raw["eventenddate"], "%Y%m%d").date(),
            start_date=datetime.strptime(raw["eventstartdate"], "%Y%m%d").date(),
            location_point=GeoPoint(lat=float(raw["mapy"]), lng=float(raw["mapx"])),
            source=self.source_name,
            source_url=source_url,
            crawled_at=datetime.now(),
            address=raw.get("addr1"),
            description=raw.get("overview") or None,
            image_url=_https(raw.get("firstimage")),
            contact=raw.get("tel") or None,
            raw_data=raw,
        )
