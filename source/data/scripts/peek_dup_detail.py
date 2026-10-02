# scripts/peek_dup_detail.py
import sys, os, sqlite3, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import config
conn = sqlite3.connect(config.DB_PATH)
for kw in ("평화누리", "GHOST"):
    print(f"\n=== {kw} ===")
    for r in conn.execute("SELECT source, title, start_date, end_date, lat, lng, payload FROM events WHERE title LIKE ?", (f"%{kw}%",)):
        p = json.loads(r[6])
        print(f"[{r[0]}] {r[1][:35]} | {r[2]}~{r[3]} | ({r[4]:.4f},{r[5]:.4f}) | {p.get('location_name') or p.get('address')}")