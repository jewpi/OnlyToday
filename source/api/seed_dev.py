"""
개발용 시드 데이터 생성.

외부 API 키 없이 API·앱을 끝까지 검증하기 위한 스크립트다. 실제 수집기는
TOUR_API_KEY 등 6개 키를 요구하므로, 키가 준비되기 전에 앱 연동을 시작할
수 있게 만든다. 파이프라인이 돌면 이 데이터는 실데이터로 덮인다.

실행:  DB_PATH=../data/db/onlytoday.db python seed_dev.py
"""
import json
import os
import sqlite3
from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

KST = ZoneInfo("Asia/Seoul")
DB_PATH = os.getenv("DB_PATH", "../data/db/onlytoday.db")

# data/storage/db.py 의 SCHEMA 와 동일해야 한다. 파이프라인이 같은 DB를 쓴다.
SCHEMA = """
CREATE TABLE IF NOT EXISTS events (
    event_id TEXT PRIMARY KEY, title TEXT NOT NULL, category TEXT NOT NULL,
    start_date TEXT, end_date TEXT NOT NULL, lat REAL NOT NULL, lng REAL NOT NULL,
    source TEXT NOT NULL, source_url TEXT NOT NULL, payload TEXT NOT NULL,
    crawled_at TEXT NOT NULL, updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_events_end_date ON events(end_date);
CREATE INDEX IF NOT EXISTS idx_events_category ON events(category);
CREATE TABLE IF NOT EXISTS astro_events (
    locdate TEXT NOT NULL, seq INTEGER NOT NULL, title TEXT, event TEXT NOT NULL,
    event_time TEXT, crawled_at TEXT NOT NULL,
    PRIMARY KEY (locdate, seq, event)
);
"""

today = datetime.now(KST).date()


def d(offset: int) -> str:
    return (today + timedelta(days=offset)).isoformat()


def event(eid, title, category, start, end, lat, lng, place, addr,
          tags=None, booking=None, price=None):
    """data/schemas/event.py 의 Event 를 그대로 따르는 payload 를 만든다."""
    payload = {
        "event_id": eid, "title": title, "category": category,
        "end_date": end, "start_date": start,
        "location_point": {"lat": lat, "lng": lng},
        "source": "seed_dev", "source_url": f"https://example.com/{eid}",
        "crawled_at": datetime.now(KST).isoformat(),
        "location_name": place, "address": addr,
        "description": None, "operating_hours": None,
        "is_weather_sensitive": None, "weather_factors": [], "is_outdoor": None,
        "price": price, "booking_info": booking, "contact": None,
        "image_url": None, "organizer": None, "tags": tags or [],
        "date_confidence": "confirmed", "raw_data": None, "dedup_group_id": None,
    }
    return (eid, title, category, start, end, lat, lng, "seed_dev",
            payload["source_url"], json.dumps(payload, ensure_ascii=False),
            payload["crawled_at"], payload["crawled_at"])


EVENTS = [
    # ── 오늘만! (end_date = 오늘) ─────────────────────────────
    event("seed:ot1", "서울 라이트 미디어아트 특별전", "전시", d(-14), d(0),
          37.5796, 126.9770, "국립현대미술관 서울", "서울 종로구 삼청로 30",
          price="12,000원"),
    event("seed:ot2", "한강 재즈 나이트 파이널", "공연", d(0), d(0),
          37.5665, 126.9010, "난지한강공원", "서울 마포구 한강난지로 162",
          tags=["콘서트"], booking="현장 구매"),
    event("seed:ot3", "레트로 게임 팝업스토어", "팝업스토어", d(-6), d(0),
          37.5443, 127.0557, "성수 에스팩토리", "서울 성동구 연무장15길 11"),
    event("seed:ot4", "종료된 공연 (표시되면 안 됨)", "공연", d(-3), d(0),
          37.5000, 127.0300, "테스트홀", "서울 강남구",
          booking="공연완료"),          # booking_info='공연완료' → 제외 확인용

    # ── 오늘부터! (start_date = 오늘, end_date > 오늘) ─────────
    event("seed:ft1", "뮤지컬 〈오늘의 온도〉", "공연", d(0), d(45),
          37.4784, 126.9516, "예술의전당 오페라극장", "서울 서초구 남부순환로 2406",
          tags=["뮤지컬"]),             # tags 로 musical 분리 확인용
    event("seed:ft2", "가을 단풍 축제", "축제", d(0), d(12),
          37.3830, 127.1200, "남한산성 도립공원", "경기 광주시 남한산성면"),
    event("seed:ft3", "현대미술 신소장품展", "전시", d(0), d(60),
          35.1595, 129.0600, "부산현대미술관", "부산 사하구 낙동남로 1191"),

    # ── 오늘만? 후보 (D-1~D-3 야외) — weather_verdict 채워지면 승격 ──
    event("seed:mt1", "강원 해변 라스트 페스티벌", "축제", d(-5), d(2),
          37.7500, 128.8960, "경포해변", "강원 강릉시 창해로"),
    event("seed:mt2", "가을 수목원 야간개장", "관광지", d(-20), d(3),
          37.7420, 127.1600, "국립수목원", "경기 포천시 소흘읍"),
]

ASTRO = [
    (today.isoformat(), 1, None, "목성 서구", "21:30"),
    (today.isoformat(), 2, None, "달·토성 근접", "23:10"),
]


def main() -> None:
    os.makedirs(os.path.dirname(os.path.abspath(DB_PATH)), exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    conn.executescript(SCHEMA)
    conn.executemany("INSERT OR REPLACE INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", EVENTS)
    conn.executemany(
        "INSERT OR REPLACE INTO astro_events "
        "(locdate, seq, title, event, event_time, crawled_at) VALUES (?,?,?,?,?,?)",
        [(*a, datetime.now(KST).isoformat()) for a in ASTRO],
    )
    conn.commit()
    n = conn.execute("SELECT COUNT(*) FROM events").fetchone()[0]
    a = conn.execute("SELECT COUNT(*) FROM astro_events").fetchone()[0]
    conn.close()
    print(f"기준일(KST) {today}  →  {DB_PATH}")
    print(f"events {n}건 · astro_events {a}건 시드 완료")


if __name__ == "__main__":
    main()
