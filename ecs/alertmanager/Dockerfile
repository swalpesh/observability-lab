# Build from the PROJECT ROOT: docker build -f ecs/alertmanager/Dockerfile .
FROM prom/alertmanager:v0.27.0

COPY alertmanager/alertmanager.yml /etc/alertmanager/alertmanager.yml
COPY ecs/alertmanager/entrypoint.sh /entrypoint.sh

ENTRYPOINT ["/bin/sh", "/entrypoint.sh"]
CMD []