# Instala y levanta el servidor en Windows (requiere Docker Desktop con WSL2).
# Uso (PowerShell, desde la carpeta del proyecto): .\scripts\instalar-windows.ps1
# ESTADO: no validado todavía en Windows.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

Write-Host "== 1/4 Docker =="
docker version --format '{{.Server.Version}}' | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host "Inicia Docker Desktop y vuelve a ejecutar este script."; exit 1 }

Write-Host "== 2/4 Configuración =="
if (-not (Test-Path .env)) { Copy-Item .env.example .env; Write-Host "Creado .env" }
if (-not (Select-String -Path .env -Pattern '^PLAYIT_SECRET=.+' -Quiet)) {
  Write-Host "Falta PLAYIT_SECRET en .env. Ábrelo con: notepad .env, pega la clave y vuelve a ejecutar."
  exit 1
}

Write-Host "== 3/4 Carpetas =="
New-Item -ItemType Directory -Force data, backups | Out-Null

Write-Host "== 4/4 Arranque =="
docker compose up -d
docker compose ps
