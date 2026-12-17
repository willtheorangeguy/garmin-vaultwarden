FROM python:3.13-slim
WORKDIR /app
COPY server.py .
ENV PYTHONUNBUFFERED=1 SYNC_BIND=0.0.0.0
USER 65534:65534
EXPOSE 8080
CMD ["python", "-B", "server.py"]
