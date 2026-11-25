# Servidor de Minecraft Java en casa (KVM + Docker + Playit.gg)

Servidor de Minecraft Java accesible desde internet sin abrir puertos en el router. Corre en una VM de Ubuntu Server sobre KVM, con Docker y un túnel de Playit.gg.

## Arquitectura

| Capa | Componente | Función |
|---|---|---|
| Host | Bazzite (Fedora atomic) con KVM/libvirt | Hipervisor en sesión de usuario |
| VM | Ubuntu Server 26.04.1, 4 GB RAM, 2 CPU | Sistema operativo del servidor |
| Contenedor | `itzg/minecraft-server` (Fabric 26.1.2, loader 0.20.1) | Servidor de Minecraft, 2 GB de heap |
| Contenedor | `ghcr.io/playit-cloud/playit-agent:1.0` | Túnel que publica el puerto 25565 |
| Automatización | `tarea.sh` + llave SSH restringida | Estado, jugadores y respaldo |

## Puesta en marcha

1. Crear la VM de Ubuntu Server y habilitar SSH.
2. Instalar Docker: `sudo apt install -y docker.io docker-compose-v2`.
3. Levantar Minecraft:

```bash
sudo docker run -d --name minecraft -e EULA=TRUE -e TYPE=FABRIC -e VERSION=26.1.2 \
  -e FABRIC_LOADER_VERSION=0.20.1 -e MEMORY=2G -e VIEW_DISTANCE=6 -e SIMULATION_DISTANCE=4 \
  -e MAX_PLAYERS=5 -e ONLINE_MODE=FALSE -p 25565:25565 -v ~/minecraft/data:/data \
  --restart unless-stopped itzg/minecraft-server
```

4. Crear el agente de Playit en Playit.gg (Agents → Add Agent → Docker) y lanzar el contenedor con su clave (ver "Rotación de la clave").
5. Crear el túnel en Playit: Tunnels → Create tunnel, tipo **Minecraft Java**, destino `127.0.0.1` puerto `25565`.

## Operación diaria

- Estado de contenedores: `sudo docker ps`.
- Jugadores conectados: `sudo docker exec minecraft rcon-cli list`.
- Logs: `sudo docker logs --tail 50 minecraft`.
- Ver si el túnel está conectado: `sudo docker logs --tail 5 playit` (debe mostrar `playit connected` y `tunnel_count=1`).
- Reiniciar el servidor: `sudo docker restart minecraft`.

Los dos contenedores usan `--restart unless-stopped` y Docker arranca con el sistema, así que vuelven solos después de un reinicio de la VM. Si la VM está apagada, el servidor también lo está: arráncala desde el host con `virsh -c qemu:///session start srv-ubuntu-01`.

## Respaldo automático

El script `tarea.sh` realiza el respaldo:

1. Pausa los guardados (`save-off`) y fuerza una escritura (`save-all flush`).
2. Crea `~/backups/mundo-AAAA-MM-DD-HHMM.tar.gz` con la carpeta `~/minecraft/data`.
3. Reactiva los guardados (`save-on`).
4. Borra respaldos de más de 7 días.

Se programa con cron, a las 4:00 a. m:

```
0 4 * * * SSH_ORIGINAL_COMMAND=respaldo /home/yonetro/minecraft/tarea.sh >> /home/yonetro/backups/backup.log 2>&1
```

## Acceso restringido para automatización

Existe una llave SSH dedicada que solo puede ejecutar `tarea.sh`. En `~/.ssh/authorized_keys` tiene estas restricciones:

```
command="/home/yonetro/minecraft/tarea.sh",no-pty,no-port-forwarding,no-X11-forwarding,no-agent-forwarding
```

`tarea.sh` acepta únicamente `estado`, `jugadores` y `respaldo`. Cualquier otro comando se rechaza con `Comando no permitido`.

Nota de seguridad: el usuario de la VM pertenece al grupo `docker`, que equivale a root. La seguridad depende de que la llave solo ejecute ese script, así que la llave privada debe quedarse en el equipo que la usa.

## Rotación de la clave de Playit

La clave de un agente da acceso a sus túneles. Si se expone, se debe rotar:

1. En Playit, borrar los agentes viejos (esto también borra sus túneles).
2. Crear un agente nuevo (Agents → Add Agent → Docker) y copiar su clave. No pegarla en ningún chat, documento ni repositorio.
3. En la VM, reemplazar el contenedor pidiendo la clave en silencio:

```bash
sudo docker rm -f playit; read -s -p "Pega la secret key: " K; echo; K=$(echo "$K" | sed 's/.*SECRET_KEY=//; s/ .*//; s/[[:space:]]//g'); sudo docker run -d --name playit --restart unless-stopped --net=host -e SECRET_KEY="$K" ghcr.io/playit-cloud/playit-agent:1.0; unset K
```

4. Verificar con `sudo docker logs --tail 5 playit`.
5. Crear el túnel nuevo en Playit y compartir la dirección pública nueva con los jugadores.

## Solución de problemas

| Síntoma | Causa | Solución |
|---|---|---|
| `MalformedSecret` o `Invalid secret` en playit | La clave se copió mal o está vacía | Copiar de nuevo la clave y repetir el bloque de rotación |
| `Cliente no compatible, usa 1.21.1` | La versión del cliente no coincide con el servidor | Usar la instalación Fabric 26.1.2 con loader 0.20.1 |
| `Error al iniciar sesión: Sesión no válida` | Cuenta sin licencia en modo online | Usar `ONLINE_MODE=FALSE` con whitelist |
| `No estás en la lista blanca` | El nombre distingue mayúsculas en modo sin verificación | Quitar y volver a agregar el nombre exacto con `rcon-cli whitelist` |
| `Can't keep up` y `Watchdog` | Disco lento o poca RAM | Reducir distancia de render y jugadores; mover la VM a un disco SSD |
| `docker: orden no encontrada` en el host | Docker vive dentro de la VM | Ejecutar los comandos dentro de la VM |
| `Server empty for 60 seconds, pausing` | No hay jugadores conectados | Es normal; se reanuda al entrar un jugador |

## Pendientes

- Mover el disco de la VM al SSD NVMe para reducir los avisos de sobrecarga.
- Respaldar solo `world`, la configuración y la whitelist, para reducir el tamaño de cada copia (hoy incluye librerías).
- Migrar a una cuenta oficial de Minecraft para volver al modo online y quitar la whitelist por UUID.
