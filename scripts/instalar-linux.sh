#!/usr/bin/env bash
# Instalador de Linux (idempotente): revisa requisitos, prepara .env, levanta
# Minecraft + Playit y confirma que quedaron sanos.
#
# Uso:
#   bash scripts/instalar-linux.sh            instala o actualiza
#   bash scripts/instalar-linux.sh --check    solo revisa requisitos, no arranca nada
#   bash scripts/instalar-linux.sh --clave    vuelve a pedir la clave de Playit
#   bash scripts/instalar-linux.sh --configurar   vuelve a preguntar memoria, jugadores, licencia y lista blanca
set -euo pipefail

ok()    { echo "  [OK] $*"; }
aviso() { echo "  [AVISO] $*"; }
fallo() { echo "  [ERROR] $*" >&2; exit 1; }

# Comando de Docker que usa el instalador. Al instalar Docker, el usuario entra al
# grupo 'docker', pero ese cambio solo vale en una sesión nueva. Para no obligar a
# cerrar sesión, si hace falta el instalador usa 'sudo docker' en esta misma ejecución.
DK="docker"
PEDIR_CLAVE=0
PEDIR_CONFIG=0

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

# Sistemas inmutables (Bazzite, Silverblue...): no se puede instalar Docker, pero traen Podman.
es_inmutable() { [ -x /usr/bin/rpm-ostree ] || [ -d /sysroot/ostree ]; }

# Usa Podman rootless en lugar de Docker. Mismas imágenes y mismo compose; cambia el motor.
usar_podman() {
  DK="podman"
  # Docker no entiende la opción de Podman; por eso el mapeo de usuario va en un archivo aparte.
  export COMPOSE_FILE="docker-compose.yml:docker-compose.podman.yml"
}

# Instala paquetes con el gestor del sistema (solo en sistemas no inmutables).
instalar_paquete() {
  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update -qq && sudo apt-get install -y -qq "$@"
  elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y "$@"
  elif command -v zypper >/dev/null 2>&1; then
    sudo zypper install -y "$@"
  elif command -v pacman >/dev/null 2>&1; then
    sudo pacman -S --needed --noconfirm "$@"
  else
    return 1
  fi
}

# Sistemas inmutables: si falta Podman, se instala en el sistema base. Primero se intenta
# aplicarlo sin reiniciar (-A); si no se puede, el usuario reinicia una sola vez.
asegurar_podman_inmutable() { # $1 = check
  if command -v podman >/dev/null 2>&1; then
    usar_podman
    return 0
  fi
  [ "$1" -eq 1 ] && fallo "Falta Podman."
  echo "  Instalando Podman en el sistema base (rpm-ostree)..."
  if sudo rpm-ostree install -y -A podman >/dev/null 2>&1 && command -v podman >/dev/null 2>&1; then
    usar_podman
    ok "Podman instalado sin reiniciar."
    return 0
  fi
  sudo rpm-ostree install -y podman || fallo "No se pudo instalar Podman con rpm-ostree."
  aviso "Podman quedó instalado y necesita reiniciar el equipo. Reinicia y vuelve a ejecutar: bash scripts/instalar-linux.sh"
  exit 0
}

# Instala podman-compose solo para tu usuario: no toca el sistema base ni necesita reinicio.
instalar_podman_compose_usuario() {
  local venv="$HOME/.local/share/servidor-minecraft/compose-venv"
  mkdir -p "$HOME/.local/bin" "$(dirname "$venv")"
  if python3 -m venv "$venv" >/dev/null 2>&1 && "$venv/bin/pip" install -q podman-compose >/dev/null 2>&1; then
    ln -sf "$venv/bin/podman-compose" "$HOME/.local/bin/podman-compose"
    return 0
  fi
  rm -rf "$venv"
  python3 -m pip install --user -q --break-system-packages podman-compose >/dev/null 2>&1
}

# Podman necesita podman-compose para usar el archivo docker-compose.
asegurar_compose_podman() { # $1 = check
  export PATH="$HOME/.local/bin:$PATH"
  if podman compose version >/dev/null 2>&1; then
    return 0
  fi
  [ "$1" -eq 1 ] && fallo "Falta podman-compose."
  echo "  Instalando podman-compose para tu usuario..."
  instalar_podman_compose_usuario || fallo "No se pudo instalar podman-compose."
  podman compose version >/dev/null 2>&1 || fallo "podman-compose se instaló pero no responde."
  ok "podman-compose instalado"
}

# Panel y configuración con ventana: zenity. Sin pantalla no hace falta.
asegurar_zenity() { # $1 = check
  [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || return 0
  command -v zenity >/dev/null 2>&1 && return 0
  [ "$1" -eq 1 ] && return 0
  if es_inmutable; then
    aviso "Falta zenity: la configuración se hará en la terminal."
    return 0
  fi
  if instalar_paquete zenity; then
    ok "zenity instalado"
  else
    aviso "No pude instalar zenity: la configuración se hará en la terminal."
  fi
}

verificar_requisitos() {
  local check="$1"
  if ! command -v curl >/dev/null 2>&1; then
    [ "$check" -eq 1 ] && fallo "Falta curl."
    instalar_paquete curl || fallo "No se pudo instalar curl."
  fi
  if command -v docker >/dev/null 2>&1; then
    DK="docker"
  elif es_inmutable; then
    asegurar_podman_inmutable "$check"
  else
    [ "$check" -eq 1 ] && fallo "Docker no está instalado."
    instalar_docker
  fi
  if [ "$DK" = "docker" ]; then
    ok "Docker $(docker --version | awk '{print $3}' | tr -d ,)"
    asegurar_acceso_docker
  else
    asegurar_compose_podman "$check"
    ok "Podman $(podman --version | awk '{print $3}') (rootless)"
  fi
  $DK compose version >/dev/null 2>&1 || fallo "Falta 'compose' (Docker: plugin docker compose; Podman: podman-compose)."
  ok "compose disponible"
  asegurar_zenity "$check"

  # Un contenedor 'minecraft' de una instalación anterior (sin compose) choca con este proyecto.
  if $DK container inspect minecraft >/dev/null 2>&1; then
    local proyecto
    proyecto=$($DK container inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' minecraft 2>/dev/null || true)
    [ -n "$proyecto" ] || proyecto=$($DK container inspect -f '{{index .Config.Labels "io.podman.compose.project"}}' minecraft 2>/dev/null || true)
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

# ---- Configuración guiada -------------------------------------------------
# Con pantalla y zenity: una ventana. Sin pantalla (VMs, SSH): preguntas en terminal.
MC_VERSION_PROBADA="26.1.2"
DEF_MEM_FIJO="2G"
DEF_JUG_FIJO="5"
# Fuentes oficiales de versiones (las variables permiten probar sin red).
MC_URL_MOJANG="${MC_URL_MOJANG:-https://piston-meta.mojang.com/mc/game/version_manifest_v2.json}"
MC_URL_FABRIC="${MC_URL_FABRIC:-https://meta.fabricmc.net/v2/versions/game}"
VERS_RELEASE=""
VERS_FABRIC=""

usar_zenity() {
  [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1
}

# Valor actual de una clave en .env (vacío si no existe).
valor_actual() {
  local v
  v=$(grep -E "^$1=" .env 2>/dev/null | head -n1 | cut -d= -f2- || true)
  printf '%s' "$v"
}

valido_memoria()   { [[ "$1" =~ ^[0-9]+[GM]$ ]]; }
valido_jugadores() { [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 100 ]; }
valido_lista()     { [ -z "$1" ] || [[ "$1" =~ ^[A-Za-z0-9_]+(,[A-Za-z0-9_]+)*$ ]]; }
valido_sn()        { [[ "$1" =~ ^[sSnN]$ ]]; }
valido_1_2()       { [[ "$1" =~ ^[1-2]$ ]]; }
valido_1_3()       { [[ "$1" =~ ^[1-3]$ ]]; }
valido_1_4()       { [[ "$1" =~ ^[1-4]$ ]]; }
valido_version()   { grep -qx -- "$1" <<<"$VERS_RELEASE"; }

# Nombre y semilla: hasta 40 caracteres y sin los que rompen .env o el compose.
valido_texto() {
  [ "${#1}" -le 40 ] || return 1
  case "$1" in *[\|\"\'\$\\=#]*) return 1 ;; esac
  return 0
}

# Lee las versiones publicadas. Sin conexión, solo queda la versión probada.
cargar_versiones() {
  VERS_RELEASE=$(curl -fsS --max-time 20 "$MC_URL_MOJANG" 2>/dev/null \
    | tr -d ' \n' | grep -oP '"id":"\K[^"]+(?=","type":"release")' || true)
  VERS_FABRIC=$(curl -fsS --max-time 20 "$MC_URL_FABRIC" 2>/dev/null \
    | tr -d ' \n' | grep -oP '"version":"\K[^"]+(?=","stable":true)' || true)
  if [ -z "$VERS_RELEASE" ]; then
    VERS_RELEASE="$MC_VERSION_PROBADA"
    aviso "No pude leer la lista de versiones. Solo se ofrece la probada ($MC_VERSION_PROBADA)."
  fi
}

# Desplegable de versiones: la probada primero; las demás se marcan como sin probar.
opciones_version() {
  local v lista="$MC_VERSION_PROBADA (probada)"
  while read -r v; do
    if [ -n "$v" ] && [ "$v" != "$MC_VERSION_PROBADA" ]; then
      lista+="|$v (sin probar)"
    fi
  done < <(head -n 15 <<<"$VERS_RELEASE")
  printf '%s' "$lista"
}

tipo_desde_texto()       { case "$1" in Vanilla*) echo VANILLA ;; *) echo FABRIC ;; esac; }
dificultad_desde_texto() { case "$1" in Pac*) echo peaceful ;; F*) echo easy ;; Dif*) echo hard ;; *) echo normal ;; esac; }
modo_desde_texto()       { case "$1" in Creativo*) echo creative ;; Aventura*) echo adventure ;; *) echo survival ;; esac; }
dif_desde_numero()       { case "$1" in 1) echo peaceful ;; 2) echo easy ;; 4) echo hard ;; *) echo normal ;; esac; }
modo_desde_numero()      { case "$1" in 2) echo creative ;; 3) echo adventure ;; *) echo survival ;; esac; }

# Revisa que la versión exista y que Fabric la soporte. Mensaje en CF_ERR.
validar_version_tipo() { # $1 versión, $2 tipo (FABRIC o VANILLA)
  if ! grep -qx -- "$1" <<<"$VERS_RELEASE"; then
    CF_ERR="La versión $1 no está en la lista oficial de Minecraft."
    return 1
  fi
  if [ "$2" = "FABRIC" ] && [ "$1" != "$MC_VERSION_PROBADA" ]; then
    if [ -z "$VERS_FABRIC" ]; then
      CF_ERR="Sin conexión a Fabric: por ahora solo puedes usar Fabric con la versión $MC_VERSION_PROBADA."
      return 1
    fi
    if ! grep -qx -- "$1" <<<"$VERS_FABRIC"; then
      CF_ERR="Fabric todavía no soporta la versión $1. Elige otra o cambia el tipo a Vanilla."
      return 1
    fi
  fi
  return 0
}

# Texto de la ventana. Avisa si ya hay un mundo, porque algunos cambios no lo afectan.
texto_ventana() {
  local t="Las opciones empiezan en sus valores por defecto."
  t+=$'\n'"La lista de versiones viene de Mojang y Fabric."
  t+=$'\n'"Solo ${MC_VERSION_PROBADA} está probada; las demás puedes instalarlas, pero no las hemos probado."
  t+=$'\n'"Sin lista blanca, cualquiera con la dirección puede entrar."
  if [ -d data/world ]; then
    t+=$'\n\n'"Ya existe un mundo: la semilla no lo cambia."
    t+=$'\n'"Una versión anterior puede impedir el arranque."
  fi
  printf '%s' "$t"
}

pedir_con_zenity() {
  local salida
  salida=$(zenity --forms --title="Servidor de Minecraft" --separator="|" \
    --text="$(texto_ventana)" \
    --add-combo="Versión de Minecraft" --combo-values="$(opciones_version)" \
    --add-combo="Tipo de servidor" --combo-values="Fabric (recomendado)|Vanilla" \
    --add-entry="Nombre del servidor (vacío = $DEF_NOMBRE)" \
    --add-entry="Semilla del mundo (vacía = aleatoria)" \
    --add-combo="Dificultad" --combo-values="Pacífico|Fácil|Normal|Difícil" \
    --add-combo="Modo de juego" --combo-values="Supervivencia|Creativo|Aventura" \
    --add-entry="Memoria, ej. 2G (por defecto: ${DEF_MEM})" \
    --add-entry="Jugadores máximos, de 1 a 100 (por defecto: ${DEF_JUG})" \
    --add-combo="Cuentas sin licencia" --combo-values="Sí, aceptar cuentas sin licencia|No, solo cuentas originales de Minecraft" \
    --add-entry="Lista blanca: nombres separados por coma (vacío = sin lista)") \
    || fallo "Configuración cancelada. No se instaló nada."
  IFS='|' read -r CF_VER_TXT CF_TIPO_TXT CF_NOMBRE CF_SEMILLA CF_DIF_TXT CF_MODO_TXT CF_MEM CF_JUG CF_LIC_TXT CF_LISTA <<<"$salida" || true
  case "$CF_LIC_TXT" in
    Sí*) CF_LIC="s" ;;
    *)   CF_LIC="n" ;;
  esac
}

# Aplica los valores por defecto y valida lo que llegó de la ventana. Mensaje en CF_ERR.
validar_zenity() {
  CF_VER="${CF_VER_TXT%% *}"
  CF_TIPO=$(tipo_desde_texto "$CF_TIPO_TXT")
  CF_DIF=$(dificultad_desde_texto "$CF_DIF_TXT")
  CF_MODO=$(modo_desde_texto "$CF_MODO_TXT")
  CF_NOMBRE="${CF_NOMBRE:-$DEF_NOMBRE}"
  CF_MEM="${CF_MEM:-$DEF_MEM}"
  CF_JUG="${CF_JUG:-$DEF_JUG}"
  CF_LISTA="${CF_LISTA// /}"
  CF_ERR=""
  if ! valido_texto "$CF_NOMBRE"; then
    CF_ERR="El nombre no puede tener más de 40 caracteres ni los signos | \" ' \$ \\ = #."
  elif ! valido_texto "$CF_SEMILLA"; then
    CF_ERR="La semilla no puede tener más de 40 caracteres ni los signos | \" ' \$ \\ = #."
  elif ! valido_memoria "$CF_MEM"; then
    CF_ERR="La memoria debe ser algo como 2G o 2048M."
  elif ! valido_jugadores "$CF_JUG"; then
    CF_ERR="Los jugadores máximos deben ser un número de 1 a 100."
  elif ! valido_lista "$CF_LISTA"; then
    CF_ERR="La lista blanca solo admite letras, números, guion bajo y comas."
  fi
  if [ -z "$CF_ERR" ]; then
    validar_version_tipo "$CF_VER" "$CF_TIPO" || true
  fi
  [ -z "$CF_ERR" ]
}

# Pregunta en terminal hasta que la respuesta sea válida. Enter = valor entre corchetes.
pregunta() { # $1 texto, $2 valor por defecto, $3 validador
  local v
  while true; do
    read -r -p "  $1 [$2]: " v || fallo "No hay entrada para continuar."
    v="${v:-$2}"
    if "$3" "$v"; then
      printf '%s' "$v"
      return 0
    fi
    echo "  Valor no válido, intenta de nuevo." >&2
  done
}

pedir_en_terminal() {
  echo "  Responde a cada pregunta. Enter = valor entre corchetes."
  if [ -d data/world ]; then
    aviso "Ya existe un mundo: la semilla no lo cambia, y una versión anterior puede impedir el arranque."
  fi
  echo "  Versiones (las 15 más recientes; también puedes escribir otra oficial): $(head -n 15 <<<"$VERS_RELEASE" | tr '\n' ' ')"
  CF_TIPO=$(pregunta "Tipo de servidor: 1 Fabric (recomendado), 2 Vanilla" "1" valido_1_2)
  if [ "$CF_TIPO" = "2" ]; then CF_TIPO=VANILLA; else CF_TIPO=FABRIC; fi
  while true; do
    CF_VER=$(pregunta "Versión de Minecraft" "$MC_VERSION_PROBADA" valido_version)
    if validar_version_tipo "$CF_VER" "$CF_TIPO"; then break; fi
    echo "  $CF_ERR" >&2
  done
  CF_NOMBRE=$(pregunta "Nombre del servidor" "$DEF_NOMBRE" valido_texto)
  CF_SEMILLA=$(pregunta "Semilla del mundo (Enter = aleatoria)" "" valido_texto)
  CF_DIF=$(dif_desde_numero "$(pregunta "Dificultad: 1 pacífico, 2 fácil, 3 normal, 4 difícil" "3" valido_1_4)")
  CF_MODO=$(modo_desde_numero "$(pregunta "Modo de juego: 1 supervivencia, 2 creativo, 3 aventura" "1" valido_1_3)")
  CF_MEM=$(pregunta "Memoria para Minecraft, ej. 2G" "$DEF_MEM" valido_memoria)
  CF_JUG=$(pregunta "Jugadores máximos (1 a 100)" "$DEF_JUG" valido_jugadores)
  CF_LIC=$(pregunta "¿Permitir cuentas sin licencia? s = sí, n = no" "s" valido_sn)
  CF_LIC="${CF_LIC,,}"
  CF_LISTA=$(pregunta "Lista blanca: nombres separados por coma (vacío = sin lista)" "" valido_lista)
  CF_LISTA="${CF_LISTA// /}"
  while true; do
    read -r -s -p "  Clave de Playit (no se mostrará; vacía = conservar la actual): " CF_CLAVE || fallo "No hay entrada para continuar."
    echo
    if [ -n "$CF_CLAVE" ] || grep -qE '^PLAYIT_SECRET=.+' .env; then
      break
    fi
    echo "  Falta la clave de Playit. En la primera instalación es obligatoria." >&2
  done
}

# Cambia (o agrega) CLAVE=VALOR en .env. El valor viaja por el entorno, no por el texto del script.
poner_valor() {
  CLAVE="$1" VALOR="$2" awk 'BEGIN{FS=OFS="="; hecho=0}
    $1==ENVIRON["CLAVE"] {$0=ENVIRON["CLAVE"] "=" ENVIRON["VALOR"]; hecho=1}
    {print}
    END{if(!hecho) print ENVIRON["CLAVE"] "=" ENVIRON["VALOR"]}' .env > .env.tmp
  mv .env.tmp .env
  chmod 600 .env
}

# Ventana aparte para la clave de Playit: no se pierde lo demás si está vacía.
pedir_clave_zenity() {
  local clave
  while true; do
    clave=$(zenity --password --title="Clave de Playit" \
      --text="Pegue la secret key del agente Docker de playit.gg (no se mostrará).") || return 1
    if [ -n "$clave" ] && guardar_clave "$clave"; then
      unset clave
      return 0
    fi
    zenity --error --title="Clave de Playit" \
      --text="La clave está vacía. Cópiela de nuevo desde playit.gg." >/dev/null 2>&1 || true
  done
}

configurar_servidor() {
  DEF_MEM=$(valor_actual MC_MEMORY)
  DEF_MEM="${DEF_MEM:-$DEF_MEM_FIJO}"
  DEF_JUG=$(valor_actual MC_MAX_PLAYERS)
  DEF_JUG="${DEF_JUG:-$DEF_JUG_FIJO}"
  DEF_NOMBRE=$(valor_actual MC_NAME)
  DEF_NOMBRE="${DEF_NOMBRE:-Servidor de Minecraft}"

  cargar_versiones

  if usar_zenity; then
    while true; do
      pedir_con_zenity
      validar_zenity && break
      zenity --error --title="Revisa los datos" --text="$CF_ERR" >/dev/null 2>&1 || true
    done
  else
    pedir_en_terminal
  fi

  if [ "$CF_LIC" = "s" ] && [ -z "$CF_LISTA" ]; then
    aviso "Cuentas sin licencia permitidas y sin lista blanca: cualquiera con la dirección puede entrar."
  fi

  poner_valor MC_VERSION "$CF_VER"
  poner_valor MC_TYPE "$CF_TIPO"
  poner_valor MC_NAME "$CF_NOMBRE"
  poner_valor MC_SEED "$CF_SEMILLA"
  poner_valor MC_DIFFICULTY "$CF_DIF"
  poner_valor MC_MODE "$CF_MODO"
  poner_valor MC_MEMORY "$CF_MEM"
  poner_valor MC_MAX_PLAYERS "$CF_JUG"
  if [ "$CF_LIC" = "s" ]; then
    poner_valor MC_ONLINE_MODE FALSE
  else
    poner_valor MC_ONLINE_MODE TRUE
  fi
  if [ -n "$CF_LISTA" ]; then
    poner_valor MC_ENFORCE_WHITELIST TRUE
    poner_valor MC_WHITELIST "$CF_LISTA"
  else
    poner_valor MC_ENFORCE_WHITELIST FALSE
    poner_valor MC_WHITELIST ""
  fi
  if [ -n "${CF_CLAVE:-}" ]; then
    guardar_clave "$CF_CLAVE" || fallo "La clave no se pudo guardar."
  elif ! grep -qE '^PLAYIT_SECRET=.+' .env; then
    if usar_zenity; then
      pedir_clave_zenity || fallo "Falta la clave de Playit. Ejecute el instalador de nuevo para pegarla."
    else
      fallo "Falta la clave de Playit."
    fi
  fi
  unset CF_CLAVE CF_LIC_TXT
  ok "Configuración guardada en .env (solo en este equipo)"
}

# Pide solo la clave de Playit (opción --clave).
pedir_solo_clave() {
  local clave
  if usar_zenity; then
    clave=$(zenity --password --title="Clave de Playit" --text="Pega la secret key del agente Docker de playit.gg") \
      || fallo "Cancelado. La clave no cambió."
  else
    read -r -s -p "Pega la secret key de Playit (no se mostrará): " clave || fallo "No hay entrada para continuar."
    echo
  fi
  guardar_clave "$clave" || fallo "La clave está vacía."
  unset clave
  ok "Clave guardada en .env (solo en este equipo)"
}

preparar_env() {
  local check="$1"
  if [ ! -f .env ]; then
    cp .env.example .env
    chmod 600 .env
    ok "Creado .env desde .env.example"
  fi
  if [ "$check" -eq 1 ]; then
    grep -qE '^PLAYIT_SECRET=.+' .env || fallo "Falta PLAYIT_SECRET en .env"
    ok "Configuración presente en .env"
    return
  fi
  if [ "$PEDIR_CLAVE" -eq 1 ]; then
    pedir_solo_clave
    return
  fi
  if [ "$PEDIR_CONFIG" -eq 1 ] || ! grep -qE '^PLAYIT_SECRET=.+' .env; then
    configurar_servidor
    return
  fi
  ok "Configuración presente en .env (para cambiarla: --configurar; para la clave: --clave)"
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

# Hora del último arranque del contenedor $1, en formato que entiende 'logs --since'.
inicio_contenedor() {
  if [ "$DK" = "podman" ]; then
    $DK inspect --format '{{.State.StartedAt.Format "2006-01-02T15:04:05.999999999Z07:00"}}' "$1" 2>/dev/null || true
  else
    $DK inspect --format '{{.State.StartedAt}}' "$1" 2>/dev/null || true
  fi
}

# Espera hasta $3 segundos a que aparezca el texto $2 en los logs del contenedor $1.
# Solo cuenta lo escrito desde $4 (arranque actual): así un "Done" de una ejecución
# anterior no hace pasar la comprobación.
esperar_log() {
  local c="$1" texto="$2" limite="$3" desde="${4:-}" transcurrido=0 logs
  [ -n "$desde" ] || desde="1970-01-01T00:00:00Z"
  while [ "$transcurrido" -lt "$limite" ]; do
    logs=$($DK logs --since "$desde" "$c" 2>&1 || true)
    grep -q "$texto" <<<"$logs" && return 0
    sleep 5; transcurrido=$((transcurrido + 5))
  done
  return 1
}

# Acceso directo en el menú de aplicaciones: abre el panel (encender, apagar, estado).
crear_acceso_directo() {
  command -v zenity >/dev/null 2>&1 || return 0
  local dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  mkdir -p "$dir" || { aviso "No pude crear el acceso directo."; return 0; }
  cat > "$dir/servidor-minecraft.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Servidor de Minecraft
Comment=Encender, apagar y ver el estado del servidor
Exec=bash "$PWD/scripts/servidor-linux.sh"
Terminal=false
Categories=Game;
Icon=applications-games
EOF
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$dir" 2>/dev/null || true
  fi
  ok "Acceso directo creado: Servidor de Minecraft (menú de aplicaciones)"
}

main() {
  cd "$(dirname "$0")/.."
  local check=0 arg
  for arg in "$@"; do
    case "$arg" in
      --check) check=1 ;;
      --clave) PEDIR_CLAVE=1 ;;
      --configurar) PEDIR_CONFIG=1 ;;
      *) fallo "Opción desconocida: $arg (usa --check, --clave o --configurar)" ;;
    esac
  done

  echo "== 1/5 Requisitos =="
  verificar_requisitos "$check"

  echo "== 2/5 Configuración =="
  preparar_env "$check"

  echo "== 3/5 Validación del proyecto =="
  $DK compose config >/dev/null && ok "Configuración de compose válida"
  mkdir -p data backups && ok "Carpetas data/ y backups/ listas"
  if [ "$check" -eq 1 ]; then
    ok "Preflight correcto. Ejecuta sin --check para instalar."
    exit 0
  fi

  echo "== 4/5 Arranque =="
  echo "  Descargando imágenes (la primera vez tarda varios minutos)..."
  reintentar 3 $DK compose pull || fallo "No se pudieron descargar las imágenes. Revisa la conexión y vuelve a ejecutar el instalador."
  reintentar 2 $DK compose up -d || fallo "No se pudieron arrancar los contenedores. Revisa: $DK compose logs --tail 50"

  INICIO_MC=$(inicio_contenedor minecraft)
  echo "== 5/5 Comprobación =="
  echo "  Esperando a que Minecraft termine de arrancar (el primer inicio tarda varios minutos)..."
  if [ "$DK" = "podman" ]; then
    # Podman no expone el estado 'healthy' de estas imágenes; el servidor avisa al quedar listo.
    esperar_log minecraft "Done (" 900 "$INICIO_MC" || fallo "minecraft no terminó de arrancar en 15 minutos. Revisa: $DK compose logs --tail 50 minecraft"
  else
    esperar_salud minecraft 900 || fallo "minecraft no llegó a 'healthy' en 15 minutos. Revisa: $DK compose logs --tail 50 minecraft"
  fi
  ok "Minecraft terminó de arrancar"

  local tunel_ok=0
  INICIO_PLAYIT=$(inicio_contenedor playit)
  if esperar_log playit "playit connected" 120 "$INICIO_PLAYIT"; then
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
  crear_acceso_directo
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
