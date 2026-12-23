; Instalador do Voltz para Windows (Inno Setup 6.3 ou mais novo).
; Normalmente chamado por build-windows.ps1, que passa a versão e a pasta.
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\dist\windows"
#endif

[Setup]
; O AppId identifica o app nas atualizações: não mude depois de distribuir.
AppId={{6F0E6D1B-93C4-4E0B-9D55-7A41C2B8E3F0}
AppName=VoltzCine
AppVersion={#AppVersion}
AppPublisher=VoltzCine
DefaultDirName={autopf}\Voltz
DefaultGroupName=VoltzCine
DisableProgramGroupPage=yes
; Instala só para o usuário atual: não pede senha de administrador.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\dist
OutputBaseFilename=Voltz-{#AppVersion}-windows-setup
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Voltz.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Fecha o app aberto antes de atualizar.
CloseApplications=yes

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
; Arquivos da versão anterior que a nova pode não ter mais.
Type: filesandordirs; Name: "{app}\data"
; Atalhos com os nomes antigos.
Type: files; Name: "{group}\Voltz.lnk"
Type: files; Name: "{autodesktop}\Voltz.lnk"
Type: files; Name: "{group}\Voltz Cine.lnk"
Type: files; Name: "{autodesktop}\Voltz Cine.lnk"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\VoltzCine"; Filename: "{app}\Voltz.exe"
Name: "{autodesktop}\VoltzCine"; Filename: "{app}\Voltz.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Voltz.exe"; Description: "{cm:LaunchProgram,VoltzCine}"; Flags: nowait postinstall skipifsilent
; Atualização pelo próprio app (/SILENT /RELAUNCH=1): abre o Voltz de novo no fim.
Filename: "{app}\Voltz.exe"; Flags: nowait; Check: Relaunch

[Code]
function Relaunch: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:relaunch|0}') = '1');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Dir: String;
begin
  if CurUninstallStep <> usPostUninstall then
    Exit;
  Dir := ExpandConstant('{localappdata}\Voltz');
  if not DirExists(Dir) then
    Exit;
  { Padrão "Não": sem resposta (ou desinstalação silenciosa), os dados ficam. }
  if SuppressibleMsgBox('Apagar também seus dados do VoltzCine?' + #13#10#13#10 +
     'Continuar assistindo, addons, trackers, ajustes e cache de vídeo.',
     mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES then
    DelTree(Dir, True, True, True);
end;
