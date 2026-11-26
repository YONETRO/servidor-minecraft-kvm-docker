# Diagnostico de solo lectura para el servidor de Minecraft en Windows.
# No instala, no cambia y no borra nada. Genera un archivo de texto en el Escritorio
# con el estado del equipo, de WSL/Ubuntu, de Docker y los logs recientes.
# La clave de Playit se oculta en el archivo.
# Ejecutar en PowerShell (es mejor como administrador para ver las funciones de Windows):
#   powershell -ExecutionPolicy Bypass -File scripts\diagnostico-windows.ps1

$ErrorActionPreference = 'Continue'
$Distro     = 'Ubuntu'
$Escritorio = [Environment]::GetFolderPath('Desktop')
# Cada ejecucion crea un archivo nuevo: diagnostico-servidor-1.txt, -2, -3... Nunca sobrescribe.
$numero = 1
while (Test-Path (Join-Path $Escritorio ('diagnostico-servidor-{0}.txt' -f $numero))) { $numero++ }
$Salida     = Join-Path $Escritorio ('diagnostico-servidor-{0}.txt' -f $numero)
$Datos      = Join-Path $env:LOCALAPPDATA 'ServidorMinecraft'
$Lineas     = New-Object System.Collections.Generic.List[string]

function Ocultar([string]$Texto) {
    return ($Texto -replace '(?i)(PLAYIT_SECRET|SECRET_KEY)\s*[=:]\s*\S+', '$1=<oculto>')
}

function Add-Seccion([string]$Titulo) {
    $Lineas.Add('')
    $Lineas.Add('==== ' + $Titulo + ' ====')
}

function Add-Texto($Entrada) {
    $texto = ($Entrada | Out-String) -replace "`0", ''
    foreach ($linea in ($texto -split "`r?`n")) {
        $Lineas.Add((Ocultar $linea))
    }
}

# Los comandos de Ubuntu se escriben en un archivo .sh temporal (UTF-8 sin BOM)
# y se ejecutan desde Windows. Asi no se pierden comillas, barras ni la primera linea.
function Add-Wsl([string]$Titulo, [string]$Comando) {
    Add-Seccion $Titulo
    $archivo = Join-Path $env:TEMP ('diagnostico-' + [guid]::NewGuid().ToString('N') + '.sh')
    $contenido = ($Comando -replace "`r", '') + "`n"
    [IO.File]::WriteAllText($archivo, $contenido, (New-Object System.Text.UTF8Encoding $false))
    $ruta = '/mnt/' + $archivo.Substring(0, 1).ToLower() + ($archivo.Substring(2) -replace '\\', '/')
    Add-Texto (& wsl -d $Distro -u root -- bash $ruta 2>&1)
    Remove-Item -Path $archivo -ErrorAction SilentlyContinue
}

Add-Seccion 'Fecha y usuario'
Add-Texto ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
Add-Texto ('Usuario: ' + $env:USERNAME + '  Equipo: ' + $env:COMPUTERNAME)
Add-Texto ('Diagnostico numero: ' + $numero)
Add-Texto ('Version del codigo (commit): ' + (& git -C (Split-Path -Parent $PSScriptRoot) rev-parse --short HEAD 2>&1))
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
Add-Texto ('Como administrador: ' + (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))

Add-Seccion 'Windows y hardware'
$os = Get-CimInstance Win32_OperatingSystem
Add-Texto ('Windows: ' + $os.Caption + ' compilacion ' + $os.BuildNumber)
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$sistema = Get-CimInstance Win32_ComputerSystem
Add-Texto ('CPU: ' + $cpu.Name)
Add-Texto ('Virtualizacion en BIOS (puede salir falsa aunque WSL funcione): ' + $cpu.VirtualizationFirmwareEnabled)
Add-Texto ('Hipervisor activo: ' + $sistema.HypervisorPresent)
Add-Texto ('RAM total GB: ' + [math]::Round($os.TotalVisibleMemorySize / 1MB, 1))
Add-Texto ('Disco libre en C GB: ' + [math]::Round((Get-PSDrive C).Free / 1GB, 1))

Add-Seccion 'Funciones de Windows (sin administrador salen vacias)'
foreach ($f in 'VirtualMachinePlatform', 'Microsoft-Windows-Subsystem-Linux') {
    $estado = (Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue).State
    Add-Texto ($f + ': ' + $estado)
}

Add-Seccion 'WSL'
Add-Texto (& wsl --version 2>&1)
Add-Texto (& wsl --status 2>&1)
Add-Texto (& wsl -l -v 2>&1)

Add-Seccion 'Registro del instalador (ultimas 200 lineas)'
$log = Join-Path $Datos 'instalacion.log'
if (Test-Path $log) { Add-Texto (Get-Content $log -Tail 200) } else { Add-Texto 'No existe el registro del instalador.' }

Add-Seccion 'Accesos directos y control'
$menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Servidor de Minecraft'
foreach ($carpeta in @($Escritorio, $menu)) {
    Add-Texto ('-- ' + $carpeta)
    Add-Texto (Get-ChildItem -Path $carpeta -Filter '*Minecraft*.lnk' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
}
Add-Texto ('Control copiado en ' + $Datos + ': ' + (Test-Path (Join-Path $Datos 'servidor-windows.ps1')))

Add-Seccion 'Tareas programadas (deben ser ninguna)'
Add-Texto (Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'ServidorMinecraft*' } | ForEach-Object { $_.TaskName })

Add-Wsl 'Ubuntu: sistema y systemd' @'
cat /etc/os-release | head -n 3
echo ---
cat /etc/wsl.conf 2>/dev/null
echo ---
systemctl is-system-running
echo ---
uname -r
'@

Add-Wsl 'Ubuntu: repo del servidor' @'
cd /root/servidor-minecraft 2>/dev/null && git log --oneline -3
echo ---
ls -la /root/servidor-minecraft 2>&1 | head -n 40
'@

Add-Wsl 'Ubuntu: datos del mundo' @'
du -sh /root/servidor-minecraft/data 2>&1
ls -la /root/servidor-minecraft/data 2>&1 | head -n 20
'@

Add-Wsl 'Ubuntu: configuracion (claves ocultas)' @'
cat /root/servidor-minecraft/.env 2>&1
'@

Add-Wsl 'Docker: estado del servicio' @'
systemctl is-active docker
docker version --format '{{.Server.Version}}' 2>&1
docker info 2>&1 | head -n 20
'@

Add-Wsl 'Docker: contenedores' @'
cd /root/servidor-minecraft && docker compose ps -a 2>&1
'@

Add-Wsl 'Docker: logs de Minecraft (ultimas 150)' @'
cd /root/servidor-minecraft && docker compose logs --tail 150 minecraft 2>&1
'@

Add-Wsl 'Docker: logs de Playit (ultimas 60)' @'
cd /root/servidor-minecraft && docker compose logs --tail 60 playit 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
'@

Add-Wsl 'Puerto 25565 dentro de Ubuntu' @'
ss -ltn | grep 25565 || echo "no escucha"
'@

Add-Wsl 'Journal de Docker (ultimas 40)' @'
journalctl -u docker --no-pager -n 40 2>&1
'@

$Lineas | Set-Content -Path $Salida -Encoding UTF8
Write-Host ''
Write-Host ('Listo. Archivo: ' + $Salida)
Write-Host 'Abre ese archivo y pegalo completo en el chat.'
Read-Host 'Presiona Enter para cerrar' | Out-Null
