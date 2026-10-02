"""예매 정보 필드 스팟 체크 — raw_data에 뭐가 들어있는지 소스별 확인"""
import json
import sqlite3

import config

conn = sqlite3.connect(config.DB_PATH)

print("=" * 60)
print("[전시 culture_exhibit] 예매 관련 필드 (3건 샘플)")
print("=" * 60)
for (payload,) in conn.execute(
    "SELECT payload FROM events WHERE source='culture_exhibit' LIMIT 3"
):
    r = json.loads(payload)["raw_data"]
    print(f"■ {r.get('TITLE', '')[:30]}")
    for k in ("SPATIAL_COVERAGE", "CHARGE", "URL", "CONTACT_POINT", "SUB_DESCRIPTION"):
        v = str(r.get(k, "")).strip()
        print(f"   {k}: {v[:70] if v else '(비어있음)'}")

print()
print("=" * 60)
print("[공연 kopis] 목록 응답 필드 전체 (1건)")
print("=" * 60)
(payload,) = conn.execute(
    "SELECT payload FROM events WHERE source='kopis' LIMIT 1"
).fetchone()
r = json.loads(payload)["raw_data"]
for k, v in r.items():
    print(f"   {k}: {str(v)[:70]}")

print()
print("=" * 60)
print("[축제 tourapi] 목록 응답 필드 전체 (1건)")
print("=" * 60)
(payload,) = conn.execute(
    "SELECT payload FROM events WHERE source='tourapi' LIMIT 1"
).fetchone()
r = json.loads(payload)["raw_data"]
for k, v in r.items():
    print(f"   {k}: {str(v)[:70]}")

conn.close()