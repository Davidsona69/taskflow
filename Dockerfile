# syntax=docker/dockerfile:1
# Stage 1 installs the dependencies. Nothing else from this stage reaches the final image.
FROM python:3.12-slim AS build
ENV PIP_NO_CACHE_DIR=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
# Dependencies change rarely and source changes often, so the slow step comes first and stays cached.
COPY requirements.txt .
# Compiled after the install, not during it: pip works in a folder with a random name, and that name
# would end up inside the compiled files. Done this way, two builds of one commit give the same bytes.
RUN pip install --no-compile --target /deps -r requirements.txt \
  && PYTHONHASHSEED=0 python -m compileall -q --invalidation-mode unchecked-hash /deps

FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 PYTHONPATH=/deps
RUN SOURCE_DATE_EPOCH=0 useradd -u 10001 -r -s /usr/sbin/nologin appuser
WORKDIR /app
COPY --from=build /deps /deps
COPY src/ ./src/
COPY migrations/ ./migrations/
# A number, not a name, so Kubernetes can check that the user is not root.
USER 10001
EXPOSE 8000
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8000/healthz', timeout=2)"]
# `python -m`, because `pip --target` puts the uvicorn command in /deps/bin, which is not on the PATH.
CMD ["python", "-m", "uvicorn", "src.main:app", "--host", "0.0.0.0", "--port", "8000"]
