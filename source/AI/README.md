# 오늘만 AI 추천 서버

## 최초 설정

```powershell
cd AI
py -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
```

## 실행

```powershell
python -m uvicorn main:app --reload
```

Swagger 문서: <http://127.0.0.1:8000/docs>

기본 DB 경로는 저장소의 `data/db/onlytoday.db`입니다. 다른 DB를 사용할 때는
`ONLYTODAY_DB_PATH` 환경변수로 경로를 지정할 수 있습니다.

## 데모 모델 재학습

```powershell
python generate_demo_training_data.py --samples 3000 --seed 42
python train_model.py
python demo_personalization.py
```

## 사용자 없이 오프라인 추천 순위 평가

실제 이벤트를 후보로 사용하고 취향별 가상 사용자 행동을 생성한 후, 앞선 80%의
추천 요청으로 학습하고 뒤의 20% 요청에서 규칙·ML·하이브리드 순위를 비교합니다.
기존 학습 데이터와 서비스 모델 파일은 덮어쓰지 않습니다.

```powershell
python offline_evaluation.py
```

Precision/Recall/Hit Rate/NDCG@5 결과는
`models/offline_evaluation_report.json`에 저장됩니다. 합성 데이터 평가는 로직과
평가 파이프라인 검증용이며 실제 사용자 만족도나 매출 효과를 입증하지 않습니다.

## 클릭·조회·찜 더미 행동으로 LambdaMART 학습

운영 행동 DB와 분리된 `AI/data/demo_interactions.db`에 가상 사용자의 추천 노출,
클릭, 상세 조회, 찜, 공유, 싫어요 흐름을 생성합니다. 생성된 DB는 실제 API의
`user_interactions` 스키마와 같아서 운영 데이터 학습 경로도 함께 검증합니다.

```powershell
python generate_demo_interactions.py
python train_lambdamart.py `
  --interaction-db data/demo_interactions.db `
  --event-db ../data/db/onlytoday.db
```

학습 결과에는 `synthetic_training: true`가 기록됩니다. 더미 데이터 모델의 지표는
파이프라인 검증용이며 실제 사용자 추천 품질을 증명하지 않습니다.
