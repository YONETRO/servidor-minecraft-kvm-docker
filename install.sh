#!/usr/bin/env bash
# Instalador de una línea para Linux. Clona (o actualiza) el proyecto y lo instala.
#   bash <(curl -fsSL https://raw.githubusercontent.com/YONETRO/servidor-minecraft-kvm-docker/main/install.sh)
set -euo pipefail

REPO="${MC_REPO:-https://github.com/YONETRO/servidor-minecraft-kvm-docker.git}"
DIR="${MC_DIR:-$HOME/servidor-minecraft}"

# Si falta git (algunas instalaciones mínimas no lo traen), lo instalamos.
if ! command -v git >/dev/null 2>&1; then
  command -v apt-get >/dev/null 2>&1 || { echo "Instala git y vuelve a ejecutar este comando."; exit 1; }
  echo "Instalando git..."
  sudo apt-get update -qq
  sudo apt-get install -y -qq git
fi

if [ -d "$DIR/.git" ]; then
  echo "Actualizando el proyecto en $DIR..."
  git -C "$DIR" pull --ff-only
else
  echo "Descargando el proyecto en $DIR..."
  git clone "$REPO" "$DIR"
fi

exec bash "$DIR/scripts/instalar-linux.sh"
