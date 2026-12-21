[Setup]
AppId={{5FC04EB2-3D6F-4C9F-985C-DFCA5A22B211}
AppName=FlowDrop
AppVersion=0.5.2
DefaultDirName={localappdata}\Programs\FlowDrop
DefaultGroupName=FlowDrop
OutputDir=..\dist
OutputBaseFilename=FlowDrop-Setup-Windows-x64
SetupIconFile=..\buildapp\windows\runner\resources\app_icon.ico
Compression=lzma2/ultra64
SolidCompression=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\flowdrop.exe
[Files]
Source: "..\buildapp\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Icons]
Name: "{group}\FlowDrop"; Filename: "{app}\flowdrop.exe"
Name: "{userdesktop}\FlowDrop"; Filename: "{app}\flowdrop.exe"; Tasks: desktopicon
[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
[Run]
Filename: "{app}\flowdrop.exe"; Description: "Launch FlowDrop"; Flags: nowait postinstall skipifsilent
