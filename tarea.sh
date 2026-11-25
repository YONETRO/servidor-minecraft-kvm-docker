#!/bin/bash
# Script restringido: una llave SSH solo puede ejecutar este archivo.
# Acepta únicamente: estado | jugadores | respaldo
case "$SSH_ORIGINAL_COMMAND" in
  estado)
    docker ps --format 'table {{.Names}}\t{{.Status}}' ;;
  jugadores)
    docker exec minecraft rcon-cli list ;;
  respaldo)
    docker exec minecraft rcon-cli save-off >/dev/null
    docker exec minecraft rcon-cli save-all flush >/dev/null
    sleep 5
    tar -czf ~/backups/mundo-$(date +%F-%H%M).tar.gz -C ~/minecraft data
    docker exec minecraft rcon-cli save-on >/dev/null
    find ~/backups -name 'mundo-*.tar.gz' -mtime +7 -delete
    ls -lh ~/backups ;;
  *)
    echo "Comando no permitido"; exit 1 ;;
esac
