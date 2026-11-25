# Servidor de Minecraft Java con KVM, Docker y Playit.gg

## Arquitectura
- Bazzite (host) con KVM/libvirt en sesión de usuario.
- VM `srv-ubuntu-01`: Ubuntu Server 26.04.1, 4 GB RAM, 2 CPU, disco qcow2 en el disco interno.
- Dentro de la VM, Docker con dos contenedores:
  - `minecraft`: imagen `itzg/minecraft-server`, Fabric 26.1.2, loader 0.20.1, 2 GB de heap.
  - `playit`: agente `playit-agent` que publica el puerto 25565 sin abrir puertos en el router.
- Dirección pública del servidor: asignada por Playit.gg (túnel Minecraft Java).

## Operación diaria
- Estado de contenedores: `ssh` a la VM y `docker ps`.
- Jugadores conectados: `docker exec minecraft rcon-cli list`.
- Respaldo manual: `docker exec minecraft rcon-cli save-off`, copia de `~/minecraft/data`, `save-on`.
- Respaldo automático: cron a las 4:00 a. m. ejecuta `tarea.sh` con `SSH_ORIGINAL_COMMAND=respaldo`.
  Conserva los respaldos 7 días en `~/backups`.

## Acceso restringido para automatización
- Una llave SSH dedicada (`bot-minecraft-limitado`) solo puede ejecutar `tarea.sh`.
- `tarea.sh` acepta únicamente `estado`, `jugadores` y `respaldo`; cualquier otro comando se rechaza.
- Las opciones `no-pty`, `no-port-forwarding` y `no-agent-forwarding` están activas en `authorized_keys`.
- El usuario de la VM pertenece al grupo `docker`, que equivale a root. Por eso la llave debe mantenerse privada.

## Problemas encontrados y soluciones
1. **Avisos "Can't keep up" y watchdog con cierre del servidor.**
   Causa: disco HDD lento para escribir chunks y poca RAM para 2 GB de heap.
   Solución: distancia de render 6, simulación 4, máximo 5 jugadores. Recomendación pendiente: mover la VM al NVMe.
2. **Cliente sin cuenta oficial (`Sesión no válida`).**
   Solución: `ONLINE_MODE=FALSE` con whitelist. El riesgo es que cualquiera con la dirección y un nombre de la whitelist pueda entrar; por eso no se publica la dirección.
3. **Whitelist sin efecto con mayúsculas.**
   Causa: en modo sin verificación, la identidad del jugador se calcula con el UUID a partir del nombre exacto (`yonetro` y `YONETRO` son distintos).
   Solución: entrada escrita en `whitelist.json` con el UUID offline de `YONETRO`.
4. **Versión de cliente incompatible (`Cliente no compatible`).**
   Causa: el servidor tenía 1.21.1 y el cliente tenía Fabric 26.x.
   Solución: migración a Fabric 26.1.2 con copia del mundo de 1.21.1 en `data-1.21.1-respaldo`.
5. **Clave de Playit expuesta en una conversación.**
   Pendiente: rotar la clave del agente y borrar el agente anterior en la web de Playit.

## Seguridad y pendientes
- Rotar la clave de Playit (pendiente).
- Reducir el respaldo para copiar solo el mundo, la configuración y la whitelist.
- Mover la VM al NVMe para reducir los avisos de sobrecarga.
- Usar una cuenta oficial de Minecraft cuando sea posible, para volver al modo online.
