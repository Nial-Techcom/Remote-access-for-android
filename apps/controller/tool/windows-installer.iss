; Installateur Windows du Controller (Inno Setup). Variables : /DAppVersion=0.1.3 /DOutName=NIAL-Controller-Windows-v0.1.3
[Setup]
AppId={{6E1A4C52-5D0B-4B8E-9C2A-7A1F3C5D9E21}
AppName=NIAL Controller
AppVersion={#AppVersion}
AppPublisher=NIAL Techcom
DefaultDirName={autopf}\NIAL Controller
DefaultGroupName=NIAL Controller
OutputDir=..\dist-win
OutputBaseFilename={#OutName}
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64compatible
[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{group}\NIAL Controller"; Filename: "{app}\nial_controller.exe"
Name: "{autodesktop}\NIAL Controller"; Filename: "{app}\nial_controller.exe"; Tasks: desktop
[Tasks]
Name: "desktop"; Description: "Icône sur le bureau"
[Run]
Filename: "{app}\nial_controller.exe"; Description: "Lancer NIAL Controller"; Flags: nowait postinstall skipifsilent
