#!/usr/bin/env bash
# Instalador de Linux (idempotente): revisa requisitos, prepara .env, levanta
# Minecraft + Playit y confirma que quedaron sanos.
#
# Uso:
#   bash scripts/instalar-linux.sh            instala o actualiza
#   bash scripts/instalar-linux.sh --check    solo revisa requisitos, no arranca nada
#   bash scripts/instalar-linux.sh --clave    vuelve a pedir la clave de Playit
set -euo pipefail

ok()    { echo "  [OK] $*"; }
aviso() { echo "  [AVISO] $*"; }
fallo() { echo "  [ERROR] $*" >&2; exit 1; }

# Comando de Docker que usa el instalador. Al instalar Docker, el usuario entra al
# grupo 'docker', pero ese cambio solo vale en una sesión nueva. Para no obligar a
# cerrar sesión, si hace falta el instalador usa 'sudo docker' en esta misma ejecución.
DK="docker"
PEDIR_CLAVE=0

asegurar_acceso_docker() {
  if docker info >/dev/null 2>&1; then
    return 0
  fi
  if sudo docker info >/dev/null 2>&1; then
    DK="sudo docker"
    aviso "Usando 'sudo docker' en esta ejecución. Desde la próxima sesión funcionará sin sudo."
    return 0
  fi
  fallo "Docker no responde. Revisa: sudo systemctl status docker"
}

# Instala Docker segun la distribucion:
#  - Arch: pacman.
#  - Ubuntu, Debian, Fedora, CentOS, RHEL...: get.docker.com. Si falla en Fedora, usa sus paquetes.
#  - Sistemas inmutables (Bazzite, Silverblue): no se puede; el script lo avisa antes.
instalar_docker() {
  if command -v pacman >/dev/null 2>&1; then
    echo "  Instalando Docker con pacman..."
    sudo pacman -S --needed --noconfirm docker docker-compose || fallo "No se pudo instalar Docker con pacman."
  else
    echo "  Instalando Docker con get.docker.com (tarda unos minutos)..."
    if ! curl -fsSL https://get.docker.com | sudo sh; then
      if command -v dnf >/dev/null 2>&1; then
        aviso "get.docker.com fallo. Intento con los paquetes de Fedora."
        sudo dnf install -y moby-engine docker-compose || fallo "No se pudo instalar Docker con dnf."
      else
        fallo "No se pudo instalar Docker. Revisa la conexion a Internet."
      fi
    fi
  fi
  sudo systemctl enable --now docker >/dev/null 2>&1 || fallo "Docker se instalo pero no arranca. Revisa: sudo systemctl status docker"
  sudo usermod -aG docker "${USER:-$(id -un)}"
  ok "Docker instalado."
}

# Repite un comando hasta $1 veces (las descargas por red a veces fallan).
reintentar() {
  local intentos="$1" i
  shift
  for i in $(seq 1 "$intentos"); do
    if "$@"; then
      return 0
    fi
    if [ "$i" -lt "$intentos" ]; then
      aviso "Falló el intento $i de $intentos. Reintento en 10 segundos..."
      sleep 10
    fi
  done
  return 1
}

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
    instalar_docker
  fi
  ok "Docker $(docker --version | awk '{print $3}' | tr -d ,)"

  asegurar_acceso_docker
  $DK compose version >/dev/null 2>&1 || fallo "Falta el plugin 'docker compose'."
  ok "docker compose disponible"

  # Un contenedor 'minecraft' de una instalación anterior (sin compose) choca con este proyecto.
  if $DK container inspect minecraft >/dev/null 2>&1; then
    local proyecto
    proyecto=$($DK container inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' minecraft)
    if [ "$proyecto" != "servidor-minecraft" ]; then
      fallo "Existe un contenedor 'minecraft' de otra instalación. Respalda tus datos y luego ejecuta: docker rm -f minecraft playit"
    fi
  fi

  # El puerto 25565 debe estar libre (o ocupado por este mismo servidor).
  local nombres
  nombres=$($DK ps --format '{{.Names}}')
  if ! grep -qx minecraft <<<"$nombres" && command -v ss >/dev/null 2>&1; then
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
  if [ "$PEDIR_CLAVE" -eq 0 ] && grep -qE '^PLAYIT_SECRET=.+' .env; then
    ok "Clave de Playit presente en .env (para cambiarla: --clave)"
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
    estado=$($DK inspect -f '{{.State.Health.Status}}' "$c" 2>/dev/null || echo "none")
    [ "$estado" = "healthy" ] && return 0
    sleep 5; transcurrido=$((transcurrido + 5))
  done
  return 1
}

# Espera hasta $3 segundos a que aparezca el texto $2 en los logs del contenedor $1.
esperar_log() {
  local c="$1" texto="$2" limite="$3" transcurrido=0 logs
  while [ "$transcurrido" -lt "$limite" ]; do
    logs=$($DK logs "$c" 2>&1 || true)
    grep -q "$texto" <<<"$logs" && return 0
    sleep 5; transcurrido=$((transcurrido + 5))
  done
  return 1
}

main() {
  cd "$(dirname "$0")/.."
  local check=0 arg
  for arg in "$@"; do
    case "$arg" in
      --check) check=1 ;;
      --clave) PEDIR_CLAVE=1 ;;
      *) fallo "Opción desconocida: $arg (usa --check o --clave)" ;;
    esac
  done

  echo "== 1/5 Requisitos =="
  verificar_requisitos "$check"

  echo "== 2/5 Configuración =="
  preparar_env "$check"

  echo "== 3/5 Validación del proyecto =="
  $DK compose config -q && ok "docker-compose.yml válido"
  mkdir -p data backups && ok "Carpetas data/ y backups/ listas"
  if [ "$check" -eq 1 ]; then
    ok "Preflight correcto. Ejecuta sin --check para instalar."
    exit 0
  fi

  echo "== 4/5 Arranque =="
  echo "  Descargando imágenes (la primera vez tarda varios minutos)..."
  reintentar 3 $DK compose pull || fallo "No se pudieron descargar las imágenes. Revisa la conexión y vuelve a ejecutar el instalador."
  reintentar 2 $DK compose up -d || fallo "No se pudieron arrancar los contenedores. Revisa: $DK compose logs --tail 50"

  echo "== 5/5 Comprobación =="
  echo "  Esperando a que Minecraft termine de arrancar (el primer inicio tarda varios minutos)..."
  esperar_salud minecraft 900 || fallo "minecraft no llegó a 'healthy' en 15 minutos. Revisa: $DK compose logs --tail 50 minecraft"
  ok "Minecraft está sano"

  local tunel_ok=0
  if esperar_log playit "playit connected" 120; then
    tunel_ok=1
    ok "Túnel de Playit conectado"
  else
    local logs_playit
    logs_playit=$($DK logs playit 2>&1 || true)
    if grep -qE "no longer valid|InvalidAgentKey" <<<"$logs_playit"; then
      aviso "Playit rechazó la clave. Cópiala de nuevo desde playit.gg (Agents) y ejecuta: bash scripts/instalar-linux.sh --clave"
    else
      aviso "El túnel de Playit no confirmó conexión. Revisa: $DK compose logs --tail 20 playit"
    fi
  fi

  $DK compose ps
  if [ "$tunel_ok" -eq 1 ]; then
    ok "Instalación terminada. La dirección pública para tus amigos está en playit.gg."
  else
    aviso "Minecraft quedó instalado, pero el túnel no está conectado. Corrige la clave con: bash scripts/instalar-linux.sh --clave"
  fi
}

# Permite cargar las funciones sin ejecutar el instalador (para pruebas).
if [ "${MC_SOURCE_ONLY:-0}" != "1" ]; then
  main "$@"
fi
