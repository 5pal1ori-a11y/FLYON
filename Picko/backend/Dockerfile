FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /srv
COPY pyproject.toml ./
RUN pip install --no-cache-dir .
COPY alembic.ini ./
COPY alembic ./alembic
COPY app ./app
RUN useradd --system picko && chown -R picko /srv
USER picko
EXPOSE 8000
# 시작 전에 DB 마이그레이션을 적용한다. HTTPS 는 앞단(로드밸런서·리버스 프록시)에서 종료한다.
CMD ["sh", "-c", "alembic upgrade head && uvicorn app.main:app --host 0.0.0.0 --port 8000 --proxy-headers --forwarded-allow-ips='*'"]
