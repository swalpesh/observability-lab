# Build from the PROJECT ROOT: docker build -f ecs/loki/Dockerfile .
FROM grafana/loki:3.1.0

COPY ecs/loki/loki.yml /etc/loki/loki.yml
CMD ["-config.file=/etc/loki/loki.yml", "-config.expand-env=true"]