# Instala StutterHunter para el usuario actual (no necesita administrador).
#   powershell -ExecutionPolicy Bypass -File Install.ps1            -> instala y crea acceso directo en el menu Inicio
#   powershell -ExecutionPolicy Bypass -File Install.ps1 -Uninstall -> lo quita (conserva tus informes si usas -KeepData)
param(
  [string]$Target = (Join-Path $env:LOCALAPPDATA 'StutterHunter'),
  [string]$StartMenu = [Environment]::GetFolderPath('Programs'),
  [switch]$Uninstall,
  [switch]$KeepData
)
$lnk = Join-Path $StartMenu 'StutterHunter.lnk'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

if ($Uninstall) {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ? { $_.CommandLine -match 'StutterHunter\.ps1' } | % { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Remove-Item $lnk -Force -ErrorAction SilentlyContinue
  Remove-ItemProperty $runKey -Name StutterHunter -ErrorAction SilentlyContinue
  if (Test-Path $Target) {
    if ($KeepData) { Get-ChildItem $Target -File | ? { $_.Name -in 'StutterHunter.ps1','Iniciar StutterHunter.bat','PresentMon.exe','grabar.cmd','grabar.template.cmd','Parar-Grabacion.ps1' } | Remove-Item -Force }
    else { Remove-Item $Target -Recurse -Force }
  }
  Write-Host 'StutterHunter desinstalado.'; return
}

New-Item -ItemType Directory -Force $Target | Out-Null
foreach ($f in 'StutterHunter.ps1','grabar.template.cmd','Parar-Grabacion.ps1','Iniciar StutterHunter.bat','LICENSE','README.md') {
  $src = Join-Path $PSScriptRoot $f
  if (Test-Path $src) { Copy-Item $src $Target -Force }
}
$ws = New-Object -ComObject WScript.Shell
$s = $ws.CreateShortcut($lnk)
$s.TargetPath = 'powershell.exe'
$s.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$Target\StutterHunter.ps1`""
$s.WorkingDirectory = $Target
$s.IconLocation = "$env:WINDIR\System32\shell32.dll,44"
$s.Description = 'StutterHunter - detecta tirones en juegos'
$s.Save()
Write-Host "Instalado en $Target"
Write-Host "Acceso directo: $lnk  (busca 'StutterHunter' en el menu Inicio)"
