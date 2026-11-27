#!/usr/bin/env bash
# Instalador de una línea para Linux. Clona (o actualiza) el proyecto y lo instala.
#   bash <(curl -fsSL https://raw.githubusercontent.com/YONETRO/servidor-minecraft-kvm-docker/main/install.sh)
set -euo pipefail

REPO="${MC_REPO:-https://github.com/YONETRO/servidor-minecraft-kvm-docker.git}"
DIR="${MC_DIR:-$HOME/servidor-minecraft}"

# Instala git con el gestor de paquetes que tenga la distribución.
instalar_git() {
  echo "Instalando git..."
  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update -qq && sudo apt-get install -y -qq git
  elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y -q git
  elif command -v pacman >/dev/null 2>&1; then
    sudo pacman -S --needed --noconfirm git
  elif command -v zypper >/dev/null 2>&1; then
    sudo zypper --non-interactive install git
  else
    echo "No encuentro un gestor de paquetes conocido. Instala git y vuelve a ejecutar este comando."
    exit 1
  fi
}

if ! command -v git >/dev/null 2>&1; then
  instalar_git
fi

if [ -d "$DIR/.git" ]; then
  echo "Actualizando el proyecto en $DIR..."
  git -C "$DIR" pull --ff-only
else
  echo "Descargando el proyecto en $DIR..."
  git clone "$REPO" "$DIR"
fi

exec bash "$DIR/scripts/instalar-linux.sh"
