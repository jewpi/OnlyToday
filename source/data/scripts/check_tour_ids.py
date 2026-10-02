"""구석구석 kfes 페이지 ID(cmsCntntsId)가 TourAPI contentid와 같은 체계인지 확인"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config

ids = ["2756396", "2648460", "1291408", "2748395"]
conn = sqlite3.connect(config.DB_PATH)
for i in ids:
    row = conn.execute("SELECT title, start_date, end_date FROM events WHERE event_id = ?", (f"tourapi:{i}",)).fetchone()
    print(f"{i}: {row if row else 'DB에 없음'}")
conn.close()