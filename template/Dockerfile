FROM python:3.12-slim AS build
COPY requirements.txt .
RUN pip install --no-cache-dir --target /deps -r requirements.txt

FROM python:3.12-slim
ENV PYTHONPATH=/deps PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
COPY --from=build /deps /deps
COPY src/ ./src/
USER 10001
EXPOSE 8000
# This form, without a shell, lets the program receive the signal to stop, and finish its work first.
CMD ["python", "-m", "uvicorn", "src.main:app", "--host", "0.0.0.0", "--port", "8000"]
