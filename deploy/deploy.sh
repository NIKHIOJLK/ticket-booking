#!/usr/bin/env bash
# Deploy given image tags on this EC2 instance, with a health check and automatic rollback.
#
#   sudo bash /opt/ticket-booking/deploy.sh <app-image-tag> <conveyor-image-tag>
#
# GitHub Actions runs this through SSM Run Command (no SSH). Instance settings
# (SSM path, log group, ECR repositories) come from /etc/ticket-booking.env,
# written by the instance's user data.
set -euo pipefail

APP_TAG=${1:?usage: deploy.sh <app-image-tag> <conveyor-image-tag>}
CONVEYOR_TAG=${2:?usage: deploy.sh <app-image-tag> <conveyor-image-tag>}

DIR=${DEPLOY_DIR:-/opt/ticket-booking}
CONFIG_FILE=${DEPLOY_CONFIG:-/etc/ticket-booking.env}
HEALTH_URL=${HEALTH_URL:-http://localhost/api/events}
HEALTH_TRIES=${HEALTH_TRIES:-40} # 40 tries x 3 s = 2 minutes for the JVM to start
HEALTH_DELAY=${HEALTH_DELAY:-3}
# shellcheck source=/dev/null
source "$CONFIG_FILE" # PARAM_PATH, LOG_GROUP, API_REPO, CONVEYOR_REPO, AWS_REGION
cd "$DIR"

log() { echo "[deploy $(date -u +%H:%M:%S)] $*"; }

# Write .env for docker compose: image tags plus every parameter under $PARAM_PATH.
# Values are single-quoted, so compose takes them literally (no $ expansion).
render_env() {
  local app_tag=$1 conveyor_tag=$2
  umask 077
  {
    printf "AWS_REGION='%s'\nLOG_GROUP='%s'\n" "$AWS_REGION" "$LOG_GROUP"
    printf "API_REPO='%s'\nCONVEYOR_REPO='%s'\n" "$API_REPO" "$CONVEYOR_REPO"
    printf "APP_TAG='%s'\nCONVEYOR_TAG='%s'\n" "$app_tag" "$conveyor_tag"
    aws ssm get-parameters-by-path --region "$AWS_REGION" --path "$PARAM_PATH/" \
      --with-decryption --query 'Parameters[].[Name,Value]' --output text |
      while IFS=$'\t' read -r name value; do
        if [[ $value == *"'"* ]]; then
          echo "parameter ${name##*/} contains a single quote, which .env cannot hold" >&2
          exit 1
        fi
        printf "%s='%s'\n" "${name##*/}" "$value"
      done
  } >.env.next || return 1
  mv .env.next .env
}

healthy() {
  for _ in $(seq 1 "$HEALTH_TRIES"); do
    if curl -fsS -o /dev/null "$HEALTH_URL"; then
      return 0
    fi
    sleep "$HEALTH_DELAY"
  done
  return 1
}

# Every step checks its own result: `set -e` does not apply inside an `if` condition.
start() {
  render_env "$1" "$2" || return 1
  docker compose pull --quiet || return 1
  docker compose up -d --remove-orphans
}

# Amazon's CA bundle, used to verify the RDS TLS certificate.
if [[ ! -s certs/rds-ca.pem ]]; then
  mkdir -p certs
  curl -fsSL https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem -o certs/rds-ca.pem
fi

log "logging in to ECR"
aws ecr get-login-password --region "$AWS_REGION" |
  docker login --username AWS --password-stdin "${API_REPO%%/*}" >/dev/null

previous=""
if [[ -f .deployed ]]; then
  previous=$(cat .deployed)
fi

log "deploying app=$APP_TAG conveyor=$CONVEYOR_TAG"
if start "$APP_TAG" "$CONVEYOR_TAG" && healthy; then
  echo "$APP_TAG $CONVEYOR_TAG" >.deployed
  docker image prune -af --filter "until=72h" >/dev/null || true
  log "healthy: $HEALTH_URL answers"
  exit 0
fi

log "new version is not healthy; last api logs:"
docker compose logs --tail 80 api conveyor-migrate || true

if [[ -n $previous ]]; then
  read -r prev_app prev_conveyor <<<"$previous"
  log "rolling back to app=$prev_app conveyor=$prev_conveyor"
  if start "$prev_app" "$prev_conveyor" && healthy; then
    log "rollback complete"
  else
    log "rollback is not healthy either: check the logs in CloudWatch ($LOG_GROUP)"
  fi
fi
exit 1
