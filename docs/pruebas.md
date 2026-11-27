# Registro de pruebas

Este documento separa lo que el asistente verificó directamente de lo que
reportó el responsable del proyecto. Solo se marca como verificado lo que
se comprobó con registros.

## Verificado por el asistente (26-nov-2026)

- **Instalación desatendida de Ubuntu 26.04.1 desde ISO** (VM `srv-prueba-iso`):
  completada, con apagado automático al terminar.
- **Acceso por SSH** con el usuario de la configuración, y `sudo` sin contraseña.
- **Ubuntu 26.04.1 LTS** confirmado con `lsb_release`.
- **Docker 29.10.1** presente en la VM de prueba.
- **Puerto de Minecraft** publicado solo en `127.0.0.1:25565`.

## Reportado por el responsable (sin registros adjuntos)

- **Instalador de Linux** (`install.sh`) ejecutado en una VM Ubuntu 26.04 limpia, con clave de prueba: funcionó.
- **Instalador de Linux** ejecutado en la VM de prueba de la ISO: funcionó.


- **Instalador de Windows** en una PC Windows 10 Pro: funcionó.

## Verificado con diagnóstico (26-nov-2026, 01:05)

El diagnóstico se generó con `scripts/diagnostico-windows.ps1` (commit cb6206e)
y su archivo no forma parte del repositorio porque contiene datos personales.

- Windows 10 Pro 19045, WSL 3.0.5.0, Ubuntu 26.04.1 LTS dentro de WSL.
- Docker 29.10.1 con dos contenedores en marcha: `minecraft` (healthy) y `playit`.
- Minecraft Fabric 26.1.2 arrancó y creó el mundo.
- Playit conectado con la cuenta verificada y el túnel cargado.
- Un jugador entró y salió a través del túnel.
- Accesos directos Encender, Apagar y Estado creados.
- Los errores de un intento anterior (00:10) quedaron resueltos en las ejecuciones siguientes (00:19 y 00:35).

## Pendiente

- Prueba con una clave real de Playit y túnel conectado de extremo a extremo.
- Prueba de `scripts/backup.sh` con el servidor en marcha.
- Prueba del instalador de Windows desde cero en otra PC.
- Registro de la fecha y la versión de cada prueba reportada.

## Verificado con el instalador de Linux (27-nov-2026, commit ecefbe2)

Pruebas de extremo a extremo, con clave de Playit falsa. Playit rechazar la
clave falsa es el resultado esperado; la prueba con clave real sigue pendiente.

- **Ubuntu 26.04.1 LTS** (VM `srv-prueba-iso`), instalador reejecutado con el
  código nuevo: Minecraft `healthy`, Playit rechazó la clave falsa como se espera.
- **Fedora 45 Cloud** (VM `fedora-test`, desde cero, SELinux en **Enforcing**):
  - `install.sh` instaló `git` con `dnf`.
  - Docker 29.10.1 instalado con get.docker.com, sin usar el respaldo de Fedora.
  - Minecraft `healthy` con el volumen `./data:/data:z`.
  - Observado: el volumen recibe la opción `z`, pero los archivos del mundo
    conservan la etiqueta `user_home_t`. El servidor funciona con la política
    por defecto; no está confirmado en otras configuraciones de SELinux.

## Sin probar todavía

- Debian, Arch y openSUSE (el código los soporta, pero no se han ejecutado).
- Bazzite y Silverblue: no tienen Docker; el instalador lo indica al inicio.
- Clave real de Playit en las VMs Linux.
- Reinicio de la VM y arranque automático de los contenedores.
