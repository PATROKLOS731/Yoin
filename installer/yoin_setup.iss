#define MyAppName "Yoin"
#define MyAppVersion "1.2.0"
#define MyAppPublisher "Harsh Khadke"
#define MyAppURL "https://github.com/PATROKLOS731/Yoin"
#define MyAppExeName "yoin.exe"

[Setup]
AppId={{7B6E3E4A-2D92-4F55-9A91-7C39A490C801}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=..\release\v{#MyAppVersion}
OutputBaseFilename=Yoin-v{#MyAppVersion}-Setup-x64
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
ChangesAssociations=yes
CloseApplications=yes
AppMutex=Local\YoinSingleInstanceMutex_v1

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "associateaudio"; Description: "Associate audio files (.mp3, .flac, .wav, .m4a, .aac, .ogg, .opus) with Yoin"; GroupDescription: "File Associations"

[Files]
Source: "..\release\v{#MyAppVersion}\windows-x64\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; Always register under Open With -> Applications
Root: HKA; Subkey: "Software\Classes\Applications\{#MyAppExeName}\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Flags: uninsdeletekey

; Optional default audio file associations
Root: HKA; Subkey: "Software\Classes\Yoin.AudioFile"; ValueType: string; ValueName: ""; ValueData: "Yoin Audio Track"; Flags: uninsdeletekey; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\Yoin.AudioFile\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\Yoin.AudioFile\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.mp3"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.mp3\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.flac"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.flac\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.wav"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.wav\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.m4a"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.m4a\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.aac"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.aac\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.ogg"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.ogg\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

Root: HKA; Subkey: "Software\Classes\.opus"; ValueType: string; ValueName: ""; ValueData: "Yoin.AudioFile"; Flags: uninsdeletevalue; Tasks: associateaudio
Root: HKA; Subkey: "Software\Classes\.opus\OpenWithProgids"; ValueType: string; ValueName: "Yoin.AudioFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: associateaudio

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent