# Build from the PROJECT ROOT: docker build -f ecs/blackbox/Dockerfile .
FROM prom/blackbox-exporter:v0.25.0

COPY blackbox/blackbox.yml /etc/blackbox_exporter/config.yml
CMD ["--config.file=/etc/blackbox_exporter/config.yml"]