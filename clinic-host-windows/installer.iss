; Inno Setup script for Azo Clinic Host (the clinic server for Windows). Built by
; .github/workflows/clinic-host-windows.yml:
;   iscc /DAppVersion=1.0.31 /DSourceDir=<package folder> /DOutDir=out /DOutName=... installer.iss
; Installs per user by default (no admin password needed); the setup offers "all users" too.
; The clinic's data is never in the install folder (it is in %LOCALAPPDATA%\AzoClinicHost), so
; updating or uninstalling keeps it.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#define ExeName "AzoClinicHost.exe"

[Setup]
; Never change AppId: it is how an update finds the earlier install and replaces it in place.
AppId={{28BD43EE-17DE-416B-9B84-F7F9B1F70100}
AppName=Azo Clinic Host
AppVersion={#AppVersion}
AppVerName=Azo Clinic Host {#AppVersion}
AppPublisher=A-ZO Clinic
DefaultDirName={autopf}\Azo Clinic Host
DefaultGroupName=Azo Clinic Host
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutDir}
OutputBaseFilename={#OutName}
SetupIconFile={#SourcePath}\panel\icon.ico
UninstallDisplayIcon={app}\{#ExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; An update brings a whole new server and Java runtime; old jars must not stay on the classpath.
Type: filesandordirs; Name: "{app}\server"
Type: filesandordirs; Name: "{app}\jre"

[Icons]
Name: "{group}\Azo Clinic Host"; Filename: "{app}\{#ExeName}"
Name: "{group}\{cm:UninstallProgram,Azo Clinic Host}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Azo Clinic Host"; Filename: "{app}\{#ExeName}"; Tasks: desktopicon

[Registry]
; The panel adds this "start with Windows" entry itself; uninstalling removes it.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "AzoClinicHost"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\{#ExeName}"; Description: "{cm:LaunchProgram,Azo Clinic Host}"; Flags: nowait postinstall skipifsilent

[Code]
// The running server holds files in {app}\jre and {app}\server; stop it (cleanly, through the
// panel's --stop) and close the panel before files are replaced or removed.
procedure StopServer();
var
  Code: Integer;
  Exe: String;
begin
  Exe := ExpandConstant('{app}\{#ExeName}');
  if FileExists(Exe) then
    Exec(Exe, '--stop', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#ExeName}', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  StopServer();
  Result := '';
end;

function InitializeUninstall(): Boolean;
begin
  StopServer();
  Result := True;
end;
