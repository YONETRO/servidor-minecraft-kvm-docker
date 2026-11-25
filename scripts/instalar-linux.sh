#!/usr/bin/env bash
# Instalador de Linux (idempotente): revisa requisitos, prepara .env, levanta
# Minecraft + Playit y confirma que quedaron sanos.
#
# Uso:
#   bash scripts/instalar-linux.sh           instala o actualiza
#   bash scripts/instalar-linux.sh --check   solo revisa requisitos, no arranca nada
set -euo pipefail

ok()    { echo "  [OK] $*"; }
aviso() { echo "  [AVISO] $*"; }
fallo() { echo "  [ERROR] $*" >&2; exit 1; }

# Guarda la clave de Playit en .env. Acepta la clave sola o la línea completa
# "docker run ... -e SECRET_KEY=<clave> ..." y extrae solo la clave.
guardar_clave() {
  local clave="$1"
  clave="${clave#"${clave%%[![:space:]]*}"}"   # quita espacios al inicio
  clave="${clave%"${clave##*[![:space:]]}"}"   # quita espacios al final
  clave="${clave#*SECRET_KEY=}"                # si se pegó la línea completa, quita todo hasta SECRET_KEY=
  clave="${clave%% *}"                         # corta en el primer espacio
  clave="${clave//\"/}"                        # quita comillas
  clave="${clave//\'/}"
  [ -n "$clave" ] || return 1
  if [[ ! "$clave" =~ ^[0-9a-f]{64}$ ]]; then
    aviso "La clave no tiene el formato esperado (64 caracteres hexadecimales). Si el túnel no conecta, vuelve a copiarla."
  fi
  PSK="$clave" awk 'BEGIN{FS=OFS="="} $1=="PLAYIT_SECRET"{$0="PLAYIT_SECRET="ENVIRON["PSK"]} {print}' .env > .env.tmp
  mv .env.tmp .env
  chmod 600 .env
}

verificar_requisitos() {
  local check="$1"
  if ! command -v docker >/dev/null 2>&1; then
    if [ -x /usr/bin/rpm-ostree ] || [ -d /sysroot/ostree ]; then
      fallo "Sistema inmutable sin Docker (Bazzite, Silverblue...). Usa un contenedor distrobox o una VM Ubuntu."
    fi
    [ "$check" -eq 1 ] && fallo "Docker no está instalado."
    echo "  Instalando Docker con get.docker.com..."
    curl -fsSL https://get.docker.com | sudo sh
    sudo usermod -aG docker "$USER"
    echo "Docker instalado. Cierra la sesión, vuelve a entrar y ejecuta el instalador otra vez."
    exit 0
  fi
  ok "Docker $(docker --version | awk '{print $3}' | tr -d ,)"

  docker info >/dev/null 2>&1 || fallo "Tu usuario no puede usar Docker. Ejecuta 'sudo usermod -aG docker $USER', cierra la sesión y vuelve a entrar."
  docker compose version >/dev/null 2>&1 || fallo "Falta el plugin 'docker compose'."
  ok "docker compose disponible"

  # Un contenedor 'minecraft' de una instalación anterior (sin compose) choca con este proyecto.
  if docker container inspect minecraft >/dev/null 2>&1; then
    local proyecto
    proyecto=$(docker container inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' minecraft)
    if [ "$proyecto" != "servidor-minecraft" ]; then
      fallo "Existe un contenedor 'minecraft' de otra instalación. Respalda tus datos y luego ejecuta: docker rm -f minecraft playit"
    fi
  fi

  # El puerto 25565 debe estar libre (o ocupado por este mismo servidor).
  if ! docker ps --format '{{.Names}}' | grep -qx minecraft && command -v ss >/dev/null 2>&1; then
    if ss -ltn | grep -q ':25565 '; then
      fallo "El puerto 25565 ya está en uso por otro programa."
    fi
  fi
  ok "Puerto 25565 disponible"
}

preparar_env() {
  local check="$1"
  if [ ! -f .env ]; then
    cp .env.example .env
    chmod 600 .env
    ok "Creado .env desde .env.example"
  fi
  if grep -qE '^PLAYIT_SECRET=.+' .env; then
    ok "Clave de Playit presente en .env"
    return
  fi
  [ "$check" -eq 1 ] && fallo "Falta PLAYIT_SECRET en .env"
  local clave
  read -r -s -p "Pega la secret key de Playit (no se mostrará): " clave; echo
  guardar_clave "$clave" || fallo "La clave está vacía."
  unset clave
  ok "Clave guardada en .env (solo en este equipo)"
}

# Espera hasta $2 segundos a que el contenedor $1 esté 'healthy'.
esperar_salud() {
  local c="$1" limite="$2" transcurrido=0 estado
  while [ "$transcurrido" -lt "$limite" ]; do
    estado=$(docker inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null || echo "none")
    [ "$estado" = "healthy" ] && return 0
    sleep 5; transcurrido=$((transcurrido + 5))
  done
  return 1
}

# Espera hasta $3 segundos a que aparezca el texto $2 en los logs del contenedor $1.
esperar_log() {
  local c="$1" texto="$2" limite="$3" transcurrido=0 logs
  while [ "$transcurrido" -lt "$limite" ]; do
    logs=$(docker logs "$c" 2>&1 || true)
    echo "$logs" | grep -q "$texto" && return 0
    sleep 5; transcurrido=$((transcurrido + 5))
  done
  return 1
}

main() {
  cd "$(dirname "$0")/.."
  local check=0
  [ "${1:-}" = "--check" ] && check=1

  echo "== 1/5 Requisitos =="
  verificar_requisitos "$check"

  echo "== 2/5 Configuración =="
  preparar_env "$check"

  echo "== 3/5 Validación del proyecto =="
  docker compose config -q && ok "docker-compose.yml válido"
  mkdir -p data backups && ok "Carpetas data/ y backups/ listas"
  if [ "$check" -eq 1 ]; then
    ok "Preflight correcto. Ejecuta sin --check para instalar."
    exit 0
  fi

  echo "== 4/5 Arranque =="
  docker compose up -d

  echo "== 5/5 Comprobación =="
  esperar_salud minecraft 300 || fallo "minecraft no llegó a 'healthy'. Revisa: docker compose logs --tail 50 minecraft"
  ok "Minecraft está sano"
  if esperar_log playit "playit connected" 90; then
    ok "Túnel de Playit conectado"
  else
    aviso "El túnel no confirmó conexión. Revisa: docker compose logs --tail 20 playit"
  fi
  docker compose ps
}

# Permite cargar las funciones sin ejecutar el instalador (para pruebas).
if [ "${MC_SOURCE_ONLY:-0}" != "1" ]; then
  main "$@"
fi
