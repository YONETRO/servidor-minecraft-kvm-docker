#!/usr/bin/env bash
# Instalador de una línea para Linux. Clona (o actualiza) el proyecto y lo instala.
#   bash <(curl -fsSL https://raw.githubusercontent.com/YONETRO/servidor-minecraft-kvm-docker/main/install.sh)
set -euo pipefail

REPO="${MC_REPO:-https://github.com/YONETRO/servidor-minecraft-kvm-docker.git}"
DIR="${MC_DIR:-$HOME/servidor-minecraft}"

command -v git >/dev/null 2>&1 || { echo "Instala git primero (sudo apt install -y git)."; exit 1; }

if [ -d "$DIR/.git" ]; then
  echo "Actualizando el proyecto en $DIR..."
  git -C "$DIR" pull --ff-only
else
  echo "Descargando el proyecto en $DIR..."
  git clone "$REPO" "$DIR"
fi

exec bash "$DIR/scripts/instalar-linux.sh"
