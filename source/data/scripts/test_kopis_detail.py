# scripts/test_kopis_detail.py
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from collectors.kopis import _fetch_kopis_detail

for mid in ["PF299658", "PF297142", "PF299806"]:
    d = _fetch_kopis_detail(mid)
    print(mid, "→ relates:", len(d["relates"]), "sty:", "있음" if d["sty"] else "없음")