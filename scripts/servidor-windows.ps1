# Control del servidor de Minecraft en Windows: encender, apagar o ver el estado.
# Lo usan los accesos directos que crea el instalador. No crea tareas ni arranca solo.
param([ValidateSet('encender', 'apagar', 'estado')][string]$Accion = 'estado')

$Distro  = 'Ubuntu'
$Carpeta = '/root/servidor-minecraft'
# Entrada a los programas de Linux sin BOM (un BOM rompe el primer comando).
$OutputEncoding = New-Object System.Text.UTF8Encoding $false

function Pausa { Read-Host 'Presiona Enter para cerrar' | Out-Null }

function Test-DistroInstalada {
    $lista = (& wsl -l -q 2>$null) | ForEach-Object { ($_ -replace "`0", '').Trim() }
    return ($lista -contains $Distro)
}

if (-not (Test-DistroInstalada)) {
    Write-Host 'El servidor todavia no esta instalado. Ejecuta scripts\instalar-windows.ps1 primero.'
    Pausa
    exit 1
}

switch ($Accion) {
    'encender' {
        Write-Host 'Encendiendo el servidor...'
        & wsl -d $Distro -u root -- bash -c "cd $Carpeta && docker compose up -d"
        if ($LASTEXITCODE -ne 0) {
            Write-Host 'No se pudo encender. Ejecuta "Estado del servidor de Minecraft" para ver el detalle.'
            Pausa
            exit 1
        }
        # Mantiene Ubuntu activa mientras el servidor esta encendido (no arranca sola al iniciar Windows).
        Start-Process -WindowStyle Hidden -FilePath 'wsl.exe' -ArgumentList "-d $Distro --exec sleep infinity"
        Write-Host 'Servidor encendido. Para apagarlo usa "Apagar servidor de Minecraft".'
    }
    'apagar' {
        Write-Host 'Apagando el servidor (guarda el mundo antes de cerrar)...'
        & wsl -d $Distro -u root -- bash -c "cd $Carpeta && docker compose stop"
        & wsl --terminate $Distro *> $null
        Write-Host 'Servidor apagado.'
    }
    'estado' {
        & wsl -d $Distro -u root -- bash -c "cd $Carpeta && docker compose ps"
    }
}

Pausa
