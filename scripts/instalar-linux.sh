#!/usr/bin/env bash
# Instala Docker si falta, prepara .env y levanta Minecraft + Playit.
# Uso: bash scripts/instalar-linux.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== 1/4 Docker =="
if ! command -v docker >/dev/null 2>&1; then
  if [ -x /usr/bin/rpm-ostree ] || [ -d /sysroot/ostree ]; then
    echo "Este sistema es inmutable (Bazzite, Silverblue, Kinoite...)."
    echo "El instalador no puede instalar Docker aquí. Opciones:"
    echo "  - Docker dentro de un contenedor distrobox o en una VM Ubuntu (como la del proyecto)."
    echo "  - Docker Desktop, si tu versión lo soporta."
    exit 1
  fi
  echo "Instalando Docker (get.docker.com)..."
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker "$USER"
  echo "Docker instalado. Cierra la sesión, vuelve a entrar y ejecuta este script otra vez."
  exit 0
fi
docker compose version >/dev/null 2>&1 || { echo "Falta el plugin 'docker compose'."; exit 1; }

echo "== 2/4 Configuración =="
if [ ! -f .env ]; then
  cp .env.example .env
  chmod 600 .env
  echo "Creado .env"
fi
if ! grep -qE '^PLAYIT_SECRET=.+' .env; then
  read -r -s -p "Pega la secret key de Playit (no se mostrará): " K; echo
  [ -n "$K" ] || { echo "La clave está vacía."; exit 1; }
  sed -i "s|^PLAYIT_SECRET=.*|PLAYIT_SECRET=$K|" .env
  unset K
  echo "Clave guardada en .env (solo en este equipo)."
fi

echo "== 3/4 Carpetas =="
mkdir -p data backups

echo "== 4/4 Arranque =="
docker compose up -d
docker compose ps
echo "Revisa el túnel con: docker compose logs --tail 5 playit"
