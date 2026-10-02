"""image_url 품질 점검 — 소스별 채움률·http 비율·샘플"""
import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

conn = sqlite3.connect(config.DB_PATH)
rows = conn.execute("SELECT source, payload FROM events").fetchall()

stat = {}
for src, p in rows:
    url = (json.loads(p).get("image_url") or "").strip()
    s = stat.setdefault(src, {"total": 0, "has": 0, "http": 0, "samples": []})
    s["total"] += 1
    if url:
        s["has"] += 1
        if url.startswith("http://"): s["http"] += 1
        if len(s["samples"]) < 3: s["samples"].append(url)

for src, s in stat.items():
    pct = s["has"] / s["total"] * 100 if s["total"] else 0
    print(f"[{src}] {s['has']}/{s['total']} ({pct:.0f}%)  http:// {s['http']}건")
    for u in s["samples"]: print(f"    {u}")
conn.close()