#!/bin/sh
# Runs when the container starts in ECS.
set -e
# ECS puts the Slack webhook (from SSM Parameter Store) in this environment variable.
# Write it to a file, and point a copy of alertmanager.yml at that file.
printf '%s' "${SLACK_WEBHOOK_URL:-https://hooks.slack.com/services/NOT/CONFIGURED}" > /tmp/slack_webhook_url
sed 's#/etc/alertmanager/slack_webhook_url#/tmp/slack_webhook_url#' \
  /etc/alertmanager/alertmanager.yml > /tmp/alertmanager.yml

exec /bin/alertmanager \
  --config.file=/tmp/alertmanager.yml \
  --storage.path=/alertmanager \
  --cluster.listen-address=