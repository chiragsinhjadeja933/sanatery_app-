FROM python:3.13-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PORT=8000

WORKDIR /app

# Install runtime dependencies
COPY requirements.txt .
RUN pip install --upgrade pip && pip install -r requirements.txt

# Copy backend source code
COPY . .

# Collect static files for WhiteNoise (uses dummy secret during image build only)
RUN DJANGO_DEBUG=False \
    DJANGO_SECRET_KEY=build-time-only-placeholder-key-min-32-chars \
    USE_SQLITE=True \
    python manage.py collectstatic --noinput

# Run as non-root user
RUN useradd --create-home appuser && \
    chown -R appuser:appuser /app && \
    chmod +x /app/entrypoint.sh
USER appuser

EXPOSE 8000

ENTRYPOINT ["/app/entrypoint.sh"]
