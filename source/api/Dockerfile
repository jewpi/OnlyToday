FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    TZ=Asia/Seoul

WORKDIR /app

RUN apt-get update \
    && apt-get install -y --no-install-recommends libgomp1 \
    && rm -rf /var/lib/apt/lists/*

COPY api/requirements.txt ./requirements.txt
RUN pip install --no-cache-dir -r requirements.txt

COPY api/ .
COPY AI/models/ ./models/

RUN useradd --create-home --shell /usr/sbin/nologin appuser \
    && mkdir -p /state \
    && chown -R appuser:appuser /state /app
USER appuser

EXPOSE 8000
CMD uvicorn main:app --host 0.0.0.0 --port 8000
