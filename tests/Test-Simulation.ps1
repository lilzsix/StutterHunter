# Prueba de humo: simula un juego a pantalla completa con un tiron y comprueba deteccion, aviso, informe
# y la rotacion de trozos de fotogramas (los trozos viejos se borran solos).
# Uso: powershell -STA -File tests\Test-Simulation.ps1   (muestra una ventana negra ~25 s; no uses el PC mientras corre)
$root = Split-Path -Parent $PSScriptRoot
$tmp  = Join-Path $env:TEMP ('stutterhunter-test-' + [guid]::NewGuid().ToString('N').Substring(0,8))
New-Item -ItemType Directory $tmp | Out-Null
# copia del programa en una carpeta temporal para no ensuciar el repositorio
Copy-Item (Join-Path $root 'StutterHunter.ps1') $tmp
$script = Join-Path $tmp 'StutterHunter.ps1'
$hdr = 'Application,ProcessID,SwapChainAddress,Runtime,SyncInterval,PresentFlags,Dropped,TimeInSeconds,msInPresentAPI,msBetweenPresents'
$chunk1 = Join-Path $tmp 'frames-100001.csv'; $chunk2 = Join-Path $tmp 'frames-100002.csv'
$hdr | Set-Content $chunk1
'{"overlay":true,"stutterMs":40,"sound":false,"ignore":[]}' | Set-Content (Join-Path $tmp 'config.json')   # activa tambien el overlay
Copy-Item "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" (Join-Path $tmp 'TestGame.exe')
$hunter = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',$script,'-Test'
$form = '-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $PSScriptRoot 'FakeGame.ps1'),'-Seconds','26'
$game = Start-Process (Join-Path $tmp 'TestGame.exe') -PassThru -ArgumentList $form
function Open-Chunk($p) { $s = [IO.File]::Open($p,'Append','Write','ReadWrite'); $w = New-Object IO.StreamWriter $s; $w.AutoFlush = $true; $w }
$w = Open-Chunk $chunk1
$i = 0; $t0 = Get-Date; $switched = $false; $spiked = $false
while (((Get-Date)-$t0).TotalSeconds -lt 22) {
  $el = ((Get-Date)-$t0).TotalSeconds
  if (-not $switched -and $el -gt 14) { $w.Close(); $hdr | Set-Content $chunk2; $w = Open-Chunk $chunk2; $switched = $true }   # nuevo trozo, como hace PresentMon cada 5 min
  $ms = 8.5; if (-not $spiked -and $el -gt 17) { $ms = 130.0; $spiked = $true }                                         # el tiron cae en el 2.o trozo
  $i++; $w.WriteLine("TestGame.exe,1,0x0,DXGI,0,0,0,$i.0,0.1,$ms"); Start-Sleep -Milliseconds 20 }
$w.Close(); $game.WaitForExit(20000) | Out-Null; Start-Sleep 6   # el juego se cierra -> informe
Stop-Process -Id $hunter.Id -Force -ErrorAction SilentlyContinue
$log = Get-Content (Get-ChildItem $tmp -Filter 'registro-*.log').FullName -Raw
$ok = [ordered]@{
  'detecta el juego'        = $log -match 'Juego detectado: TestGame'
  'avisa del tiron (2o trozo)' = $log -match 'Tiron de 130 ms'
  'genera el informe'       = [bool](Get-ChildItem $tmp -Filter 'informe-TestGame-*.html')
  'borra trozos viejos'     = -not (Test-Path $chunk1)
  'sin errores internos'    = ($log -notmatch 'error interno|error en informe')
}
$ok.GetEnumerator() | % { '{0,-28} {1}' -f $_.Key, $(if ($_.Value) { 'OK' } else { 'FALLO' }) }
if (-not $env:STUTTERHUNTER_KEEP) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue } else { Write-Host "Archivos en $tmp" }
if ($ok.Values -contains $false) { Write-Host $log; exit 1 }
