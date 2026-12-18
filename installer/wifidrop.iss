; Instalador de WiFiDrop para Windows (Inno Setup 6)
#ifndef MyAppVersion
  #define MyAppVersion "0.0.0"
#endif

[Setup]
AppId={{8C1F5E2A-6B3D-4F8E-9A7C-2D5B1E4F6A90}
AppName=WiFiDrop
AppVersion={#MyAppVersion}
AppVerName=WiFiDrop {#MyAppVersion}
AppPublisher=victortandil
DefaultDirName={autopf}\WiFiDrop
DefaultGroupName=WiFiDrop
DisableProgramGroupPage=yes
OutputDir=..\dist
OutputBaseFilename=WiFiDrop-instalador
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Se necesita administrador para crear la regla del Firewall
PrivilegesRequired=admin
WizardStyle=modern
UninstallDisplayIcon={app}\wifidrop.exe
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayName=WiFiDrop
CloseApplications=yes

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

; La carpeta de la app queda con permiso de modificación para los usuarios: así las siguientes
; actualizaciones se hacen sin el cartel de administrador (y pueden ser desatendidas).
[Dirs]
Name: "{app}"; Permissions: users-modify

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\WiFiDrop"; Filename: "{app}\wifidrop.exe"
Name: "{autodesktop}\WiFiDrop"; Filename: "{app}\wifidrop.exe"; Tasks: desktopicon
; Menú "Enviar a" del Explorador (admite varios archivos a la vez)
Name: "{usersendto}\WiFiDrop"; Filename: "{app}\wifidrop.exe"

[Registry]
; Clic derecho -> "Enviar con WiFiDrop" en archivos y carpetas
; (en Windows 11 aparece dentro de "Mostrar más opciones")
Root: HKA; Subkey: "Software\Classes\*\shell\WiFiDrop"; ValueType: string; ValueName: ""; ValueData: "Enviar con WiFiDrop"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\*\shell\WiFiDrop"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\wifidrop.exe"
Root: HKA; Subkey: "Software\Classes\*\shell\WiFiDrop\command"; ValueType: string; ValueName: ""; ValueData: """{app}\wifidrop.exe"" ""%1"""
Root: HKA; Subkey: "Software\Classes\Directory\shell\WiFiDrop"; ValueType: string; ValueName: ""; ValueData: "Enviar con WiFiDrop"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Directory\shell\WiFiDrop"; ValueType: string; ValueName: "Icon"; ValueData: "{app}\wifidrop.exe"
Root: HKA; Subkey: "Software\Classes\Directory\shell\WiFiDrop\command"; ValueType: string; ValueName: ""; ValueData: """{app}\wifidrop.exe"" ""%1"""

[Run]
; Permitir que otros dispositivos de la red lleguen a WiFiDrop (descubrimiento UDP + transferencias TCP).
; Incluye el perfil "público" porque Windows suele marcar así las redes WiFi de casa.
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""WiFiDrop"""; Flags: runhidden waituntilterminated
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""WiFiDrop"" dir=in action=allow program=""{app}\wifidrop.exe"" enable=yes profile=any"; Flags: runhidden waituntilterminated
Filename: "{app}\wifidrop.exe"; Description: "{cm:LaunchProgram,WiFiDrop}"; Flags: nowait postinstall skipifsilent
; En la actualización automática, la app se vuelve a abrir sola (la reabre la copia que pidió actualizar)

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""WiFiDrop"""; Flags: runhidden; RunOnceId: "BorrarReglaFirewall"
