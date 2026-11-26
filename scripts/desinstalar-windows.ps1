# Desinstala lo que instalo scripts\instalar-windows.ps1, para volver a probarlo desde cero.
# Antes de borrar: detiene el servidor y guarda en el Escritorio una copia del mundo
# y del registro de instalacion. No toca la carpeta del repo ni tus archivos personales.
# Ejecutar como administrador, dentro de la carpeta del repo:
#   powershell -ExecutionPolicy Bypass -File scripts\desinstalar-windows.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\desinstalar-windows.ps1 -Completo
# Con -Completo tambien desactiva las funciones de WSL2 (hay que reiniciar despues).
param([switch]$Completo)

$ErrorActionPreference = 'Continue'
$OutputEncoding = New-Object System.Text.UTF8Encoding $false
$Distro     = 'Ubuntu'
$Escritorio = [Environment]::GetFolderPath('Desktop')
$Datos      = Join-Path $env:LOCALAPPDATA 'ServidorMinecraft'
$Log        = Join-Path $Datos 'instalacion.log'
$Menu       = Join-Path ([Environment]::GetFolderPath('Programs')) 'Servidor de Minecraft'
$Fecha      = Get-Date -Format 'yyyyMMdd-HHmmss'
$Accesos    = @('Encender servidor de Minecraft.lnk', 'Apagar servidor de Minecraft.lnk', 'Estado del servidor de Minecraft.lnk')

function Write-Paso([string]$Mensaje) {
    Write-Host ''
    Write-Host ('== ' + $Mensaje) -ForegroundColor Cyan
}

function Test-Administrador {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Administrador)) {
    Write-Host 'Abre PowerShell como administrador y vuelve a ejecutar este comando.'
    Read-Host 'Presiona Enter para cerrar' | Out-Null
    exit 1
}

$distros = (& wsl -l -q 2>$null) | ForEach-Object { ($_ -replace "`0", '').Trim() }
$existeUbuntu = $distros -contains $Distro

Write-Host 'Se va a quitar:'
if ($existeUbuntu) { Write-Host ' - Ubuntu dentro de WSL (servidor y mundo). Antes se guarda una copia en el Escritorio.' }
Write-Host ' - Accesos directos Encender, Apagar y Estado (escritorio y menu inicio)'
Write-Host (' - Carpeta ' + $Datos)
if ($Completo) { Write-Host ' - Funciones de WSL2 de Windows (despues hay que reiniciar)' }
Write-Host 'No se toca la carpeta del repo ni tus archivos personales.'
$respuesta = Read-Host 'Escribe SI para continuar'
if ($respuesta -cne 'SI') {
    Write-Host 'Cancelado. No se cambio nada.'
    Read-Host 'Presiona Enter para cerrar' | Out-Null
    exit 0
}

if ($existeUbuntu) {
    Write-Paso 'Deteniendo el servidor (guarda el mundo)'
    & wsl -d $Distro -u root -- bash -c "cd /root/servidor-minecraft && docker compose stop" 2>$null | Out-Null

    Write-Paso 'Guardando copias en el Escritorio'
    $rutaEscritorio = '/mnt/' + $Escritorio.Substring(0, 1).ToLower() + ($Escritorio.Substring(2) -replace '\\', '/')
    & wsl -d $Distro -u root -- bash -c "tar -czf '$rutaEscritorio/mundo-respaldo-$Fecha.tar.gz' -C /root/servidor-minecraft data" 2>$null
    if ($LASTEXITCODE -eq 0) { Write-Host ('Mundo guardado: mundo-respaldo-' + $Fecha + '.tar.gz') } else { Write-Host 'No se pudo guardar el mundo. Revisa antes de seguir.' }
}
if (Test-Path $Log) {
    Copy-Item -Path $Log -Destination (Join-Path $Escritorio ('instalacion-respaldo-' + $Fecha + '.log')) -Force
    Write-Host ('Registro guardado: instalacion-respaldo-' + $Fecha + '.log')
}

if ($existeUbuntu) {
    Write-Paso 'Borrando Ubuntu de WSL'
    & wsl --terminate $Distro 2>$null | Out-Null
    & wsl --unregister $Distro
}

Write-Paso 'Quitando accesos directos'
foreach ($nombre in $Accesos) {
    Remove-Item -Path (Join-Path $Escritorio $nombre) -Force -ErrorAction SilentlyContinue
}
if (Test-Path $Menu) { Remove-Item -Path $Menu -Recurse -Force -ErrorAction SilentlyContinue }

Write-Paso 'Quitando la carpeta del control'
if (Test-Path $Datos) { Remove-Item -Path $Datos -Recurse -Force -ErrorAction SilentlyContinue }

if ($Completo) {
    Write-Paso 'Desactivando funciones de WSL2'
    foreach ($funcion in 'Microsoft-Windows-Subsystem-Linux', 'VirtualMachinePlatform') {
        Disable-WindowsOptionalFeature -Online -FeatureName $funcion -NoRestart -ErrorAction SilentlyContinue | Out-Null
    }
    Write-Host 'Reinicia la computadora antes de volver a ejecutar el instalador.'
}

Write-Paso 'Listo'
Write-Host 'Ahora se puede volver a ejecutar scripts\instalar-windows.ps1 para probarlo desde cero.'
Read-Host 'Presiona Enter para cerrar' | Out-Null
