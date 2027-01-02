; Inno Setup script for the Windows clinic app. Built by .github/workflows/clinic-app-windows.yml:
;   iscc /DAppVersion=1.0.30 /DSourceDir=<Release folder> /DExeName=azo_clinic.exe /DOutDir=out /DOutName=... installer.iss
; Installs per user by default (no admin password needed); the setup offers "all users" too.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef ExeName
  #define ExeName "azo_clinic.exe"
#endif

[Setup]
; Never change AppId: it is how an update finds the earlier install and replaces it in place.
AppId={{6B0E2F4C-3A8D-4C1E-9F57-A20C1D7E5B31}
AppName=Azo Clinic
AppVersion={#AppVersion}
AppVerName=Azo Clinic {#AppVersion}
AppPublisher=A-ZO Clinic
DefaultDirName={autopf}\Azo Clinic
DefaultGroupName=Azo Clinic
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutDir}
OutputBaseFilename={#OutName}
SetupIconFile={#SourcePath}\..\..\windows\runner\resources\app_icon.ico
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

[Icons]
Name: "{group}\Azo Clinic"; Filename: "{app}\{#ExeName}"
Name: "{group}\{cm:UninstallProgram,Azo Clinic}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Azo Clinic"; Filename: "{app}\{#ExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#ExeName}"; Description: "{cm:LaunchProgram,Azo Clinic}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Made by the app itself the first time it shows a notification (Windows needs it for toasts).
Type: files; Name: "{userprograms}\Azo Clinic.lnk"
