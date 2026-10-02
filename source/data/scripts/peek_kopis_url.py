import sys, os, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config
conn = sqlite3.connect(config.DB_PATH)
for (p,) in conn.execute("SELECT payload FROM events WHERE source='kopis' LIMIT 3"):
    print(json.loads(p).get("source_url"))