#!/usr/bin/env bash
# Panel del servidor (ventana nativa): encender, apagar, estado, jugadores, respaldo,
# cambio de versión, configuración, registro y correo.
# Trabaja sobre la carpeta del proyecto (la que tiene .env y data/), esté donde esté el script.
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 1

if command -v docker >/dev/null 2>&1; then
  DK="docker"
else
  DK="podman"
  export COMPOSE_FILE="docker-compose.yml:docker-compose.podman.yml"
fi

MC_URL_MOJANG="${MC_URL_MOJANG:-https://piston-meta.mojang.com/mc/game/version_manifest_v2.json}"
MC_URL_FABRIC="${MC_URL_FABRIC:-https://meta.fabricmc.net/v2/versions/game}"
MC_URL_LOADER="${MC_URL_LOADER:-https://meta.fabricmc.net/v2/versions/loader}"
MC_VERSION_PROBADA="26.1.2"
VERS_RELEASE=""
VERS_FABRIC=""
LOADER_ESTABLE=""
RESPALDO=""

aviso_z() { zenity --error --title="Servidor de Minecraft" --text="$1" 2>/dev/null; }
info_z()  { zenity --info  --title="Servidor de Minecraft" --text="$1" 2>/dev/null; }

# ---------- Estado ----------
encendido() { [ "$($DK inspect -f '{{.State.Running}}' minecraft 2>/dev/null)" = "true" ]; }

estado_texto() {
  local m p
  m=$($DK inspect -f '{{.State.Status}}' minecraft 2>/dev/null || echo "no existe")
  p=$($DK inspect -f '{{.State.Status}}' playit 2>/dev/null || echo "no existe")
  printf 'Servidor de Minecraft: %s\nTúnel de Playit: %s\n' "$m" "$p"
  if [ "$m" = "running" ] && [ "$p" = "running" ]; then
    printf '\nTodo está activo. La dirección pública está en playit.gg.'
  fi
}

# ---------- Configuración (.env) ----------
valor_env() { grep -E "^$1=" .env 2>/dev/null | head -n1 | cut -d= -f2- || true; }

poner_env() { # $1 clave, $2 valor (sin | ni & ni saltos de línea)
  if grep -q "^$1=" .env 2>/dev/null; then
    sed -i "s|^$1=.*|$1=$2|" .env
  else
    printf '%s=%s\n' "$1" "$2" >> .env
  fi
}

valido_texto() { # 1 a 40 caracteres, sin los que rompen .env o el compose
  [ "${#1}" -ge 1 ] && [ "${#1}" -le 40 ] || return 1
  case "$1" in *[\|\"\'\$\\=#\&]*) return 1 ;; esac
  return 0
}

valido_jugadores() { [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 100 ]; }

marca() { if [ "$1" = "$2" ]; then echo TRUE; else echo FALSE; fi; }

# Recrea el contenedor con la nueva configuración. Solo si el servidor ya está encendido:
# si estaba apagado, no lo enciende (se aplicará la próxima vez que se encienda).
aplicar_si_encendido() {
  if encendido; then $DK compose up -d >/dev/null 2>&1; else return 0; fi
}

# ---------- Acciones ----------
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
    info_z "Servidor detenido."
  else
    aviso_z "No se pudo detener. Revise: $DK compose ps"
  fi
}

ver_estado() { info_z "$(estado_texto)"; }

ver_jugadores() {
  encendido || { aviso_z "El servidor no está encendido."; return; }
  info_z "$($DK exec minecraft rcon-cli list 2>/dev/null || echo 'No pude consultar los jugadores.')"
}

respaldar() { # devuelve 0 si el respaldo quedó; deja la ruta en RESPALDO
  local log rc
  log=$(mktemp)
  bash scripts/backup.sh >"$log" 2>&1; rc=$?
  RESPALDO=$(sed -n 's/^Respaldo listo: //p' "$log" | tail -n1)
  rm -f "$log"
  return "$rc"
}

accion_respaldar() {
  if respaldar; then
    info_z "Respaldo guardado en: $RESPALDO"
  else
    aviso_z "No se pudo hacer el respaldo. No se cambió nada."
  fi
}

# Versiones oficiales (release) de Mojang y estables de Fabric. Si no hay conexión, quedan vacías.
cargar_versiones() {
  VERS_RELEASE=$(curl -fsS --max-time 20 "$MC_URL_MOJANG" 2>/dev/null \
    | tr -d ' \n' | grep -oP '"id":"\K[^"]+(?=","type":"release")' || true)
  VERS_FABRIC=$(curl -fsS --max-time 20 "$MC_URL_FABRIC" 2>/dev/null \
    | tr -d ' \n' | grep -oP '"version":"\K[^"]+(?=","stable":true)' || true)
  LOADER_ESTABLE=$(curl -fsS --max-time 20 "$MC_URL_LOADER" 2>/dev/null \
    | tr -d ' \n' | grep -oP '"version":"\K[^"]+(?=","stable":true)' | head -n1 || true)
}

# Imprime las versiones oficiales más nuevas que la indicada (solo se permite subir).
versiones_nuevas() { # $1 = versión actual
  local v
  while read -r v; do
    [ -n "$v" ] && [ "$v" != "$1" ] || continue
    if [ "$(printf '%s\n%s\n' "$1" "$v" | sort -V | tail -n1)" = "$v" ]; then
      printf '%s\n' "$v"
    fi
  done <<<"$VERS_RELEASE" | head -n 15
}

cambiar_version() {
  [ -f .env ] || { aviso_z "Primero encienda el servidor una vez para crear la configuración."; return; }
  local actual tipo nueva msg copia v
  local -a filas=()
  actual=$(valor_env MC_VERSION); actual=${actual:-$MC_VERSION_PROBADA}
  tipo=$(valor_env MC_TYPE); tipo=${tipo:-FABRIC}

  cargar_versiones
  if [ -z "$VERS_RELEASE" ]; then
    aviso_z "No pude leer la lista de versiones. Revise la conexión a internet."
    return
  fi
  while read -r v; do [ -n "$v" ] && filas+=("$v"); done < <(versiones_nuevas "$actual")
  if [ "${#filas[@]}" -eq 0 ]; then
    info_z "No hay versiones más nuevas que la $actual. No se permite bajar de versión: un mundo nuevo no abre en una anterior."
    return
  fi

  nueva=$(zenity --list --title="Cambiar versión" --text="Versión actual: $actual. Elija una más nueva:" \
    --column="Versión" --width=360 --height=420 "${filas[@]}" 2>/dev/null) || return 0
  if [ "$tipo" = "FABRIC" ] && ! grep -qx -- "$nueva" <<<"$VERS_FABRIC"; then
    aviso_z "Fabric todavía no soporta la versión $nueva. Elija otra."
    return
  fi

  msg=$'Se cambiará la versión de '"$actual"' a '"$nueva"$'.\n\n• Antes se hará un respaldo del mundo.\n• Si el servidor está encendido, se reiniciará y quedará fuera unos minutos.\n• Sus amigos deben cambiar la versión en su perfil de SKlauncher.\n\n¿Continuar?'
  zenity --question --title="Cambiar versión" --width=460 --text="$msg" 2>/dev/null || return 0

  if ! respaldar; then
    aviso_z "No se pudo hacer el respaldo. No se cambió la versión."
    return
  fi

  copia=$(cat .env)
  poner_env MC_VERSION "$nueva"
  if [ "$tipo" = "FABRIC" ] && [ -n "$LOADER_ESTABLE" ]; then
    poner_env MC_LOADER "$LOADER_ESTABLE"
  fi

  if aplicar_si_encendido; then
    if encendido; then
      info_z "Versión cambiada a $nueva. El servidor se está actualizando; revise Estado en unos minutos."
    else
      info_z "Versión cambiada a $nueva. Se aplicará la próxima vez que encienda el servidor."
    fi
  else
    printf '%s\n' "$copia" > .env
    aplicar_si_encendido || true
    aviso_z "No se pudo aplicar $nueva. Se restauró la configuración anterior."
  fi
}

configurar() {
  [ -f .env ] || { aviso_z "Primero encienda el servidor una vez para crear la configuración."; return; }
  local nombre dif modo max
  nombre=$(valor_env MC_NAME); nombre=${nombre:-Servidor de Minecraft}
  dif=$(valor_env MC_DIFFICULTY); dif=${dif:-normal}
  modo=$(valor_env MC_MODE); modo=${modo:-survival}
  max=$(valor_env MC_MAX_PLAYERS); max=${max:-5}

  nombre=$(zenity --entry --title="Configurar servidor" \
    --text="Nombre del servidor (máximo 40 caracteres, sin símbolos especiales)" \
    --entry-text="$nombre" 2>/dev/null) || return 0
  valido_texto "$nombre" || { aviso_z "Nombre no válido."; return; }

  dif=$(zenity --list --radiolist --title="Configurar servidor" --text="Dificultad" \
    --column="Elegir" --column="valor" --column="Dificultad" --hide-column=2 --print-column=2 \
    "$(marca "$dif" peaceful)" peaceful "Pacífica" \
    "$(marca "$dif" easy)" easy "Fácil" \
    "$(marca "$dif" normal)" normal "Normal" \
    "$(marca "$dif" hard)" hard "Difícil" 2>/dev/null) || return 0

  modo=$(zenity --list --radiolist --title="Configurar servidor" --text="Modo de juego" \
    --column="Elegir" --column="valor" --column="Modo" --hide-column=2 --print-column=2 \
    "$(marca "$modo" survival)" survival "Supervivencia" \
    "$(marca "$modo" creative)" creative "Creativo" \
    "$(marca "$modo" adventure)" adventure "Aventura" 2>/dev/null) || return 0

  max=$(zenity --entry --title="Configurar servidor" --text="Jugadores máximos (de 1 a 100)" \
    --entry-text="$max" 2>/dev/null) || return 0
  valido_jugadores "$max" || { aviso_z "Número de jugadores no válido."; return; }

  poner_env MC_NAME "$nombre"
  poner_env MC_DIFFICULTY "$dif"
  poner_env MC_MODE "$modo"
  poner_env MC_MAX_PLAYERS "$max"

  if encendido; then
    if $DK compose up -d >/dev/null 2>&1; then
      info_z "Configuración guardada y aplicada. El mundo se conserva."
    else
      aviso_z "La configuración se guardó, pero no se pudo aplicar ahora. Revise Registro."
    fi
  else
    info_z "Configuración guardada. Se aplicará la próxima vez que encienda el servidor."
  fi
}

ver_registro() {
  local log
  log=$(mktemp)
  $DK logs --tail 120 minecraft >"$log" 2>&1 || true
  zenity --text-info --title="Registro del servidor" --width=820 --height=520 --filename="$log" 2>/dev/null
  rm -f "$log"
}

ver_correo() {
  local acceso="$HOME/.local/share/applications/correo-servidor.desktop"
  if [ -f "$acceso" ] && gio launch "$acceso" >/dev/null 2>&1; then
    return 0
  fi
  aviso_z "No encuentro el acceso del correo. Puede abrirlo con: bash $HOME/abrir-correo.sh"
}

# ---------- Menú ----------
if [ -z "${PANEL_SIN_MENU:-}" ]; then
  command -v zenity >/dev/null 2>&1 || { echo "Falta zenity."; exit 1; }
  while true; do
    OPC=$(zenity --list --title="Servidor de Minecraft" \
      --text="Elija una acción" --column="Acción" --column="Qué hace" \
      "Encender" "Arranca el servidor y el túnel" \
      "Apagar" "Detiene el servidor y el túnel (el mundo se conserva)" \
      "Estado" "Muestra si el servidor y el túnel están activos" \
      "Jugadores" "Muestra quién está conectado" \
      "Respaldar" "Guarda una copia del mundo" \
      "Cambiar versión" "Sube a una versión más nueva (con respaldo previo)" \
      "Configurar" "Nombre, dificultad, modo y jugadores máximos" \
      "Registro" "Muestra las últimas líneas del servidor" \
      "Correo" "Abre el correo de alertas (servidor de la VM)" \
      --hide-header --width=640 --height=520 2>/dev/null) || break
    case "$OPC" in
      Encender)         encender ;;
      Apagar)           apagar ;;
      Estado)           ver_estado ;;
      Jugadores)        ver_jugadores ;;
      Respaldar)        accion_respaldar ;;
      "Cambiar versión") cambiar_version ;;
      Configurar)       configurar ;;
      Registro)         ver_registro ;;
      Correo)           ver_correo ;;
    esac
  done
fi
