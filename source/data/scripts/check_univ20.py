"""univ20 상세 페이지 1건의 실제 구조 확인 — 파서 교정용"""
import re
import requests

url = "https://www.univ20.com/FunCalendar/Detail/1892"   # 팝업헌터X헌터
resp = requests.get(url, headers={"User-Agent": "onlytoday-pipeline (student project)"}, timeout=15)
text = re.sub(r"<[^>]+>", " ", resp.text)
text = re.sub(r"\s+", " ", text)

# 핵심 키워드 주변 문맥을 그대로 출력
for kw in ("운영 기간", "장소", "이벤트 유형"):
    m = re.search(re.escape(kw) + r".{0,120}", text)
    print(f"[{kw}] {m.group(0) if m else '(키워드 자체가 없음!)'}")
print("\n[og:title]", re.search(r'og:title"[^>]*content="([^"]+)"', resp.text))