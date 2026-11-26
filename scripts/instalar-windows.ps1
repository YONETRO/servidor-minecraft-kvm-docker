# Instalador del servidor de Minecraft para Windows.
# Ejecutar desde PowerShell "como administrador", dentro de la carpeta del proyecto:
#   powershell -ExecutionPolicy Bypass -File scripts\instalar-windows.ps1
# Si Windows pide reiniciar, reinicia y vuelve a ejecutar exactamente el mismo comando.
# Es seguro repetirlo: lo que ya esta hecho se salta y los datos del mundo se conservan.

# Los programas externos (wsl, dism) escriben avisos por error estandar: no deben
# convertirse en excepciones. Los cmdlets usan -ErrorAction Stop y los programas
# externos se revisan con $LASTEXITCODE.
$ErrorActionPreference = 'Continue'
# Entrada a los programas de Linux sin BOM (un BOM rompe el primer comando).
$OutputEncoding = New-Object System.Text.UTF8Encoding $false
$Distro  = 'Ubuntu'
$Repo    = 'https://github.com/YONETRO/servidor-minecraft-kvm-docker.git'
$Destino = Join-Path $env:LOCALAPPDATA 'ServidorMinecraft'
$Log     = Join-Path $Destino 'instalacion.log'

New-Item -ItemType Directory -Force -Path $Destino | Out-Null

function Write-Log([string]$Mensaje) {
    $linea = '{0} {1}' -f (Get-Date -Format 'HH:mm:ss'), $Mensaje
    Write-Host $linea
    Add-Content -Path $Log -Value $linea
}

function Salir([string]$Mensaje, [int]$Codigo = 1) {
    Write-Log $Mensaje
    Read-Host 'Presiona Enter para cerrar' | Out-Null
    exit $Codigo
}

function Test-Administrador {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Administrador)) {
    Salir 'Abre PowerShell como administrador (clic derecho en PowerShell > Ejecutar como administrador) y vuelve a ejecutar este comando.'
}

try {
    Write-Log '== Instalador de Minecraft para Windows =='

    # 1. Virtualizacion activada en la BIOS
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $sistema = Get-CimInstance Win32_ComputerSystem
    if (-not $cpu.VirtualizationFirmwareEnabled -and -not $sistema.HypervisorPresent) {
        Salir 'La virtualizacion esta desactivada en la BIOS. Activa Intel VT-x o AMD-V, reinicia y vuelve a ejecutar este comando.'
    }
    Write-Log 'Virtualizacion: OK'

    # 2. Funciones de Windows para WSL2. Si se activan ahora, hace falta reiniciar.
    $activadas = $false
    foreach ($f in 'VirtualMachinePlatform', 'Microsoft-Windows-Subsystem-Linux') {
        if ((Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction Stop).State -ne 'Enabled') {
            Write-Log "Activando $f ..."
            Enable-WindowsOptionalFeature -Online -FeatureName $f -All -NoRestart -ErrorAction Stop | Out-Null
            $activadas = $true
        }
    }
    if ($activadas) {
        Salir 'Se activaron funciones de Windows. REINICIA la computadora y vuelve a ejecutar este mismo comando.' 0
    }

    # 3. WSL2 y Ubuntu (sin crear usuario: se usa root)
    Write-Log 'Preparando WSL2...'
    & wsl --set-default-version 2 2>$null | Out-Null
    & wsl --update 2>$null | Out-Null
    $distros = (& wsl -l -q 2>$null) | ForEach-Object { ($_ -replace "`0", '').Trim() }
    if ($distros -notcontains $Distro) {
        Write-Log "Instalando $Distro..."
        & wsl --install -d $Distro --no-launch
        # Si la tienda de Microsoft esta bloqueada, se intenta con la descarga directa.
        if ($LASTEXITCODE -ne 0) { & wsl --install -d $Distro --no-launch --web-download }
        if ($LASTEXITCODE -ne 0) { Salir "No se pudo instalar $Distro en WSL." }
    } else {
        Write-Log "$Distro ya estaba instalado."
    }

    # 4. Ubuntu: systemd (para Docker) y herramientas base. Todo como root.
    Write-Log 'Configurando Ubuntu...'
    $configurar = @'
set -e
export DEBIAN_FRONTEND=noninteractive
printf "[boot]\nsystemd=true\n" > /etc/wsl.conf
apt-get update -qq
apt-get install -y -qq git curl ca-certificates >/dev/null
'@
    ($configurar -replace "`r", '') | & wsl -d $Distro -u root -- bash -s
    if ($LASTEXITCODE -ne 0) { Salir 'No se pudo configurar Ubuntu.' }
    & wsl --terminate $Distro *> $null

    Write-Log 'Esperando a que Ubuntu arranque...'
    $listo = $false
    for ($i = 0; $i -lt 60 -and -not $listo; $i++) {
        $estado = (& wsl -d $Distro -u root -- systemctl is-system-running 2>$null) -join ''
        if ($estado -match 'running|degraded') { $listo = $true } else { Start-Sleep -Seconds 3 }
    }
    if (-not $listo) { Salir 'Ubuntu no arranco con systemd. Revisa el log.' }

    # 5. Copiar el servidor a Ubuntu. Solo se actualiza el codigo: data/ y .env no se tocan.
    $raiz = Split-Path -Parent $PSScriptRoot
    if (Test-Path (Join-Path $raiz 'docker-compose.yml')) {
        Write-Log 'Copiando el servidor a Ubuntu...'
        # Ruta de Windows a la ruta de WSL (C:\Users\x -> /mnt/c/Users/x). No usamos wslpath:
        # las barras invertidas se pierden al pasar argumentos por wsl.
        $rutaWsl = '/mnt/' + $raiz.Substring(0, 1).ToLower() + ($raiz.Substring(2) -replace '\\', '/')
        # Bash no acepta finales de linea CRLF: se normalizan a LF los scripts y los archivos de configuracion.
        & wsl -d $Distro -u root -- bash -c "mkdir -p /root/servidor-minecraft && cp -r '$rutaWsl'/. /root/servidor-minecraft/ && find /root/servidor-minecraft -type f \( -name '*.sh' -o -name '*.yml' -o -name '*.example' \) -exec sed -i 's/\r$//' {} +"
    } else {
        Write-Log 'Descargando el servidor desde GitHub...'
        & wsl -d $Distro -u root -- bash -c "if [ -d /root/servidor-minecraft/.git ]; then git -C /root/servidor-minecraft pull --ff-only; else git clone '$Repo' /root/servidor-minecraft; fi"
    }
    if ($LASTEXITCODE -ne 0) { Salir 'No se pudo copiar ni descargar el servidor dentro de Ubuntu.' }

    # 6. Docker, Minecraft y Playit (el mismo instalador que en Linux)
    Write-Log 'Instalando Docker y el servidor. La primera vez tarda varios minutos.'
    Write-Log 'Cuando aparezca la pregunta, pega la clave de Playit (no se muestra).'
    & wsl -d $Distro -u root -- bash -c 'cd /root/servidor-minecraft && bash scripts/instalar-linux.sh'
    if ($LASTEXITCODE -ne 0) { Salir 'La instalacion del servidor no termino bien. Revisa el mensaje de arriba.' }

    # 7. Control para el usuario: accesos directos, sin tareas ni arranque automatico.
    Write-Log 'Creando los accesos directos Encender y Apagar...'
    Copy-Item -Path (Join-Path $PSScriptRoot 'servidor-windows.ps1') -Destination $Destino -Force -ErrorAction Stop
    $control = Join-Path $Destino 'servidor-windows.ps1'
    $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Servidor de Minecraft'
    New-Item -ItemType Directory -Force -Path $menu | Out-Null
    $shell = New-Object -ComObject WScript.Shell
    $accesos = @(
        @{ Nombre = 'Encender servidor de Minecraft'; Accion = 'encender' },
        @{ Nombre = 'Apagar servidor de Minecraft';   Accion = 'apagar' },
        @{ Nombre = 'Estado del servidor de Minecraft'; Accion = 'estado' }
    )
    foreach ($a in $accesos) {
        foreach ($carpeta in @([Environment]::GetFolderPath('Desktop'), $menu)) {
            $lnk = $shell.CreateShortcut((Join-Path $carpeta ($a.Nombre + '.lnk')))
            $lnk.TargetPath = 'powershell.exe'
            $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$control`" -Accion $($a.Accion)"
            $lnk.WorkingDirectory = $Destino
            $lnk.Save()
        }
    }

    Write-Log 'Listo. Usa "Encender servidor de Minecraft" cuando quieras jugar y "Apagar servidor de Minecraft" al terminar.'
} catch {
    Salir $_.Exception.Message
}

Read-Host 'Presiona Enter para cerrar' | Out-Null
