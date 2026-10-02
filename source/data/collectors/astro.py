"""천문현상 수집 — 월 단위 조회, astro_events 테이블에 별도 저장."""
import re
import xml.etree.ElementTree as ET
from datetime import datetime, date

import requests

import config

URL = "http://apis.data.go.kr/B090041/openapi/service/AstroEventInfoService/getAstroEventInfo"


def fetch_astro_events(year: int, month: int) -> list[dict]:
    resp = requests.get(URL, params={
        "serviceKey": config.KASI_API_KEY,
        "solYear": str(year), "solMonth": f"{month:02d}",
    }, timeout=15)
    resp.raise_for_status()
    root = ET.fromstring(resp.content)

    items = []
    for it in root.iter("item"):
        d = {c.tag: (c.text or "").strip() for c in it}
        locdate = d.get("locdate", "").strip()
        if not re.fullmatch(r"\d{8}", locdate):
            continue  # 월 요약형("202609  ") 레코드 제외
        items.append({
            "locdate": f"{locdate[:4]}-{locdate[4:6]}-{locdate[6:]}",
            "seq": int(d.get("seq") or 1),
            "title": d.get("astroTitle") or None,
            "event": re.sub(r"\s+", " ", d.get("astroEvent", "")),
            "event_time": d.get("astroTime") or None,
            "crawled_at": datetime.now().isoformat(),
        })
    return items


if __name__ == "__main__":
    today = config.today_kst()
    events = fetch_astro_events(today.year, today.month)
    print(f"{today.year}년 {today.month}월 천문현상 {len(events)}건")
    for e in events[:8]:
        print(f"  {e['locdate']} {e['event_time'] or '--:--'} | {e['event'][:50]}")