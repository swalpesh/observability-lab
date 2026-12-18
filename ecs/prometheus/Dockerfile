# Build from the PROJECT ROOT: docker build -f ecs/prometheus/Dockerfile .
FROM prom/prometheus:v2.53.0

COPY ecs/prometheus/prometheus.yml /etc/prometheus/prometheus.yml
COPY prometheus/rules/ /etc/prometheus/rules/

# 2-hour blocks are what the Thanos sidecar uploads to S3.
# Only 24h stays on the local disk; S3 keeps the long history.
CMD ["--config.file=/etc/prometheus/prometheus.yml", \
     "--storage.tsdb.path=/prometheus", \
     "--storage.tsdb.retention.time=24h", \
     "--storage.tsdb.min-block-duration=2h", \
     "--storage.tsdb.max-block-duration=2h", \
     "--web.enable-lifecycle"]