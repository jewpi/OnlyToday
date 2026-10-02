"""격리 테이블 현황"""
import sqlite3
import config

conn = sqlite3.connect(config.DB_PATH)
print("[격리 현황 — 소스별/사유별]")
for src, reason, cnt in conn.execute(
    "SELECT source, substr(reason, 1, 40), COUNT(*) FROM quarantine "
    "GROUP BY source, substr(reason, 1, 40) ORDER BY 3 DESC LIMIT 10"
):
    print(f"   {src} | {reason}... | {cnt}건")
total = conn.execute("SELECT COUNT(*) FROM quarantine").fetchone()[0]
print(f"   총 {total}건 격리")
conn.close()