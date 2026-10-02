# scripts/probe_detail_common2.py
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import requests, config

r = requests.get("http://apis.data.go.kr/B551011/KorService2/detailCommon2",
    params={"serviceKey": config.TOUR_API_KEY, "contentId": "2756396",
            "MobileOS": "ETC", "MobileApp": "onlytoday", "_type": "json",
            "numOfRows": 1, "pageNo": 1}, timeout=15)
print(r.status_code)
print(r.text[:300])