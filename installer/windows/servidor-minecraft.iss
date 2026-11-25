; Instalador de Windows para el servidor de Minecraft (Inno Setup 6).
; Compilar en Windows:  ISCC.exe installer\windows\servidor-minecraft.iss
; O automático: la acción .github/workflows/instalador-windows.yml al publicar un tag v*.

#define MyAppName "Servidor de Minecraft"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "YONETRO"

[Setup]
AppId={{7B3E2C1A-4F5D-4A8B-9C6E-2D1F0A9B8C7D}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\ServidorMinecraft
DefaultGroupName={#MyAppName}
OutputDir=output
OutputBaseFilename=instalador-servidor-minecraft-{#MyAppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
DisableProgramGroupPage=yes

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Files]
; Copia el proyecto completo, sin datos del mundo, respaldos ni el archivo .env.
Source: "..\..\*"; DestDir: "{app}"; Excludes: ".git*;data;backups;.env;installer\windows\output"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\Editar configuración (.env)"; Filename: "notepad.exe"; Parameters: """{app}\.env"""
Name: "{group}\Desinstalar {#MyAppName}"; Filename: "{uninstallexe}"

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\scripts\instalar-windows.ps1"""; Description: "Levantar el servidor ahora"; Flags: postinstall waituntilterminated shellexec skipifsilent

[Code]
function InitializeSetup(): Boolean;
var
  DockerExe: string;
  ResultCode: Integer;
begin
  Result := True;
  DockerExe := ExpandConstant('{pf}\Docker\Docker\Docker Desktop.exe');
  if not FileExists(DockerExe) then
  begin
    if MsgBox('Docker Desktop no está instalado. El servidor lo necesita (con WSL2).' + #13#10 +
              '¿Quieres abrir la página de descarga ahora? Instálalo, reinicia si lo pide y vuelve a ejecutar este instalador.',
              mbError, MB_YESNO) = IDYES then
      ShellExec('open', 'https://www.docker.com/products/docker-desktop/', '', '', SW_SHOWNORMAL, ewNoWait, ResultCode);
    Result := False;
  end;
end;
