# Build from the PROJECT ROOT: docker build -f ecs/grafana/Dockerfile .
FROM grafana/grafana:11.1.0

COPY ecs/grafana/datasources.yml /etc/grafana/provisioning/datasources/datasources.yml
COPY grafana/provisioning/dashboards/ /etc/grafana/provisioning/dashboards/
COPY grafana/dashboards/ /var/lib/grafana/dashboards/