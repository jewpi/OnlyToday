# scripts/test_tourapi_detail.py
import sys, os
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from collectors.tourapi import _fetch_detail

for cid in ["2756396", "2648460", "2748395"]:
    d = _fetch_detail(cid)
    print(cid, "→", d)