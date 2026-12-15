# Para la grabacion de fotogramas de StutterHunter: cierra el PresentMon de la carpeta indicada.
# StutterHunter lo lanza con permisos de administrador (aviso de Windows) porque PresentMon corre elevado.
param([Parameter(Mandatory)][string]$Dir)
$Dir = $Dir.TrimEnd('\')
Get-CimInstance Win32_Process -Filter "Name='PresentMon.exe'" |
  ? { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($Dir + '\', [StringComparison]::OrdinalIgnoreCase) } |
  % { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
