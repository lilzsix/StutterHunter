# Prueba de humo: simula un juego a pantalla completa con un tiron y comprueba deteccion, aviso e informe.
# Uso: powershell -STA -File tests\Test-Simulation.ps1   (muestra una ventana negra ~25 s)
$root = Split-Path -Parent $PSScriptRoot
$tmp  = Join-Path $env:TEMP ('stutterhunter-test-' + [guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory $tmp | Out-Null
# copia del programa en una carpeta temporal para no ensuciar el repositorio
Copy-Item (Join-Path $root 'StutterHunter.ps1') $tmp
$script = Join-Path $tmp 'StutterHunter.ps1'; $csv = Join-Path $tmp 'fake.csv'
'Application,ProcessID,SwapChainAddress,Runtime,SyncInterval,PresentFlags,Dropped,TimeInSeconds,msInPresentAPI,msBetweenPresents' | Set-Content $csv
Copy-Item "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" (Join-Path $tmp 'TestGame.exe')
$hunter = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',$script,'-Csv',$csv
$form = '-NoProfile','-STA','-Command','Add-Type -AssemblyName System.Windows.Forms; $f=New-Object Windows.Forms.Form; $f.FormBorderStyle="None"; $f.WindowState="Maximized"; $f.TopMost=$true; $f.BackColor="Black"; $f.Add_Shown({$f.Activate()}); $x=New-Object Windows.Forms.Timer; $x.Interval=22000; $x.Add_Tick({$f.Close()}); $x.Start(); [Windows.Forms.Application]::Run($f)'
$game = Start-Process (Join-Path $tmp 'TestGame.exe') -PassThru -ArgumentList $form
$fs = [IO.File]::Open($csv,'Append','Write','ReadWrite'); $w = New-Object IO.StreamWriter $fs; $w.AutoFlush = $true
$i = 0; $spike = (Get-Date).AddSeconds(12); $done = $false; $end = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $end) { $i++; $ms = 8.5; if (-not $done -and (Get-Date) -gt $spike) { $ms = 130.0; $done = $true }
  $w.WriteLine("TestGame.exe,1,0x0,DXGI,0,0,0,$i.0,0.1,$ms"); Start-Sleep -Milliseconds 20 }
$w.Close(); $game.WaitForExit(15000) | Out-Null; Start-Sleep 6   # el juego se cierra -> informe
Stop-Process -Id $hunter.Id -Force -ErrorAction SilentlyContinue
$log = Get-Content (Get-ChildItem $tmp -Filter 'registro-*.log').FullName -Raw
$ok = @{
  'detecta el juego'  = $log -match 'Juego detectado: TestGame'
  'avisa del tiron'   = $log -match 'Tiron de 130 ms'
  'genera el informe' = [bool](Get-ChildItem $tmp -Filter 'informe-TestGame-*.html')
}
$ok.GetEnumerator() | % { '{0,-20} {1}' -f $_.Key, $(if ($_.Value) { 'OK' } else { 'FALLO' }) }
if (-not $env:STUTTERHUNTER_KEEP) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "Archivos en $tmp" }
if ($ok.Values -contains $false) { Write-Host $log; exit 1 }
