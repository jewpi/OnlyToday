"""TourAPI kfes 상세 링크 실측 — 진행 중/예정 행사의 URL이 실제로 열리는지 확인, payload에 kfes_ok 저장"""
import sys, os, json, time
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, requests, config

HEADERS = {"User-Agent": "onlytoday-pipeline/1.0 (SSAFY student project)"}
NOT_FOUND = "요청하신 페이지를 찾을 수 없거나"

today = config.today_kst().isoformat()
conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute(
    "SELECT event_id, title, payload FROM events WHERE source='tourapi' AND end_date >= ?", (today,)
).fetchall()
print(f"검사 대상 {len(rows)}건 (진행 중/예정)\n")

ok = bad = 0
bad_titles = []
for i, (eid, title, p) in enumerate(rows, 1):
    d = json.loads(p)
    url = d["source_url"]
    try:
        r = requests.get(url, headers=HEADERS, timeout=15)
        alive = (r.status_code == 200) and (NOT_FOUND not in r.text)
    except requests.RequestException:
        alive = False
    d["kfes_ok"] = alive
    conn.execute("UPDATE events SET payload=? WHERE event_id=?", (json.dumps(d, ensure_ascii=False), eid))
    if alive: ok += 1
    else:
        bad += 1; bad_titles.append(title)
    if i % 25 == 0:
        conn.commit(); print(f"  {i}/{len(rows)}  열림 {ok} / 없음 {bad}")
    time.sleep(0.5)

conn.commit(); conn.close()
print(f"\n결과: 열림 {ok}건 ({ok/len(rows):.0%}) / 없음 {bad}건")
print("없음 샘플:", bad_titles[:10])