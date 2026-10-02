"""manual 소스의 유령 레코드 정리 — CSV에서 삭제/수정된 건이 DB에 남은 경우"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import sqlite3
import config

conn = sqlite3.connect(config.DB_PATH)

# 삭제 전 확인 (뭘 지우는지 눈으로 보고 지우는 습관)
targets = list(conn.execute(
    "SELECT event_id, title FROM events WHERE source='manual' AND title LIKE '%OO%'"
))
print(f"삭제 대상 {len(targets)}건:")
for eid, title in targets:
    print(f"  - {title}")

cur = conn.execute("DELETE FROM events WHERE source='manual' AND title LIKE '%OO%'")
conn.commit()
print(f"\n삭제 완료: {cur.rowcount}건")

# 남은 manual 건수 확인
remain = conn.execute("SELECT COUNT(*) FROM events WHERE source='manual'").fetchone()[0]
print(f"남은 manual 레코드: {remain}건 (기대값: 14)")
conn.close()