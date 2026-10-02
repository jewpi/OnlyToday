"""KOPIS 400 진단 — 응답 본문 확인"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import requests, config
from datetime import date, timedelta

today = date.today()
params = {
    "service": config.KOPIS_API_KEY,
    "stdate": (today - timedelta(days=7)).strftime("%Y%m%d"),
    "eddate": (today + timedelta(days=90)).strftime("%Y%m%d"),
    "rows": 100,
}
for page in (1, 2):
    r = requests.get("http://www.kopis.or.kr/openApi/restful/pblprfr", params={**params, "cpage": page}, timeout=30)
    print(f"\n=== cpage={page} → HTTP {r.status_code} ===")
    print(r.text[:600])