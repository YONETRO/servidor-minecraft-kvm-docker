#!/usr/bin/env bash
# Respaldo del mundo y la configuración (sin librerías ni logs).
# Uso: bash scripts/backup.sh [carpeta_destino]   (por defecto ./backups)
# Funciona con Docker o Podman. Si el servidor está encendido, lo pone en pausa de
# guardado mientras copia; si está apagado, copia los archivos directamente.
set -uo pipefail
cd "$(dirname "$0")/.."

if command -v docker >/dev/null 2>&1; then DK="docker"; else DK="podman"; fi
DEST="${1:-./backups}"
mkdir -p "$DEST"
ARCHIVO="$DEST/mundo-$(date +%F-%H%M%S).tar.gz"

ENCENDIDO=0
if [ "$($DK inspect -f '{{.State.Running}}' minecraft 2>/dev/null)" = "true" ]; then
  ENCENDIDO=1
fi

if [ "$ENCENDIDO" = 1 ]; then
  $DK exec minecraft rcon-cli save-off >/dev/null 2>&1 || true
  $DK exec minecraft rcon-cli save-all flush >/dev/null 2>&1 || true
  sleep 5
fi

STATUS=0
tar -czf "$ARCHIVO" \
  --exclude='data/logs' --exclude='data/libraries' --exclude='data/versions' --exclude='data/cache' \
  data || STATUS=$?

if [ "$ENCENDIDO" = 1 ]; then
  $DK exec minecraft rcon-cli save-on >/dev/null 2>&1 || true
fi

if [ "$STATUS" -ne 0 ]; then
  rm -f "$ARCHIVO"
  echo "ERROR: no se pudo crear el respaldo (código $STATUS)"
  exit "$STATUS"
fi

find "$DEST" -name 'mundo-*.tar.gz' -mtime +7 -delete
echo "Respaldo listo: $ARCHIVO"
