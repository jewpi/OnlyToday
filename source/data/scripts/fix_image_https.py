"""기존 DB의 image_url http→https 일괄 정규화 (수집 창 밖 옛 레코드 정리)

수집기(_https)는 앞으로 들어올 행만 고친다. 이미 저장된 행은 그 행이 다시
수집 창에 들어와 upsert 될 때까지 http 로 남는다. 안드로이드는 평문 HTTP 를
차단하므로 그 사이 앱에서 이미지가 깨진다. 이 스크립트가 그 간극을 메운다.

소스를 가리지 않는다. kopis 가 압도적으로 많지만 tourapi·전시에도 소수 섞여
있고, 한 소스만 고치면 나머지가 조용히 남는다.

  python -m scripts.fix_image_https --dry-run   # 바꿀 건수만 보고
  python -m scripts.fix_image_https             # 실제 반영
"""
import sys, os, json, argparse
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config
from collections import Counter

ap = argparse.ArgumentParser()
ap.add_argument("--dry-run", action="store_true", help="쓰지 않고 건수만 출력")
args = ap.parse_args()

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT event_id, source, payload FROM events").fetchall()

per = Counter()
updates = []
for eid, src, p in rows:
    d = json.loads(p)
    url = d.get("image_url") or ""
    if url.startswith("http://"):
        d["image_url"] = url.replace("http://", "https://", 1)
        updates.append((json.dumps(d, ensure_ascii=False), eid))
        per[src] += 1

for src, n in per.most_common():
    print(f"  {src:<18}{n:>6}건")
print(f"  {'합계':<18}{len(updates):>6}건")

if args.dry_run:
    print("\n--dry-run 이므로 쓰지 않았습니다.")
else:
    conn.executemany("UPDATE events SET payload = ? WHERE event_id = ?", updates)
    conn.commit()
    left = sum(1 for (p,) in conn.execute("SELECT payload FROM events")
               if (json.loads(p).get("image_url") or "").startswith("http://"))
    print(f"\n정규화 완료. 남은 http: {left}건")
conn.close()
