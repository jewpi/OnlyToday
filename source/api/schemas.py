'''Public API schemas shared with the Flutter client.'''
from datetime import date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field
from pydantic.alias_generators import to_camel


class CamelModel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class RecommendationOut(CamelModel):
    id: str
    title: str
    category: str
    place: str
    section: str
    reason: str
    today_score: int

    # ── 앱이 nullable 로 받는 필드 ──
    start_date: date | None = None
    end_date: date | None = None   # 유성우·영화처럼 종료일 없는 카드가 이미 존재
    badge: str | None = None       # 기간 라벨 직접 지정 (예: "오늘 밤 관측")

    # 천문현상은 전국 공통이라 기준점이 없다. 예전에는 앱이 non-nullable 로
    # 받아서 0.0 을 보냈는데, 화면에 "0.0km" 로 찍혀 가까운 행사처럼 보였다.
    # 앱이 nullable 로 바꿔줘서 이제 null 을 보낸다 (2026-09-11).
    distance_km: float | None = None
    lat: float | None = Field(default=None, ge=-90, le=90)
    lng: float | None = Field(default=None, ge=-180, le=180)

    # 원본 사이트(KOPIS 포스터 등) URL 또는 서버가 캐시한 AI 대체 이미지 URL.
    # 전부 https 다. 안드로이드가 평문 HTTP 를 차단하므로 수집 시점에 정규화한다.
    # 생성 작업이 아직 끝나지 않았거나 비활성이면 null일 수 있다.
    image_url: str | None = None
    is_ai_generated: bool = False
    weather_last_chance: bool = False
    weather_adverse: bool = False
    weather_penalty: int = 0
    weather_reason: str | None = None

    # 추천 이유 중 사용자 행동 근거만 ('최근 본 …와 비슷해요'). 콘텐츠 한 줄
    # 소개와 합칠 때 종류(similar/revisit/frequent/nearby)에 맞는 문장으로 잇는다.
    reason_basis: str | None = None
    reason_basis_kind: str | None = None

    is_highlighted: bool = False
    source_url: str | None = None
    rule_score: int | None = None
    content_similarity: float | None = None
    behavior_preference: float | None = None
    explicit_interest_match: bool | None = None
    ranker_score: float | None = None
    ml_probability: float | None = None


class SectionsOut(CamelModel):
    only_today: list[RecommendationOut]
    from_today: list[RecommendationOut]
    maybe_today: list[RecommendationOut]


class PersonalizationOut(CamelModel):
    mode: Literal['rules', 'hybrid']
    behavior_count: int
    model_version: str | None = None
    synthetic_training_data: bool = False
    content_based_applied: bool = False
    ranker_applied: bool = False


class RecommendationsResponse(CamelModel):
    request_id: str
    base_date: date
    generated_at: datetime
    origin: dict
    sections: SectionsOut
    notes: list[str] = Field(default_factory=list)
    personalization: PersonalizationOut | None = None


class InteractionIn(CamelModel):
    client_event_id: str | None = Field(default=None, min_length=16, max_length=128)
    user_id: str | None = Field(default=None, min_length=1, max_length=128)
    content_id: str = Field(min_length=1, max_length=128)
    action: Literal['IMPRESSION', 'CLICK', 'DETAIL_VIEW', 'LIKE', 'SHARE', 'DISLIKE']
    occurred_at: datetime | None = None
    request_id: str | None = Field(default=None, max_length=128)
    section: Literal['onlyToday', 'fromToday', 'maybeToday'] | None = None
    position: int | None = Field(default=None, ge=0)
    rule_score: int | None = Field(default=None, ge=0, le=100)
    ml_probability: float | None = Field(default=None, ge=0, le=1)
    content_similarity: float | None = Field(default=None, ge=0, le=1)
    behavior_preference: float | None = Field(default=None, ge=-1, le=1)
    explicit_interest_match: bool | None = None
    distance_km: float | None = Field(default=None, ge=0)
    ranker_score: float | None = None
    weather_adverse: bool | None = None
    weather_penalty: int | None = Field(default=None, ge=0, le=100)


class InteractionBatchIn(CamelModel):
    interactions: list[InteractionIn] = Field(min_length=1, max_length=200)


class InteractionAcceptedOut(CamelModel):
    accepted: bool
    accepted_count: int = 1


class SocialAuthIn(CamelModel):
    provider: Literal['kakao', 'google']
    credential: str = Field(min_length=10, max_length=8192)
    anonymous_user_id: str | None = Field(
        default=None,
        min_length=10,
        max_length=128,
        pattern=r'^device-[A-Za-z0-9-]+$',
    )


class AccountUserOut(CamelModel):
    id: str
    nickname: str
    profile_image_url: str | None = None
    provider: Literal['kakao', 'google']


class SocialAuthOut(CamelModel):
    access_token: str
    token_type: Literal['bearer'] = 'bearer'
    expires_at: datetime
    user: AccountUserOut


class LogoutOut(CamelModel):
    logged_out: bool


class FavoriteSyncIn(CamelModel):
    items: list[RecommendationOut] = Field(default_factory=list, max_length=500)
    removed_ids: list[str] = Field(default_factory=list, max_length=500)


class FavoriteListOut(CamelModel):
    items: list[RecommendationOut] = Field(default_factory=list)


class FavoriteMutationOut(CamelModel):
    synced: bool


class CategoryMetaOut(CamelModel):
    category: str
    label: str
    has_data: bool
    count: int


class WorkerStatusOut(CamelModel):
    """배치 워커가 마지막으로 돈 결과. 키 값은 담지 않는다."""

    ran_at: str
    key_configured: bool
    candidates: int = 0
    attempted: int = 0
    generated: int = 0
    note: str | None = None


class HealthOut(CamelModel):
    status: str
    base_date: date
    server_time_kst: datetime
    db_path: str
    db_reachable: bool
    event_total: int
    event_active: int
    weather_verdict_available: bool
    interaction_store_reachable: bool = False
    personalization_ready: bool = False
    ranker_ready: bool = False
    ranker_model_version: str | None = None
    ranker_synthetic_training_data: bool = False
    account_store_reachable: bool = False
    account_auth_providers: list[Literal['kakao', 'google']] = Field(
        default_factory=list
    )
    # 서버에 들어가지 않고도 포스터·설명문 워커가 살아 있는지, 키가 있는지 본다.
    generated_posters_total: int = 0
    content_blurbs_total: int = 0
    poster_worker: WorkerStatusOut | None = None
    blurb_worker: WorkerStatusOut | None = None
    # 사용자 신고 누적 수. 운영자가 들여다볼 신호.
    reports_total: int = 0


class SearchIntentIn(CamelModel):
    """말로 한(또는 친) 검색 문장. 앱 규칙이 해석하지 못한 것만 온다."""

    query: str = Field(min_length=1, max_length=200)


class SearchIntentOut(CamelModel):
    understood: bool
    category: str | None = None
    keywords: list[str] = Field(default_factory=list)
    max_distance_km: float | None = None
    # rules / gemini / none(키 없음) / error(모델 호출 실패)
    source: str = 'none'


class ReviewIn(CamelModel):
    """리뷰 쓰기·고치기. 비로그인 사용자는 user_id(device-…)로 자신을 밝힌다."""

    rating: int = Field(ge=1, le=5)
    body: str = Field(default='', max_length=300)
    user_id: str | None = Field(default=None, max_length=128)


class ReviewOut(CamelModel):
    id: str
    nickname: str
    profile_image_url: str | None = None
    rating: int
    body: str
    created_at: datetime
    updated_at: datetime
    # 요청한 사람이 쓴 리뷰인지. 작성자 식별자는 응답에 넣지 않는다.
    mine: bool = False


class ReviewListOut(CamelModel):
    items: list[ReviewOut] = Field(default_factory=list)
    count: int = 0
    average_rating: float | None = None
    # 요청한 사람의 리뷰. 목록에도 들어 있지만 편집 폼 채우기용으로 따로 준다.
    mine: ReviewOut | None = None


class MeetupIn(CamelModel):
    """동행 모집 글. 비로그인 사용자는 user_id(device-…)로 자신을 밝힌다."""

    capacity: int = Field(ge=2, le=4)
    meet_at: str = Field(min_length=1, max_length=60)
    note: str = Field(default='', max_length=100)
    # 콘텐츠 종료일. 이 날이 지나면 목록에서 사라진다. 앱이 콘텐츠 정보에서 넣는다.
    end_date: date
    user_id: str | None = Field(default=None, max_length=128)


class MeetupMemberOut(CamelModel):
    nickname: str
    profile_image_url: str | None = None
    mine: bool = False


class MeetupOut(CamelModel):
    id: str
    host_nickname: str
    host_profile_image_url: str | None = None
    capacity: int
    member_count: int
    members: list[MeetupMemberOut] = Field(default_factory=list)
    meet_at: str
    note: str
    end_date: date
    created_at: datetime
    # 요청한 사람이 올린 글인지 / 참여 중인지 / 인원이 다 찼는지.
    mine: bool = False
    joined: bool = False
    full: bool = False


class MeetupListOut(CamelModel):
    items: list[MeetupOut] = Field(default_factory=list)
    count: int = 0


class MeetupMessageIn(CamelModel):
    body: str = Field(min_length=1, max_length=300)
    user_id: str | None = Field(default=None, max_length=128)


class MeetupMessageOut(CamelModel):
    id: str
    nickname: str
    body: str
    created_at: datetime
    mine: bool = False


class MeetupMessageListOut(CamelModel):
    items: list[MeetupMessageOut] = Field(default_factory=list)
    # 다음 폴링에서 after 로 넘길 값. 서버 시각 기준이라 기기 시계와 어긋나지 않는다.
    server_time: datetime
    member_count: int = 0


class ReportIn(CamelModel):
    """리뷰·동행 모집 글·방 메시지 신고."""

    target_type: Literal['review', 'meetup', 'meetup_message']
    target_id: str = Field(min_length=1, max_length=64)
    reason: Literal['spam', 'abuse', 'inappropriate', 'other']
    detail: str = Field(default='', max_length=200)
    user_id: str | None = Field(default=None, max_length=128)


class ReportOut(CamelModel):
    reported: bool
    # 이 신고로 대상이 목록에서 숨겨졌는지.
    hidden: bool = False


class ProfileIn(CamelModel):
    """표시 이름 바꾸기. 비로그인 사용자는 user_id(device-…)로 자신을 밝힌다."""

    nickname: str = Field(min_length=1, max_length=40)
    user_id: str | None = Field(default=None, max_length=128)


class ProfileOut(CamelModel):
    nickname: str
    # 사용자가 직접 정한 이름인지(false 면 소셜 닉네임이나 '익명 xxxx').
    custom: bool = False
    anonymous: bool = True
