"""KOPIS 상세: sty(줄거리) 실제 채움률 표본 확인"""
import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import re, requests, config, sqlite3

HEADERS = {"User-Agent": "onlytoday-pipeline/1.0 (SSAFY student project)"}
conn = sqlite3.connect(config.DB_PATH)
today = config.today_kst().isoformat()
ids = [r[0] for r in conn.execute(
    "SELECT SUBSTR(event_id, 7) FROM events WHERE source='kopis' AND end_date >= ? LIMIT 15", (today,)
)]

has_sty = 0
for mid in ids:
    r = requests.get(f"http://www.kopis.or.kr/openApi/restful/pblprfr/{mid}",
                      params={"service": config.KOPIS_API_KEY}, headers=HEADERS, timeout=15)
    sty = re.search(r"<sty>(.*?)</sty>", r.text, re.DOTALL)
    val = (sty.group(1).strip() if sty else "")
    print(f"{mid}: sty={'있음(' + str(len(val)) + '자)' if val else '없음'}")
    if val: has_sty += 1
    time.sleep(0.3)

print(f"\n표본 {len(ids)}건 중 sty 있음: {has_sty}건")