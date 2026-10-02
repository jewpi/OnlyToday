'''같은 조건에서 행동 이력에 따라 달라지는 추천 순위를 확인합니다.'''

from main import RecommendRequest, recommend

PERSONAS = {
    1: '공연 선호 사용자',
    2: '팝업 선호 사용자',
    3: '축제 선호 사용자',
    999: '행동 이력이 없는 신규 사용자',
}

for user_id, persona in PERSONAS.items():
    result = recommend(
        RecommendRequest(
            user_id=user_id,
            latitude=35.1595,
            longitude=126.8526,
            interests=[],
            max_distance_km=500,
            top_n=3,
        )
    )
    profile = result['personalization']
    mode = profile['mode']
    preferences = profile['category_preferences']
    print(f'\n[{persona}] mode={mode}')
    print(f'선호 프로필: {preferences}')
    for rank, item in enumerate(result['recommendations'], start=1):
        category = item['category']
        title = item['title']
        score = item['today_score']
        rule_score = item['rule_score']
        ml_probability = item['ml_probability']
        ml_text = f'{ml_probability:.1%}' if ml_probability is not None else '미적용'
        print(
            f'{rank}. [{category}] {title} - 최종 {score}점 '
            f'(규칙 {rule_score}, ML {ml_text})'
        )
