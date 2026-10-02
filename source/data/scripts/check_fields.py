"""booking_info / contact 필드가 실제 저장됐는지 소스별 확인"""
import json
import sqlite3

import config

conn = sqlite3.connect(config.DB_PATH)

for source in ("culture_exhibit", "kopis", "tourapi"):
    print(f"\n[{source}] 샘플 3건")
    for title, payload in conn.execute(
        "SELECT title, payload FROM events WHERE source = ? LIMIT 3", (source,)
    ):
        p = json.loads(payload)
        print(f"  ■ {title[:35]}")
        print(f"     price: {p.get('price')} | booking_info: {p.get('booking_info')} | contact: {p.get('contact')}")

# 채워진 비율 집계 (품질 지표)
print("\n[필드 채움률]")
total = conn.execute("SELECT COUNT(*) FROM events").fetchone()[0]
for field in ("booking_info", "contact", "price"):
    filled = conn.execute(
        f"SELECT COUNT(*) FROM events WHERE json_extract(payload, '$.{field}') IS NOT NULL"
    ).fetchone()[0]
    print(f"   {field}: {filled}/{total} ({filled/total:.0%})")

conn.close()