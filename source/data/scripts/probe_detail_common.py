"""detailCommon2 응답 실물 확인 — 최소 파라미터로 시작해 점진적으로 확장"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import requests, config

# 1단계: 최소 구성 (Y/N 플래그 없이)
params = {
    "serviceKey": config.TOUR_API_KEY,
    "contentId": "2756396",
    "MobileOS": "ETC", "MobileApp": "onlytoday", "_type": "json",
    "numOfRows": 1, "pageNo": 1,
}
r = requests.get("http://apis.data.go.kr/B551011/KorService2/detailCommon2", params=params, timeout=15)
print("=== 최소 구성 ===")
print(r.status_code)
print(r.text[:1500])