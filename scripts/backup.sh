#!/usr/bin/env bash
# Respaldo del mundo y la configuración (sin librerías ni logs).
# Uso: bash scripts/backup.sh [carpeta_destino]   (por defecto ./backups)
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="${1:-./backups}"
mkdir -p "$DEST"

docker compose exec -T minecraft rcon-cli save-off >/dev/null
docker compose exec -T minecraft rcon-cli save-all flush >/dev/null
sleep 5
STATUS=0
tar -czf "$DEST/mundo-$(date +%F-%H%M).tar.gz" \
  --exclude='data/logs' --exclude='data/libraries' --exclude='data/versions' --exclude='data/cache' \
  data || STATUS=$?
docker compose exec -T minecraft rcon-cli save-on >/dev/null || true
find "$DEST" -name 'mundo-*.tar.gz' -mtime +7 -delete
echo "Respaldo listo en $DEST (STATUS=$STATUS)"
exit $STATUS
