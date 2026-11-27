#!/usr/bin/env bash
# Panel del servidor (ventana nativa): encender, apagar y ver el estado.
# Se ejecuta desde la carpeta del servidor (la que tiene .env y data/).
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"

command -v zenity >/dev/null 2>&1 || { echo "Falta zenity."; exit 1; }
cd "$(dirname "$0")/.."

if command -v docker >/dev/null 2>&1; then
  DK="docker"
else
  DK="podman"
  export COMPOSE_FILE="docker-compose.yml:docker-compose.podman.yml"
fi

estado_texto() {
  local m p
  m=$($DK inspect -f '{{.State.Status}}' minecraft 2>/dev/null || echo "no existe")
  p=$($DK inspect -f '{{.State.Status}}' playit 2>/dev/null || echo "no existe")
  printf 'Servidor de Minecraft: %s\nTúnel de Playit: %s\n' "$m" "$p"
  if [ "$m" = "running" ] && [ "$p" = "running" ]; then
    printf '\nTodo está activo. La dirección pública está en playit.gg.'
  fi
}

encender() {
  local log pid rc
  log=$(mktemp)
  bash scripts/instalar-linux.sh </dev/null >"$log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    echo "# Encendiendo el servidor. Puede tardar unos minutos..."
    sleep 3
  done | zenity --progress --pulsate --auto-close --no-cancel --title="Servidor de Minecraft" 2>/dev/null
  wait "$pid"; rc=$?
  zenity --text-info --title="Resultado" --width=640 --height=420 --filename="$log" 2>/dev/null
  rm -f "$log"
  return "$rc"
}

apagar() {
  zenity --question --title="Apagar servidor" \
    --text="Se detendrán el servidor y el túnel. El mundo se conserva. ¿Continuar?" 2>/dev/null || return 0
  if $DK compose stop >/dev/null 2>&1; then
    zenity --info --title="Apagar servidor" --text="Servidor detenido." 2>/dev/null
  else
    zenity --error --title="Apagar servidor" --text="No se pudo detener. Revisa: $DK compose ps" 2>/dev/null
  fi
}

ver_estado() {
  zenity --info --title="Estado del servidor" --text="$(estado_texto)" 2>/dev/null
}

while true; do
  OPC=$(zenity --list --title="Servidor de Minecraft" \
    --text="Elige una acción" --column="Acción" --column="Qué hace" \
    "Encender" "Arranca el servidor y el túnel" \
    "Apagar" "Detiene el servidor y el túnel (el mundo se conserva)" \
    "Estado" "Muestra si el servidor y el túnel están activos" \
    --hide-header --width=560 --height=320 2>/dev/null) || break
  case "$OPC" in
    Encender) encender ;;
    Apagar)   apagar ;;
    Estado)   ver_estado ;;
  esac
done
