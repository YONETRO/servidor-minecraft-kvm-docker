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

## Pendiente

- Prueba con una clave real de Playit y túnel conectado de extremo a extremo.
- Prueba de `scripts/backup.sh` con el servidor en marcha.
- Prueba del instalador de Windows desde cero en otra PC.
- Registro de la fecha y la versión de cada prueba reportada.
