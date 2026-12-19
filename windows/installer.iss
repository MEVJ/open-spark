; Builds the Windows installer with Inno Setup 6. First run
; "flutter build windows --release", then "iscc /DAppVersion=1.0.0 installer.iss".

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
; Keep this ID, so that new versions replace old ones.
AppId={{6B0E4D57-3C0F-4E0B-9B1C-5D2A8C7F41E3}
AppName=Spark Chat
AppVersion={#AppVersion}
AppPublisher=MEVJ
AppPublisherURL=https://github.com/MEVJ/spark-chat
DefaultDirName={autopf}\Spark Chat
DisableProgramGroupPage=yes
; Installs for the current user, so no administrator is needed.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
LicenseFile=..\LICENSE
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\spark_chat.exe
UninstallDisplayName=Spark Chat
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\dist
OutputBaseFilename=spark-chat-setup

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Excludes: "*.lib,*.exp,*.pdb"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Spark Chat"; Filename: "{app}\spark_chat.exe"
Name: "{autodesktop}\Spark Chat"; Filename: "{app}\spark_chat.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\spark_chat.exe"; Description: "{cm:LaunchProgram,Spark Chat}"; Flags: nowait postinstall skipifsilent
