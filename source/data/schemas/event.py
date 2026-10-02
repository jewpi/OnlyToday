"""
"오늘만" 통합 이벤트 스키마.

설계 원칙:
- Tier 1 (필수): 없으면 추천 후보가 될 수 없는 필드 → Pydantic 필수 필드
- Tier 2 (중요): 없으면 품질이 떨어지지만 서비스는 가능 → Optional
- Tier 3 (선택): 있으면 좋음 → Optional
- 메타: 파이프라인 운영용 (사용자에겐 안 보임)

모든 수집기(collector)는 소스별 응답을 이 스키마로 변환해서 반환해야 한다.
"""
from datetime import date, datetime
from enum import Enum
from typing import Optional

from pydantic import BaseModel, Field, field_validator


class Category(str, Enum):
    EXHIBITION = "전시"
    PERFORMANCE = "공연"      # 연극/뮤지컬/콘서트 (KOPIS)
    FESTIVAL = "축제"
    ASTRONOMY = "천문"
    SPORTS = "스포츠"
    POPUP = "팝업스토어"
    UNIV_FESTIVAL = "대학축제"
    ATTRACTION = "관광지"
    CULTURE_FACILITY = "문화시설"
    ETC = "기타"


class DateConfidence(str, Enum):
    CONFIRMED = "confirmed"    # 공식 소스의 명시적 날짜
    ESTIMATED = "estimated"    # 규칙 기반 추정 (예: 영화 개봉일 + 평균 상영기간)
    INFERRED = "inferred"      # 텍스트 파싱 등 간접 유도


class GeoPoint(BaseModel):
    lat: float = Field(..., ge=33.0, le=39.5, description="위도 (한국 범위 검증)")
    lng: float = Field(..., ge=124.0, le=132.0, description="경도 (한국 범위 검증)")
    # 주의: 카카오 로컬 API 응답은 x=경도, y=위도. 매핑 시 순서 조심!


class Event(BaseModel):
    # ── Tier 1: 필수 ─────────────────────────────────────────
    event_id: str = Field(..., description="내부 고유 ID. '{source}:{원본ID}' 형식 권장")
    title: str = Field(..., min_length=1)
    category: Category
    end_date: date = Field(..., description="종료일. 서비스의 심장")
    location_point: GeoPoint
    source: str = Field(..., description="tourapi | kopis | openweather | crawl_xxx 등")
    source_url: str = Field(..., description="원본 링크. 결측 시 사용자 위임의 탈출구")
    crawled_at: datetime

    # ── Tier 2: 중요 ─────────────────────────────────────────
    start_date: Optional[date] = None
    description: Optional[str] = Field(None, description="임베딩 품질을 좌우. 최대한 풍부하게")
    location_name: Optional[str] = None
    address: Optional[str] = None
    operating_hours: Optional[str] = None
    is_weather_sensitive: Optional[bool] = Field(None, description="파생 필드 (규칙 기반 분류)")
    weather_factors: list[str] = Field(default_factory=list, description="예: ['강수', '개화']")
    is_outdoor: Optional[bool] = Field(None, description="파생 필드")

    # ── Tier 3: 선택 ─────────────────────────────────────────
    price: Optional[str] = None          # (기존)
    booking_info: Optional[str] = Field(None, description="예매/입장 안내 (무료|현장|예매 텍스트)")
    contact: Optional[str] = Field(None, description="문의처")
    image_url: Optional[str] = None
    organizer: Optional[str] = None
    tags: list[str] = Field(default_factory=list)

    # ── 메타 (파이프라인 운영용) ──────────────────────────────
    date_confidence: DateConfidence = DateConfidence.CONFIRMED
    raw_data: Optional[dict] = Field(None, description="원본 응답 보관. 재크롤링 없이 재추출용")
    dedup_group_id: Optional[str] = None

    @field_validator("end_date")
    @classmethod
    def end_date_not_ancient(cls, v: date) -> date:
        """종료일이 지나치게 과거면 수집 버그일 가능성이 높다. 여기서 잡는다."""
        if v < date(2020, 1, 1):
            raise ValueError(f"end_date가 비정상적으로 과거입니다: {v}")
        return v

    @property
    def d_day(self) -> int:
        """오늘 기준 D-Day. 0이면 '오늘만!' 대상."""
        return (self.end_date - date.today()).days

    @property
    def is_today_last(self) -> bool:
        return self.d_day == 0


class QuarantinedEvent(BaseModel):
    """Tier 1 결측으로 격리된 데이터. 버리지 않고 보관해 소스 품질 통계를 만든다."""
    source: str
    raw_data: dict
    missing_fields: list[str]
    quarantined_at: datetime
    reason: str
