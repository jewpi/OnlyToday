"""KOPIS 상세 API 응답 실물 확인 — 줄거리·예매처 필드 형태 파악"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import requests, config

DETAIL_URL = "http://www.kopis.or.kr/openApi/restful/pblprfr/PF299658"  # 아까 봤던 공연 ID
HEADERS = {"User-Agent": "onlytoday-pipeline/1.0 (SSAFY student project)"}

r = requests.get(DETAIL_URL, params={"service": config.KOPIS_API_KEY}, headers=HEADERS, timeout=15)
print(r.status_code)
print(r.text[:2500])