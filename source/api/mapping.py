"""
파이프라인 Category(한글) → 앱 InterestCategory(영문 enum name) 변환.

앱은 UserPreferences.toJson() 에서 InterestCategory 를 c.name 으로 직렬화한다.
따라서 와이어 포맷은 한글 라벨이 아니라 영문 enum name 이어야 한다.
  잘못: {"category": "전시"}      → 앱이 파싱 실패
  올바름: {"category": "exhibition"}
"""

# data/schemas/event.py 의 Category 10종 → 앱 InterestCategory 9종
CATEGORY_MAP: dict[str, str] = {
    "전시": "exhibition",
    "공연": "performance",
    "축제": "festival",
    "천문": "astronomy",
    "스포츠": "sports",
    "팝업스토어": "popup",
    "대학축제": "festival",       # 앱에 대학축제 칩이 없다. 축제로 합친다.
    "관광지": "nature",
    "문화시설": "exhibition",     # 상설 전시 성격
    "기타": "localEvent",
}

# 앱에만 있는 칩. 파이프라인이 이 값을 직접 만들지 않는다.
#   musical  : KOPIS tags[0](genrenm)에서 분리 — 아래 to_app_category() 참고
#   나머지는 데이터 없음 → /meta/categories 가 hasData=false 로 알려준다
APP_CATEGORIES: tuple[str, ...] = (
    "exhibition", "performance", "musical", "popup", "festival",
    "sports", "nature", "astronomy", "localEvent",
)

_MUSICAL_GENRES = {"뮤지컬"}


def to_app_category(category: str, tags: list[str] | None = None) -> str:
    """
    한글 category → 앱 enum name.

    KOPIS 수집기(collectors/kopis.py:88)가 tags=[genrenm] 으로 장르를 담아둔다.
    덕분에 파이프라인을 건드리지 않고 API 계층에서 뮤지컬을 분리할 수 있다.
    """
    if category == "공연" and tags:
        if any(t.strip() in _MUSICAL_GENRES for t in tags):
            return "musical"
    return CATEGORY_MAP.get(category, "localEvent")


# 앱 InterestCategory 의 한글 라벨 (FE_APP/lib/models/interest_category.dart)
APP_CATEGORY_LABELS: dict[str, str] = {
    "exhibition": "전시",
    "performance": "공연",
    "musical": "뮤지컬",
    "popup": "팝업",
    "festival": "축제",
    "sports": "스포츠",
    "nature": "자연",
    "astronomy": "천문",
    "localEvent": "지역행사",
}
