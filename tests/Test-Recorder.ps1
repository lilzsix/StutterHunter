# Prueba del grabador (grabar.template.cmd) con un "PresentMon" falso, sin administrador:
#  1) si PresentMon falla siempre, el bucle se detiene solo tras 3 fallos (sin crear archivos sin fin)
#  2) si funciona, graba trozos frames-N.csv y sigue hasta que se corta
$root = Split-Path -Parent $PSScriptRoot
$tpl = Get-Content (Join-Path $root 'grabar.template.cmd') -Raw
$tmp = Join-Path $env:TEMP ('sh-recorder-' + [guid]::NewGuid().ToString('N').Substring(0,8)); New-Item -ItemType Directory $tmp | Out-Null
function New-Fake($name, $code, $exit) {
  Add-Type -OutputType ConsoleApplication -OutputAssembly (Join-Path $tmp $name) -TypeDefinition "using System;using System.Threading;public class P{public static int Main(string[] a){Console.WriteLine(`"Application,ProcessID`");Thread.Sleep($code);return $exit;}}"
}
function Run-Recorder($label) {
  $cmd = Join-Path $tmp 'grabar.cmd'
  $tpl.Replace('__DIR__',$tmp).Replace('__EXCLUDES__','--exclude x.exe').Replace('__SECONDS__','1') | Set-Content $cmd -Encoding ASCII
  Get-ChildItem $tmp -Filter 'frames-*.csv' | Remove-Item -Force
  $p = Start-Process cmd -ArgumentList '/c',"`"$cmd`"" -WindowStyle Hidden -PassThru
  $done = $p.WaitForExit(14000)
  if (-not $done) { Stop-Process -Id $p.Id -Force; Get-CimInstance Win32_Process -Filter "Name='PresentMon.exe'" | ? { $_.ExecutablePath -like ("$tmp" + '*') } | % { Stop-Process -Id $_.ProcessId -Force } }
  [pscustomobject]@{ Terminado = $done; Archivos = @(Get-ChildItem $tmp -Filter 'frames-*.csv').Count }
}
New-Fake 'PresentMon.exe' 100 6                      # siempre falla (codigo 6, como PresentMon sin sesion)
$a = Run-Recorder 'falla'
New-Fake 'PresentMon.exe' 1200 0                     # funciona: dura 1,2 s y sale bien
$b = Run-Recorder 'funciona'
# 3) parar: con stop.flag + Parar-Grabacion.ps1 el grabador termina y el PresentMon de la carpeta se cierra
New-Fake 'PresentMon.exe' 60000 0                    # PresentMon "largo" (60 s)
$cmd3 = Join-Path $tmp 'grabar.cmd'
$tpl.Replace('__DIR__',$tmp).Replace('__EXCLUDES__','--exclude x.exe').Replace('__SECONDS__','60') | Set-Content $cmd3 -Encoding ASCII
$p3 = Start-Process cmd -ArgumentList '/c',"`"$cmd3`"" -WindowStyle Hidden -PassThru
Start-Sleep 3
$vivoAntes = @(Get-CimInstance Win32_Process -Filter "Name='PresentMon.exe'" | ? { $_.ExecutablePath -like ("$tmp" + '*') }).Count
New-Item (Join-Path $tmp 'stop.flag') -ItemType File -Force | Out-Null
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Parar-Grabacion.ps1') -Dir $tmp
$fin3 = $p3.WaitForExit(10000)
$vivoDespues = @(Get-CimInstance Win32_Process -Filter "Name='PresentMon.exe'" | ? { $_.ExecutablePath -like ("$tmp" + '*') }).Count
if (-not $fin3) { Stop-Process -Id $p3.Id -Force }
$ok = [ordered]@{
  'si falla, se detiene solo'          = $a.Terminado -and $a.Archivos -le 4
  'si funciona, graba varios trozos'   = (-not $b.Terminado) -and $b.Archivos -ge 3
  'parar: cierra PresentMon y el bucle' = ($vivoAntes -eq 1) -and $fin3 -and ($vivoDespues -eq 0)
}
$ok.GetEnumerator() | % { '{0,-36} {1}' -f $_.Key, $(if ($_.Value) { 'OK' } else { 'FALLO' }) }
"(falla: terminado=$($a.Terminado) archivos=$($a.Archivos); funciona: archivos=$($b.Archivos))"
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($ok.Values -contains $false) { exit 1 }
