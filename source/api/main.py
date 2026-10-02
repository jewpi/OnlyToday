'''Today service API: recommendations, metadata, and user interactions.'''
import sqlite3
from datetime import datetime, timezone
from uuid import uuid4

from fastapi import Depends, FastAPI, Header, HTTPException, Path, Query, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse

import config
import auth_store
import db
import interaction_store
import content_blurbs
import generated_posters
import reviews
import search_intent
import worker_status
import mapping
import meetups
import personalization
import pinned
import profiles
import reports
import service
import social_auth
from schemas import (
    AccountUserOut,
    CategoryMetaOut,
    FavoriteListOut,
    FavoriteMutationOut,
    FavoriteSyncIn,
    HealthOut,
    InteractionAcceptedOut,
    InteractionBatchIn,
    InteractionIn,
    LogoutOut,
    MeetupIn,
    MeetupListOut,
    MeetupMessageIn,
    MeetupMessageListOut,
    MeetupMessageOut,
    MeetupOut,
    PersonalizationOut,
    ProfileIn,
    ProfileOut,
    RecommendationOut,
    ReportIn,
    ReportOut,
    ReviewIn,
    ReviewListOut,
    ReviewOut,
    SearchIntentIn,
    SearchIntentOut,
    RecommendationsResponse,
    SectionsOut,
    SocialAuthIn,
    SocialAuthOut,
)


app = FastAPI(
    title='오늘만 API',
    version='1.2.0',
    description='오늘 이용 가능한 콘텐츠를 규칙 및 개인화 모델로 추천합니다.',
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=['*'],
    allow_methods=['GET', 'POST', 'PUT', 'DELETE'],
    allow_headers=['*'],
)

SECTION_ALIASES = {
    'onlytoday': 'onlyToday',
    'only_today': 'onlyToday',
    'fromtoday': 'fromToday',
    'from_today': 'fromToday',
    'maybetoday': 'maybeToday',
    'maybe_today': 'maybeToday',
}


def _section(raw: str | None) -> str | None:
    if not raw:
        return None
    key = raw.strip().replace('-', '_').lower()
    if key not in SECTION_ALIASES:
        raise HTTPException(
            status_code=400,
            detail=f'지원하지 않는 section: {raw} (onlyToday | fromToday | maybeToday)',
        )
    return SECTION_ALIASES[key]


def _interests(raw: str | None) -> set[str]:
    if not raw:
        return set()
    valid = set(mapping.APP_CATEGORIES)
    return {token.strip() for token in raw.split(',') if token.strip() in valid}


def _bearer_token(authorization: str | None) -> str | None:
    if authorization is None:
        return None
    scheme, separator, token = authorization.partition(' ')
    if separator != ' ' or scheme.lower() != 'bearer' or not token.strip():
        raise HTTPException(status_code=401, detail='로그인 인증 형식이 올바르지 않습니다.')
    return token.strip()


def _session_user(authorization: str | None, *, required: bool = False):
    token = _bearer_token(authorization)
    if token is None:
        if required:
            raise HTTPException(status_code=401, detail='로그인이 필요합니다.')
        return None
    try:
        user = auth_store.resolve_session(token)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='계정 저장소를 확인할 수 없습니다.') from exc
    if user is None:
        raise HTTPException(status_code=401, detail='로그인이 만료되었습니다.')
    return user


def _actor_user_id(
    authorization: str | None,
    anonymous_user_id: str | None,
    *,
    required: bool = False,
) -> str | None:
    account = _session_user(authorization)
    if account is not None:
        return account.id
    if anonymous_user_id:
        if anonymous_user_id.startswith('device-'):
            return anonymous_user_id
        raise HTTPException(status_code=401, detail='익명 사용자 식별자가 올바르지 않습니다.')
    if required:
        raise HTTPException(status_code=401, detail='사용자 식별자가 필요합니다.')
    return None


def _account_out(user) -> AccountUserOut:
    return AccountUserOut(
        id=user.id,
        nickname=user.nickname,
        profile_image_url=user.profile_image_url,
        provider=user.provider,
    )


@app.get('/api/v1/health', response_model=HealthOut, tags=['meta'])
def health() -> HealthOut:
    today = service.today_kst()
    reachable, total, active, verdict = False, 0, 0, False
    try:
        conn = db.open_conn()
        try:
            reachable = True
            total = conn.execute('SELECT COUNT(*) FROM events').fetchone()[0]
            active = conn.execute(
                'SELECT COUNT(*) FROM events WHERE end_date >= ?',
                (today.isoformat(),),
            ).fetchone()[0]
            verdict = db.table_exists(conn, 'weather_verdict')
        finally:
            conn.close()
    except sqlite3.Error:
        pass

    interaction_reachable = interaction_store.reachable()
    account_reachable = auth_store.reachable()
    ranker_ready, ranker_version, ranker_synthetic = personalization.ranker_status()

    # 워커 상태는 진단 정보다. 상태 저장소가 아프다고 health 자체를 깨지 않는다.
    posters_total = blurbs_total = reports_total = 0
    poster_status = blurb_status = None
    try:
        posters_total = generated_posters.count()
        blurbs_total = content_blurbs.count()
        poster_status = worker_status.read(worker_status.POSTER)
        blurb_status = worker_status.read(worker_status.BLURB)
        reports_total = reports.count()
    except (OSError, sqlite3.Error):
        pass

    return HealthOut(
        generated_posters_total=posters_total,
        content_blurbs_total=blurbs_total,
        poster_worker=poster_status,
        blurb_worker=blurb_status,
        reports_total=reports_total,
        status='ok' if reachable and interaction_reachable and account_reachable else 'degraded',
        base_date=today,
        server_time_kst=datetime.now(config.KST),
        db_path=config.DB_PATH,
        db_reachable=reachable,
        event_total=total,
        event_active=active,
        weather_verdict_available=verdict,
        interaction_store_reachable=interaction_reachable,
        personalization_ready=personalization.ready(),
        ranker_ready=ranker_ready,
        ranker_model_version=ranker_version,
        ranker_synthetic_training_data=ranker_synthetic,
        account_store_reachable=account_reachable,
        account_auth_providers=social_auth.configured_providers(),
    )


@app.post('/api/v1/auth/social', response_model=SocialAuthOut, tags=['auth'])
def social_sign_in(body: SocialAuthIn) -> SocialAuthOut:
    try:
        identity = social_auth.verify_social_credential(body.provider, body.credential)
        session = auth_store.create_account_session(
            provider=identity.provider,
            provider_subject=identity.subject,
            nickname=identity.nickname,
            profile_image_url=identity.profile_image_url,
            anonymous_user_id=body.anonymous_user_id,
        )
    except social_auth.SocialAuthConfigurationError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    except social_auth.SocialAuthProviderUnavailableError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    except social_auth.SocialAuthError as exc:
        raise HTTPException(status_code=401, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='계정을 저장할 수 없습니다.') from exc
    return SocialAuthOut(
        access_token=session.access_token,
        expires_at=session.expires_at,
        user=_account_out(session.user),
    )


@app.get('/api/v1/auth/me', response_model=AccountUserOut, tags=['auth'])
def current_account(
    authorization: str | None = Header(None),
) -> AccountUserOut:
    return _account_out(_session_user(authorization, required=True))


@app.post('/api/v1/auth/logout', response_model=LogoutOut, tags=['auth'])
def account_logout(
    authorization: str | None = Header(None),
) -> LogoutOut:
    _session_user(authorization, required=True)
    token = _bearer_token(authorization)
    try:
        logged_out = auth_store.revoke_session(token or '')
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='로그아웃을 처리할 수 없습니다.') from exc
    return LogoutOut(logged_out=logged_out)


@app.get('/api/v1/favorites', response_model=FavoriteListOut, tags=['favorites'])
def account_favorites(
    authorization: str | None = Header(None),
) -> FavoriteListOut:
    user = _session_user(authorization, required=True)
    try:
        return FavoriteListOut(items=auth_store.list_favorites(user.id))
    except (OSError, sqlite3.Error, ValueError) as exc:
        raise HTTPException(status_code=503, detail='찜 목록을 불러올 수 없습니다.') from exc


@app.post(
    '/api/v1/favorites',
    response_model=FavoriteMutationOut,
    tags=['favorites'],
)
def save_account_favorite(
    body: RecommendationOut,
    authorization: str | None = Header(None),
) -> FavoriteMutationOut:
    user = _session_user(authorization, required=True)
    try:
        auth_store.upsert_favorite(
            user.id,
            body.model_dump(mode='json', by_alias=True),
        )
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='찜을 저장할 수 없습니다.') from exc
    return FavoriteMutationOut(synced=True)


@app.delete(
    '/api/v1/favorites/{content_id}',
    response_model=FavoriteMutationOut,
    tags=['favorites'],
)
def delete_account_favorite(
    content_id: str = Path(min_length=1, max_length=128),
    authorization: str | None = Header(None),
) -> FavoriteMutationOut:
    user = _session_user(authorization, required=True)
    try:
        auth_store.delete_favorite(user.id, content_id)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='찜을 해제할 수 없습니다.') from exc
    return FavoriteMutationOut(synced=True)


@app.post(
    '/api/v1/favorites/sync',
    response_model=FavoriteListOut,
    tags=['favorites'],
)
def sync_account_favorites(
    body: FavoriteSyncIn,
    authorization: str | None = Header(None),
) -> FavoriteListOut:
    user = _session_user(authorization, required=True)
    try:
        items = auth_store.sync_favorites(
            user.id,
            [item.model_dump(mode='json', by_alias=True) for item in body.items],
            body.removed_ids,
        )
        return FavoriteListOut(items=items)
    except (OSError, sqlite3.Error, ValueError) as exc:
        raise HTTPException(status_code=503, detail='찜 목록을 동기화할 수 없습니다.') from exc


@app.get(
    '/api/v1/recommendations',
    response_model=RecommendationsResponse,
    tags=['recommendations'],
    include_in_schema=False,
)
@app.get(
    '/api/v1/recommend',
    response_model=RecommendationsResponse,
    tags=['recommendations'],
)
def recommendations(
    lat: float | None = Query(None, description='사용자 위도'),
    lng: float | None = Query(None, description='사용자 경도'),
    radius_km: float | None = Query(None, alias='radiusKm', gt=0),
    category: str | None = Query(None),
    section: str | None = Query(None),
    interests: str | None = Query(None),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
    conn: sqlite3.Connection = Depends(db.get_conn),
) -> RecommendationsResponse:
    today = service.today_kst()
    origin = (
        lat if lat is not None else config.DEFAULT_LAT,
        lng if lng is not None else config.DEFAULT_LNG,
    )
    liked = _interests(interests)
    want = _section(section)
    if category and category not in mapping.APP_CATEGORIES:
        raise HTTPException(status_code=400, detail=f'지원하지 않는 category: {category}')

    filters = {'radius_km': radius_km, 'category': category}
    notes: list[str] = []
    if want in (None, 'maybeToday'):
        maybe, notes = service.maybe_today(conn, today, origin, liked, **filters)
    else:
        maybe = []

    sections = SectionsOut(
        only_today=service.only_today(conn, today, origin, liked, **filters)
        if want in (None, 'onlyToday') else [],
        from_today=service.from_today(conn, today, origin, liked, **filters)
        if want in (None, 'fromToday') else [],
        maybe_today=maybe,
    )
    response = RecommendationsResponse(
        request_id=uuid4().hex,
        base_date=today,
        generated_at=datetime.now(config.KST),
        origin={
            'lat': origin[0],
            'lng': origin[1],
            'isDefault': lat is None or lng is None,
        },
        sections=sections,
        notes=notes,
    )

    actor_user_id = _actor_user_id(authorization, user_id)
    if actor_user_id:
        context = personalization.build_context(actor_user_id, conn)
        personalization.personalize_sections(context, sections, conn, liked)
        response.personalization = PersonalizationOut(
            mode=context.mode,
            behavior_count=context.behavior_count,
            model_version=context.model_version,
            synthetic_training_data=context.synthetic_training_data,
            content_based_applied=context.content_based_applied,
            ranker_applied=context.ranker_applied,
        )
    # 외부 생성 호출은 요청 경로에서 하지 않는다. 저장된 파일만 읽는다.
    try:
        generated_posters.apply_to_sections(sections)
    except (OSError, sqlite3.Error):
        pass  # 이미지 저장소 장애가 추천 자체를 막지 않게 한다.
    try:
        content_blurbs.apply_to_sections(sections)
    except (OSError, sqlite3.Error):
        pass  # 소개 문구 저장소 장애도 추천 자체를 막지 않게 한다.
    return response


@app.get('/api/v1/generated-posters/{filename}', tags=['images'], include_in_schema=False)
def generated_poster(filename: str) -> FileResponse:
    path = generated_posters.image_path(filename)
    if path is None:
        raise HTTPException(status_code=404, detail='생성 포스터가 없습니다.')
    return FileResponse(
        path,
        media_type='image/jpeg',
        headers={'Cache-Control': 'public, max-age=31536000, immutable'},
    )


@app.get('/api/v1/pinned-images/{filename}', tags=['images'], include_in_schema=False)
def pinned_image(filename: str) -> FileResponse:
    path = pinned.image_path(filename)
    if path is None:
        raise HTTPException(status_code=404, detail='고정 이미지가 없습니다.')
    return FileResponse(
        path,
        media_type='image/jpeg',
        # 배포로 파일이 바뀔 수 있어 생성 포스터처럼 영구 캐시는 두지 않는다.
        headers={'Cache-Control': 'public, max-age=3600'},
    )


@app.post(
    '/api/v1/interactions',
    response_model=InteractionAcceptedOut,
    status_code=status.HTTP_202_ACCEPTED,
    tags=['personalization'],
)
def create_interaction(
    body: InteractionIn,
    authorization: str | None = Header(None),
) -> InteractionAcceptedOut:
    try:
        record = body.model_dump()
        record['user_id'] = _actor_user_id(
            authorization,
            body.user_id,
            required=True,
        )
        accepted = interaction_store.record_interactions([record])
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='행동 데이터를 저장할 수 없습니다.') from exc
    return InteractionAcceptedOut(accepted=True, accepted_count=accepted)


@app.post(
    '/api/v1/interactions/batch',
    response_model=InteractionAcceptedOut,
    status_code=status.HTTP_202_ACCEPTED,
    tags=['personalization'],
)
def create_interactions(
    body: InteractionBatchIn,
    authorization: str | None = Header(None),
) -> InteractionAcceptedOut:
    try:
        records = []
        for item in body.interactions:
            record = item.model_dump()
            record['user_id'] = _actor_user_id(
                authorization,
                item.user_id,
                required=True,
            )
            records.append(record)
        accepted = interaction_store.record_interactions(
            records
        )
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='행동 데이터를 저장할 수 없습니다.') from exc
    return InteractionAcceptedOut(accepted=True, accepted_count=accepted)


@app.get('/api/v1/meta/categories', response_model=list[CategoryMetaOut], tags=['meta'])
def categories(conn: sqlite3.Connection = Depends(db.get_conn)) -> list[CategoryMetaOut]:
    today = service.today_kst()
    counts = service.category_counts(conn, today)
    return [
        CategoryMetaOut(
            category=category,
            label=mapping.APP_CATEGORY_LABELS[category],
            has_data=counts[category] > 0,
            count=counts[category],
        )
        for category in mapping.APP_CATEGORIES
    ]


@app.post('/api/v1/search/intent', response_model=SearchIntentOut, tags=['search'])
def search_intent_endpoint(body: SearchIntentIn) -> SearchIntentOut:
    """검색 문장을 카테고리·키워드·거리로 구조화한다.

    앱은 먼저 자기 규칙으로 해석하고, 아무것도 못 뽑은 문장만 여기로 보낸다.
    키가 없거나 모델이 실패해도 오류를 내지 않는다. 앱은 '이해하지 못함' 을
    받아 자기 규칙만으로 계속 동작한다.
    """
    try:
        intent = search_intent.interpret(body.query)
    except search_intent.SearchIntentError:
        intent = search_intent.SearchIntent(understood=False, source='error')
    return SearchIntentOut(
        understood=intent.understood,
        category=intent.category,
        keywords=intent.keywords,
        max_distance_km=intent.max_distance_km,
        source=intent.source,
    )


def _review_author(authorization: str | None, anonymous_user_id: str | None):
    """리뷰 작성자. 계정이면 닉네임·사진을, 아니면 익명 표시 이름을 돌려준다."""
    account = _session_user(authorization)
    if account is not None:
        return account.id, account.nickname, account.profile_image_url
    user_id = _actor_user_id(None, anonymous_user_id, required=True)
    nickname = profiles.nickname_for(user_id) or reviews.anonymous_nickname(user_id)
    return user_id, nickname, None


def _review_list(content_id: str, viewer_id: str | None) -> ReviewListOut:
    items = reviews.list_reviews(content_id)
    count, average = reviews.summary(content_id)
    # 내 리뷰는 맨 위. 나머지는 최근에 고친 순.
    items.sort(key=lambda r: 0 if viewer_id and r.user_id == viewer_id else 1)
    outs = [ReviewOut(**r.to_out(viewer_id)) for r in items]
    # 신고가 쌓인 리뷰는 남에게는 숨기고 쓴 사람에게만 보인다.
    hidden = reports.hidden_ids('review', [o.id for o in outs])
    outs = [o for o in outs if o.mine or o.id not in hidden]
    mine = next((o for o in outs if o.mine), None)
    return ReviewListOut(items=outs, count=count, average_rating=average, mine=mine)


@app.get(
    '/api/v1/contents/{content_id}/reviews',
    response_model=ReviewListOut,
    tags=['reviews'],
)
def list_content_reviews(
    content_id: str = Path(min_length=1, max_length=128),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> ReviewListOut:
    viewer_id = _actor_user_id(authorization, user_id)
    try:
        return _review_list(content_id, viewer_id)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='리뷰를 불러올 수 없습니다.') from exc


@app.put(
    '/api/v1/contents/{content_id}/reviews',
    response_model=ReviewListOut,
    tags=['reviews'],
)
def write_content_review(
    body: ReviewIn,
    content_id: str = Path(min_length=1, max_length=128),
    authorization: str | None = Header(None),
) -> ReviewListOut:
    """리뷰를 쓰거나 고친다. 한 사람이 한 콘텐츠에 하나만 남는다."""
    user_id, nickname, picture = _review_author(authorization, body.user_id)
    try:
        reviews.upsert(
            content_id=content_id,
            user_id=user_id,
            nickname=nickname,
            profile_image_url=picture,
            rating=body.rating,
            body=body.body,
        )
        return _review_list(content_id, user_id)
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='리뷰를 저장할 수 없습니다.') from exc


@app.delete(
    '/api/v1/contents/{content_id}/reviews',
    response_model=ReviewListOut,
    tags=['reviews'],
)
def delete_content_review(
    content_id: str = Path(min_length=1, max_length=128),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> ReviewListOut:
    """내 리뷰만 지운다. 지운 뒤의 목록을 돌려준다."""
    viewer_id = _actor_user_id(authorization, user_id, required=True)
    try:
        reviews.delete(content_id, viewer_id)
        return _review_list(content_id, viewer_id)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='리뷰를 지울 수 없습니다.') from exc


# ── 동행 모집 ──────────────────────────────────────────────────────────────
# 리뷰와 같은 사용자 모델: 계정이면 닉네임·사진, 아니면 기기 식별자 + 익명 표시.
_actor_profile = _review_author


def _meetup_list(content_id: str, viewer_id: str | None) -> MeetupListOut:
    today = service.today_kst()
    items = meetups.list_open(content_id, today)
    outs = [MeetupOut(**m.to_out(viewer_id)) for m in items]
    # 신고가 쌓인 글은 올린 사람과 참여자에게만 보인다.
    hidden = reports.hidden_ids('meetup', [o.id for o in outs])
    outs = [o for o in outs if o.joined or o.id not in hidden]
    return MeetupListOut(items=outs, count=len(outs))


def _meetup_or_404(meetup_id: str):
    try:
        return meetups.get(meetup_id)
    except meetups.MeetupError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc


@app.get(
    '/api/v1/contents/{content_id}/meetups',
    response_model=MeetupListOut,
    tags=['meetups'],
)
def list_content_meetups(
    content_id: str = Path(min_length=1, max_length=128),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> MeetupListOut:
    viewer_id = _actor_user_id(authorization, user_id)
    try:
        return _meetup_list(content_id, viewer_id)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='동행 모집을 불러올 수 없습니다.') from exc


@app.post(
    '/api/v1/contents/{content_id}/meetups',
    response_model=MeetupListOut,
    status_code=status.HTTP_201_CREATED,
    tags=['meetups'],
)
def create_content_meetup(
    body: MeetupIn,
    content_id: str = Path(min_length=1, max_length=128),
    authorization: str | None = Header(None),
) -> MeetupListOut:
    """모집 글을 올린다. 올린 사람은 자동으로 첫 참여자가 된다."""
    user_id, nickname, picture = _actor_profile(authorization, body.user_id)
    try:
        meetups.create(
            content_id=content_id,
            host_user_id=user_id,
            nickname=nickname,
            profile_image_url=picture,
            capacity=body.capacity,
            meet_at=body.meet_at,
            note=body.note,
            end_date=body.end_date,
            today=service.today_kst(),
        )
        return _meetup_list(content_id, user_id)
    except meetups.MeetupError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='모집 글을 저장할 수 없습니다.') from exc


@app.post(
    '/api/v1/meetups/{meetup_id}/join',
    response_model=MeetupListOut,
    tags=['meetups'],
)
def join_meetup(
    meetup_id: str = Path(min_length=1, max_length=64),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> MeetupListOut:
    actor_id, nickname, picture = _actor_profile(authorization, user_id)
    meetup = _meetup_or_404(meetup_id)
    try:
        meetups.join(meetup_id, actor_id, nickname, picture)
        return _meetup_list(meetup.content_id, actor_id)
    except meetups.MeetupError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='참여를 저장할 수 없습니다.') from exc


@app.delete(
    '/api/v1/meetups/{meetup_id}/join',
    response_model=MeetupListOut,
    tags=['meetups'],
)
def leave_meetup(
    meetup_id: str = Path(min_length=1, max_length=64),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> MeetupListOut:
    """참여를 그만둔다. 올린 사람이 나가면 모집 글이 닫힌다."""
    actor_id = _actor_user_id(authorization, user_id, required=True)
    meetup = _meetup_or_404(meetup_id)
    try:
        meetups.leave(meetup_id, actor_id)
        return _meetup_list(meetup.content_id, actor_id)
    except meetups.MeetupError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='참여를 바꿀 수 없습니다.') from exc


@app.get(
    '/api/v1/meetups/{meetup_id}/messages',
    response_model=MeetupMessageListOut,
    tags=['meetups'],
)
def list_meetup_messages(
    meetup_id: str = Path(min_length=1, max_length=64),
    after: datetime | None = Query(None, description='이 시각 이후 메시지만'),
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> MeetupMessageListOut:
    """참여자만 읽는다. 앱은 server_time 을 다음 after 로 넘겨 새 글만 받는다."""
    actor_id = _actor_user_id(authorization, user_id, required=True)
    meetup = _meetup_or_404(meetup_id)
    if not any(m.user_id == actor_id for m in meetup.members):
        raise HTTPException(status_code=403, detail='참여한 사람만 대화를 볼 수 있어요.')
    try:
        items = meetups.messages(meetup_id, after.isoformat() if after else None)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='대화를 불러올 수 없습니다.') from exc
    hidden = reports.hidden_ids('meetup_message', [i.id for i in items])
    return MeetupMessageListOut(
        items=[
            MeetupMessageOut(**i.to_out(actor_id))
            for i in items
            if i.id not in hidden or i.user_id == actor_id
        ],
        server_time=datetime.now(timezone.utc),
        member_count=len(meetup.members),
    )


@app.post(
    '/api/v1/meetups/{meetup_id}/messages',
    response_model=MeetupMessageOut,
    status_code=status.HTTP_201_CREATED,
    tags=['meetups'],
)
def post_meetup_message(
    body: MeetupMessageIn,
    meetup_id: str = Path(min_length=1, max_length=64),
    authorization: str | None = Header(None),
) -> MeetupMessageOut:
    actor_id, nickname, _picture = _actor_profile(authorization, body.user_id)
    _meetup_or_404(meetup_id)
    try:
        message = meetups.post_message(meetup_id, actor_id, nickname, body.body)
    except meetups.MeetupError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='메시지를 저장할 수 없습니다.') from exc
    return MeetupMessageOut(**message.to_out(actor_id))


@app.post(
    '/api/v1/reports',
    response_model=ReportOut,
    status_code=status.HTTP_201_CREATED,
    tags=['reports'],
)
def create_report(
    body: ReportIn,
    authorization: str | None = Header(None),
) -> ReportOut:
    """리뷰·동행 글·메시지를 신고한다. 같은 사람의 재신고는 하나로 친다."""
    reporter_id = _actor_user_id(authorization, body.user_id, required=True)
    try:
        _total, hidden = reports.report(
            target_type=body.target_type,
            target_id=body.target_id,
            reporter_user_id=reporter_id,
            reason=body.reason,
            detail=body.detail,
        )
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='신고를 저장할 수 없습니다.') from exc
    return ReportOut(reported=True, hidden=hidden)


# ── 표시 이름 ─────────────────────────────────────────────────────────────
@app.get('/api/v1/profile', response_model=ProfileOut, tags=['profile'])
def read_profile(
    user_id: str | None = Query(None, alias='userId', max_length=128),
    authorization: str | None = Header(None),
) -> ProfileOut:
    account = _session_user(authorization)
    if account is not None:
        custom = auth_store.nickname_is_custom(account.id)
        return ProfileOut(nickname=account.nickname, custom=custom, anonymous=False)
    actor_id = _actor_user_id(None, user_id, required=True)
    try:
        chosen = profiles.nickname_for(actor_id)
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='프로필을 불러올 수 없습니다.') from exc
    return ProfileOut(
        nickname=chosen or reviews.anonymous_nickname(actor_id),
        custom=chosen is not None,
        anonymous=True,
    )


@app.put('/api/v1/profile', response_model=ProfileOut, tags=['profile'])
def update_profile(
    body: ProfileIn,
    authorization: str | None = Header(None),
) -> ProfileOut:
    """표시 이름을 바꾼다. 이미 남긴 리뷰·모집·메시지의 이름도 함께 바뀐다."""
    account = _session_user(authorization)
    try:
        if account is not None:
            nickname = profiles.set_account_nickname(account.id, body.nickname)
            return ProfileOut(nickname=nickname, custom=True, anonymous=False)
        actor_id = _actor_user_id(None, body.user_id, required=True)
        nickname = profiles.set_anonymous_nickname(actor_id, body.nickname)
        return ProfileOut(nickname=nickname, custom=True, anonymous=True)
    except profiles.NicknameError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except (OSError, sqlite3.Error) as exc:
        raise HTTPException(status_code=503, detail='프로필을 저장할 수 없습니다.') from exc
