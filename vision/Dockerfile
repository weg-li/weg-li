FROM python:3.12-slim

WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY pipeline.py fetch_models.py app.py __appsignal__.py ./
RUN python fetch_models.py && chmod -R a+rX /app

USER nobody
ENV PORT=8080
CMD exec uvicorn app:app --host 0.0.0.0 --port "$PORT" --workers 1
