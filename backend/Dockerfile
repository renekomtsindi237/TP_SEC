FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
RUN useradd --system --uid 10001 --no-create-home sentinelle && mkdir /data && chown sentinelle /data
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt cryptography
COPY app ./app
COPY docker-entrypoint.sh .
USER sentinelle
VOLUME /data
EXPOSE 8000
ENV SENTINELLE_POW_BITS=12
HEALTHCHECK --interval=5s --timeout=3s --retries=20 CMD python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8000/healthz')"
ENTRYPOINT ["./docker-entrypoint.sh"]
