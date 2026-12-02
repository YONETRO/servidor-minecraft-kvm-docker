# Servidor de Minecraft en casa: explicación del proyecto

Actualizado: 2 de diciembre de 2026.

## Qué es

Un servidor de Minecraft Java (versión 26.1.2, con Fabric) que corre en un computador con Linux. Los amigos entran desde internet sin que haya que cambiar la configuración del router.

## Cómo funciona

```
Amigos (Minecraft) → dirección pública de Playit → agente Playit → servidor de Minecraft
                                        (los dos corren en contenedores Docker en el equipo)
```

## Conceptos de la guía

- **Ubuntu Server:** sistema sin pantalla gráfica, pensado para servidores. Se maneja desde la terminal.
- **Máquina virtual:** una computadora simulada dentro de la real. Sirve para aislar un servidor del resto del sistema.
- **Docker:** cada programa corre en un contenedor, un espacio aislado con todo lo que necesita. Se instala o se borra sin dejar restos en el sistema.
- **SSH:** conexión cifrada para administrar el equipo desde otra máquina.
- **Firewall (ufw):** bloquea las conexiones entrantes, excepto las necesarias: SSH (22) y Minecraft (25565).
- **Por qué no se abren puertos:** Playit crea el túnel desde dentro hacia afuera, así que el router no necesita configuración.

## Cómo se instala

Con un solo comando en la terminal (está en el README). El instalador prepara Docker, descarga el servidor y pide la clave del agente de Playit. La clave se pega en la terminal y no se muestra.

## Qué está probado

| Parte | Estado |
|---|---|
| Ubuntu 26.04 desde cero, con clave de prueba | Probado |
| Fedora 45 desde cero, con clave de prueba | Probado |
| Bazzite con Podman y túnel real | Probado |
| Servidor en producción con jugadores conectados | Probado |
| Instalación nueva con clave real de Playit | **Pendiente** |
| Respaldo (`scripts/backup.sh`) con el servidor encendido | **Pendiente** |

## Decisiones de seguridad

- **Cuentas sin licencia:** el servidor acepta cuentas no oficiales para que el juego sea accesible a los amigos. Por eso usa lista blanca: solo entran los nombres autorizados.
- **Ninguna clave se guarda en el repositorio.** El archivo `.env` está excluido en `.gitignore`.
