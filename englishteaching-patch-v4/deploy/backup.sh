#!/usr/bin/env bash
# Nightly Postgres backup (Phase 2 §2.11 baseline): pg_dump custom format,
# 7-day local retention. Install with:
#   crontab -e
#   15 3 * * * /opt/englishteaching/deploy/backup.sh >> /var/log/englishteaching-backup.log 2>&1
#
# Optional off-droplet copy: uncomment the rclone/s3cmd line once a
# DO Spaces bucket + credentials exist.

set -euo pipefail

PROJECT_DIR="${PROJECT_DIR:-/opt/englishteaching}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/englishteaching}"
RETENTION_DAYS="${RETENTION_DAYS:-7}"

mkdir -p "$BACKUP_DIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT="$BACKUP_DIR/english_platform-$STAMP.dump"

cd "$PROJECT_DIR"
# POSTGRES_USER/POSTGRES_DB come from the compose environment inside the
# container, so no credentials are needed here.
docker compose exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB"' > "$OUT"

echo "$(date -Is) wrote $OUT ($(du -h "$OUT" | cut -f1))"

# Off-droplet copy (DO Spaces) — configure rclone remote 'spaces' first:
# rclone copy "$OUT" spaces:englishteaching-backups/

find "$BACKUP_DIR" -name '*.dump' -mtime +"$RETENTION_DAYS" -delete
