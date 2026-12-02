# Servidor de Minecraft Java en casa (Docker + Playit.gg)

Servidor de Minecraft Java accesible desde internet **sin abrir puertos en el router**. El tráfico entra por un túnel de Playit.gg hacia un contenedor de Minecraft en tu equipo.

> Si administras el servidor de producción (VM KVM en Bazzite, respaldos con cron, llave SSH restringida y rotación de la clave), esa documentación completa está en [docs/produccion.md](docs/produccion.md).

## Estado de validación

| Parte | Estado |
|---|---|
| Servidor y túnel en VM Ubuntu (KVM), con `docker run` | **Probado en producción** (jugadores conectados) |
| `install.sh` y `scripts/instalar-linux.sh` | Probado en una VM Ubuntu 26.04 limpia (con clave de prueba). **Falta probar con una clave real de Playit** |
| Instalador de Windows con WSL2 y Ubuntu (`scripts/instalar-windows.ps1`) | Probado en una PC Windows 10 Pro con instalación completa. **Falta probar desde cero en otra PC** |
| Accesos directos Encender / Apagar / Estado (Windows) | Probados: encender y apagar |
| `scripts/backup.sh` | Probado con el servidor apagado, con Docker y Podman. **Pendiente con el servidor encendido** |
| `tarea.sh` (acceso restringido por SSH) | **Probado** |

## Requisitos

- **Linux:** Ubuntu 26.04 y Fedora 45 probados desde cero. Bazzite probado con Podman y túnel real. Debian y Arch tienen soporte incluido, pero aún no se han probado. El script instala Docker y `git` cuando faltan.
- **Windows:** Windows 10 (versión 19041 o más nueva) o Windows 11, con la virtualización activada en la BIOS. El instalador prepara WSL2 y Ubuntu solo.
- Cuenta gratuita en [playit.gg](https://playit.gg).
- Mínimo recomendado: 4 GB de RAM libres y un disco SSD.

## Instalación en Linux (una línea)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/YONETRO/servidor-minecraft-kvm-docker/main/install.sh)
```

Descarga el proyecto en `~/servidor-minecraft` y ejecuta el instalador. Si Docker no está, lo instala y continúa en la misma ejecución, sin pedir cerrar sesión. Cuando pida la clave, pégala (no se muestra). Si Playit rechaza la clave, cópiala de nuevo y ejecuta `bash scripts/instalar-linux.sh --clave`.

En sistemas inmutables (Bazzite, Silverblue) el instalador usa Podman sin root si está disponible, sin tocar el sistema base.

## Instalación en Windows

1. Abre PowerShell **como administrador** en la carpeta del proyecto y ejecuta `powershell -ExecutionPolicy Bypass -File scripts\instalar-windows.ps1`.
2. Si Windows pide reiniciar, reinicia y vuelve a ejecutar el mismo comando.
3. Cuando pida la clave, pega tu clave de Playit (no se muestra). Crea el agente antes en playit.gg.
4. Usa los accesos directos **Encender servidor de Minecraft** y **Apagar servidor de Minecraft** del escritorio.

Para desinstalar y volver a probar desde cero: `powershell -ExecutionPolicy Bypass -File scripts\desinstalar-windows.ps1`. Guarda una copia del mundo en el escritorio antes de borrar.

## Crear el agente y el túnel en Playit

1. Entra a [playit.gg](https://playit.gg) → **Agents → Add Agent → Docker**. Copia la **secret key**.
2. Después del arranque, ve a **Tunnels → Create tunnel**:
   - Tipo: **Minecraft Java**.
   - Destino local: **`127.0.0.1:25565`** (es el valor por defecto). Playit corre en la red del host, así que no hay que cambiarlo.
3. Playit te dará una dirección pública del tipo `algo.tun.ply.gg`. Esa es la que pasas a tus amigos.

## Configuración

Todo se cambia en `.env` (ver `.env.example`):

| Variable | Por defecto | Descripción |
|---|---|---|
| `MC_VERSION` | `26.1.2` | Versión de Minecraft. Debe coincidir con la del cliente. |
| `MC_LOADER` | `0.20.1` | Versión del loader de Fabric. |
| `MC_MEMORY` | `2G` | Memoria del servidor. |
| `MC_MAX_PLAYERS` | `5` | Máximo de jugadores. |
| `MC_ONLINE_MODE` | `FALSE` | `FALSE` (por defecto) acepta cuentas originales y sin licencia. `TRUE` solo cuentas originales. Con `FALSE`, cualquiera que tenga la dirección puede entrar: activa la lista blanca para limitarlo. |
| `MC_ENFORCE_WHITELIST` / `MC_WHITELIST` | `FALSE` / vacío | Lista blanca de nombres separados por coma. |

Después de cambiar `.env`, aplica los cambios con `docker compose up -d`.

## Panel del servidor (Linux)

Abra **Servidor de Minecraft** desde el menú de aplicaciones:

| Opción | Qué hace |
|---|---|
| Encender / Apagar / Estado | Arranca, detiene o revisa el servidor y el túnel |
| Jugadores | Muestra quién está conectado |
| Respaldar | Guarda una copia del mundo en `backups/` |
| Cambiar versión | Sube a una versión más nueva. Hace un respaldo antes. No permite bajar de versión (un mundo nuevo no abre en una anterior). Los jugadores deben cambiar la versión en su perfil |
| Configurar | Nombre, dificultad, modo y jugadores máximos. El mundo se conserva |
| Registro | Últimas líneas del servidor |
| Correo | Abre el correo de alertas del servidor de la VM |

Si el servidor está apagado, los cambios de versión y configuración se aplican la próxima vez que lo encienda.

## Operación diaria

| Acción | Comando |
|---|---|
| Estado | `docker compose ps` |
| Jugadores conectados | `docker compose exec minecraft rcon-cli list` |
| Logs del servidor | `docker compose logs --tail 50 minecraft` |
| Estado del túnel | `docker compose logs --tail 5 playit` (debe mostrar `playit connected` y `tunnel_count=1`) |
| Respaldo manual | `bash scripts/backup.sh` (Linux) |
| Detener | `docker compose down` (no borra `data/`) |

## Respaldo

`scripts/backup.sh` pausa los guardados, copia `data/` sin librerías ni logs, reactiva los guardados y conserva 7 días. Para automatizarlo en Linux, agrega en `crontab -e`:

```
0 4 * * * /ruta/al/proyecto/scripts/backup.sh >> /ruta/al/proyecto/backups/backup.log 2>&1
```

## Acceso restringido por SSH (opcional)

`tarea.sh` permite que una llave SSH dedicada ejecute solo tres acciones: `estado`, `jugadores` y `respaldo`. En `~/.ssh/authorized_keys` se restringe con:

```
command="/ruta/al/proyecto/tarea.sh",no-pty,no-port-forwarding,no-X11-forwarding,no-agent-forwarding <llave>
```

Cualquier otro comando se rechaza. El usuario que ejecuta `tarea.sh` no debe estar en el grupo `docker` sin control, porque ese grupo equivale a root.

## Solución de problemas

| Síntoma | Causa | Solución |
|---|---|---|
| `Invalid secret` o `MalformedSecret` en playit | Clave copiada mal o vacía | Vuelve a copiarla y edita `PLAYIT_SECRET` en `.env` |
| `Cliente no compatible, usa 1.21.1` | Versión del cliente distinta | Usa la misma versión que `MC_VERSION` |
| `Sesión no válida` | Cuenta sin licencia en modo online | `MC_ONLINE_MODE=FALSE` y lista blanca |
| No estás en la lista blanca | Mayúsculas distintas en modo sin verificación | Escribe el nombre exacto con `rcon-cli whitelist add` |
| `Can't keep up` y `Watchdog` | Disco lento o poca RAM | Reduce `MC_VIEW_DISTANCE` y `MC_MAX_PLAYERS`; usa un SSD |
| `docker: orden no encontrada` | Docker no está instalado o no estás en el grupo | Ejecuta el instalador de Linux |

## Seguridad

- `.env` tiene la clave de Playit y **nunca** debe subirse a git (ya está en `.gitignore`).
- Si una clave se expone, bórrala en Playit, crea un agente nuevo y actualiza `.env`.
- Con `MC_ONLINE_MODE=FALSE`, cualquiera que conozca la dirección y un nombre de la lista blanca puede entrar. No publiques la dirección en lugares abiertos.
