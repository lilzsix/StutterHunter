# StutterHunter - detects stutter in whatever game you launch and tells you the likely cause.
# Tray icon. Right click: record frames (asks for admin), ignore a program, open log, exit.
# MIT License. Frame capture uses Intel's PresentMon (downloaded on demand, never bundled).
param([string]$Csv = '', [switch]$Test)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:Version = '0.6.3'
$updBase = 'https://raw.githubusercontent.com/lilzsix/StutterHunter/main/'
$cfgPath = Join-Path $dir 'config.json'
$logPath = Join-Path $dir ('registro-' + (Get-Date -f 'yyyy-MM-dd') + '.log')
# una sola copia a la vez (se omite en modo prueba)
if (-not $Csv -and -not $Test) {
  $mutex = New-Object Threading.Mutex($false,'Local\StutterHunter')
  $got = $false; try { $got = $mutex.WaitOne(8000) } catch [Threading.AbandonedMutexException] { $got = $true }
  if (-not $got) { exit }
}
# Los fotogramas se graban en trozos de 5 min (frames-N.csv); los trozos ya leidos se borran solos,
# asi el espacio en disco nunca crece. Con -Csv se lee un unico archivo (pruebas).
$chunks = -not $Csv
$curCsv = ''
$inv = [Globalization.CultureInfo]::InvariantCulture
$cfg = if (Test-Path $cfgPath) { Get-Content $cfgPath -Raw | ConvertFrom-Json } else { [pscustomobject]@{ ignore = @() } }
if (-not $cfg.PSObject.Properties['ignore']) { $cfg | Add-Member -NotePropertyName ignore -NotePropertyValue @() }
# ajustes (editables en config.json): stutterMs = ms minimos para considerar tiron; sound = sonido al avisar
if (-not $cfg.PSObject.Properties['stutterMs']) { $cfg | Add-Member -NotePropertyName stutterMs -NotePropertyValue 40 }
if (-not $cfg.PSObject.Properties['sound']) { $cfg | Add-Member -NotePropertyName sound -NotePropertyValue $false }
if (-not $cfg.PSObject.Properties['autoUpdate']) { $cfg | Add-Member -NotePropertyName autoUpdate -NotePropertyValue $true }
if (-not $cfg.PSObject.Properties['overlay']) { $cfg | Add-Member -NotePropertyName overlay -NotePropertyValue $false }

# Si se lanza oculto (Start-Process -WindowStyle Hidden), Windows esconde tambien la primera ventana que se abra.
# Se "gasta" esa primera llamada sobre la consola, sin cambiar si se ve o no.
Add-Type 'using System;using System.Runtime.InteropServices;public class WinFix{[DllImport("kernel32.dll")]public static extern IntPtr GetConsoleWindow();[DllImport("user32.dll")]public static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll")]public static extern bool ShowWindow(IntPtr h,int c);}'
$con = [WinFix]::GetConsoleWindow()
if ($con -ne [IntPtr]::Zero) { [void][WinFix]::ShowWindow($con, $(if ([WinFix]::IsWindowVisible($con)) { 5 } else { 0 })) }

# ---- deteccion automatica del juego: el programa en primer plano que dibuja fotogramas o esta a pantalla completa ----
Add-Type @"
using System;using System.Runtime.InteropServices;
public class FG{
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")]public static extern bool GetWindowRect(IntPtr h,out RECT r);
 [DllImport("user32.dll")]public static extern int GetWindowLong(IntPtr h,int i);
 [DllImport("user32.dll")]public static extern int SetWindowLong(IntPtr h,int i,int v);
 [StructLayout(LayoutKind.Sequential)]public struct RECT{public int L,T,R,B;}
}
"@
$blocked = @('dwm','explorer','opera','chrome','msedge','firefox','brave','discord','claude','steamwebhelper','steam','epicgameslauncher','eadesktop','ealauncher','battle.net','wallpaper32','wallpaper64','msiafterburner','rtss','notepad','powershell','windowsterminal','cmd','code','notion','spotify','obs64','applicationframehost','searchhost','startmenuexperiencehost','shellexperiencehost','textinputhost','lghub','vlc','riotclientservices','riotclientux','taskmgr','mmc','systemsettings','snippingtool','photos','microsoft.media.player')
$curGame = ''; $lastSeen = @{}
function IsBlocked($n) { ($blocked + @($cfg.ignore) | % { $_ -replace '\.exe$','' }) -contains ($n -replace '\.exe$','').ToLower() }
function DetectGame {
  $h = [FG]::GetForegroundWindow(); $fgPid = [uint32]0; [void][FG]::GetWindowThreadProcessId($h,[ref]$fgPid)
  $name = ''
  try { $name = (Get-Process -Id $fgPid -ErrorAction Stop).ProcessName } catch {}
  $new = ''
  if ($name -and -not (IsBlocked $name)) {
    $drawing = $lastSeen.ContainsKey("$name.exe".ToLower()) -and (((Get-Date)-$lastSeen["$name.exe".ToLower()]).TotalSeconds -lt 8)
    $r = New-Object FG+RECT; [void][FG]::GetWindowRect($h,[ref]$r)
    $b = [Windows.Forms.Screen]::FromHandle($h).Bounds
    $full = ($r.L -le $b.Left+1 -and $r.T -le $b.Top+1 -and $r.R -ge $b.Right-1 -and $r.B -ge $b.Bottom-1)
    if ($drawing -or $full) { $new = $name }
  }
  if ($new -and $new -ne $script:curGame) { Log "Juego detectado: $new"; $script:frames.Clear(); $script:hist.Clear(); StartSession $new }
  if (-not $new -and $script:curGame -and $name -and (IsBlocked $name)) { return }   # alt-tab a una app: mantiene el juego
  $script:curGame = if ($new) { $new } else { $script:curGame }
}
function Save-Cfg { $cfg | ConvertTo-Json | Set-Content $cfgPath -Encoding UTF8 }
function Log($m) { ('{0} {1}' -f (Get-Date -f 'HH:mm:ss'), $m) | Add-Content $logPath -Encoding UTF8 }

# ---------- estado ----------
$tick = 0; $pos = 0L; $rest = ''; $iMs = 9
$frames = New-Object 'System.Collections.Generic.List[double]'
$hist = New-Object 'System.Collections.Generic.List[hashtable]'   # ultimas muestras (para ver picos recientes)
$totalFrames = 0; $stutters = 0; $lastAlert = [datetime]::MinValue; $pending = @()
$gpuCache = @{ util=0; clk=0; temp=0; thr=0; vram=0 }
$pings = @{ internet = (New-Object Net.NetworkInformation.Ping); router = (New-Object Net.NetworkInformation.Ping) }
$gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | sort RouteMetric | select -First 1).NextHop
$pingTasks = @{}; $pingMs = @{ internet = 0; router = 0 }; $pingLoss = @{ internet = 0; router = 0 }
$gameRunning = $false
$hasNvidia = [bool](Get-Command nvidia-smi -ErrorAction SilentlyContinue)

# ---------- sesion de juego (para el informe) ----------
$sGame = ''; $sStart = $null
$sFrames = New-Object 'System.Collections.Generic.List[double]'
$sEvents = New-Object 'System.Collections.Generic.List[object]'
$sCauses = @{}
$histPath = Join-Path $dir 'historial.csv'
function StartSession($g) { EndSession; $script:sGame = $g; $script:sStart = Get-Date; $script:sFrames.Clear(); $script:sEvents.Clear(); $script:sCauses = @{} }
# Borra los trozos de fotogramas ya leidos. El mas reciente se conserva mientras PresentMon siga grabando.
function CleanChunks {
  if (-not $script:chunks) { return }
  $files = @(Get-ChildItem $dir -Filter 'frames-*.csv' -ErrorAction SilentlyContinue | sort LastWriteTime -Descending)
  $skip = if (Get-Process PresentMon -ErrorAction SilentlyContinue) { 1 } else { 0 }
  foreach ($f in ($files | select -Skip $skip)) { try { Remove-Item $f.FullName -Force -ErrorAction Stop } catch {} }
}
function EndSession {
  if (-not $script:sGame) { return }
  $g = $script:sGame; $script:sGame = ''
  CleanChunks
  if ($script:sFrames.Count -lt 300 -and $script:sEvents.Count -eq 0) { return }
  try { $p = Write-Report $g; Log "Informe guardado: $p"; $script:lastReport = $p
    $tray.ShowBalloonTip(5000,'StutterHunter',"Informe de $g listo. Clic derecho > Ver ultimo informe.",'Info') } catch { Log "error en informe: $_" }
}
function Write-Report($g) {
  $f = @($sFrames); $n = $f.Count; $mins = [Math]::Round(((Get-Date)-$sStart).TotalMinutes,1)
  $avgFps = 0; $low1 = 0; $worst = 0
  if ($n -gt 0) { $avgFps = [Math]::Round(1000/(($f | Measure-Object -Average).Average),1)
    $sorted = $f | Sort-Object -Descending; $worst = [Math]::Round($sorted[0],0)
    $k = [Math]::Max(1,[int]($n*0.01)); $low1 = [Math]::Round(1000/(($sorted | Select -First $k | Measure-Object -Average).Average),1) }
  $stamp = Get-Date -f 'yyyy-MM-dd HH:mm'
  if (-not (Test-Path $histPath)) { 'fecha,juego,fps_medios,low1,peor_ms,tirones,minutos' | Set-Content $histPath -Encoding UTF8 }
  $prev = @(Import-Csv $histPath | ? { $_.juego -eq $g } | select -Last 5)
  "$stamp,$g,$avgFps,$low1,$worst,$($sEvents.Count),$mins" | Add-Content $histPath -Encoding UTF8
  # grafica: maximo por tramo, hasta 600 puntos
  $pts = ''; if ($n -gt 1) { $step = [Math]::Max(1,[int][Math]::Ceiling($n/600.0)); $i = 0
    for ($s = 0; $s -lt $n; $s += $step) { $m = ($f[$s..([Math]::Min($s+$step-1,$n-1))] | Measure-Object -Maximum).Maximum
      $x = [Math]::Round(10+780*$s/$n,1); $y = [Math]::Round(190-170*[Math]::Min($m,100)/100,1); $pts += "$x,$y " } }
  $rowsPrev = ($prev | % { "<tr><td>$($_.fecha)</td><td>$($_.fps_medios)</td><td>$($_.low1)</td><td>$($_.tirones)</td></tr>" }) -join ''
  $ev = ($sEvents | select -Last 100 | % { "<tr><td>$($_.t.ToString('HH:mm:ss'))</td><td>$([int]$_.ms) ms</td><td>$([Net.WebUtility]::HtmlEncode($_.causa))</td></tr>" }) -join ''
  $ca = ($sCauses.GetEnumerator() | sort Value -Desc | select -First 8 | % { "<tr><td>$([Net.WebUtility]::HtmlEncode($_.Key))</td><td>$($_.Value)</td><td>$([Net.WebUtility]::HtmlEncode([string]$script:fixMap[$_.Key]))</td></tr>" }) -join ''
  $html = @"
<!doctype html><meta charset="utf-8"><title>StutterHunter - $g</title>
<style>body{font-family:Segoe UI,sans-serif;background:#12151c;color:#e6e9ef;max-width:860px;margin:30px auto;padding:0 16px}h1{margin-bottom:0}.s{display:flex;gap:12px;margin:18px 0}.c{background:#1c212c;border-radius:10px;padding:12px 18px;flex:1}.c b{font-size:26px;display:block}table{width:100%;border-collapse:collapse;margin:8px 0 22px}td,th{padding:6px 8px;border-bottom:1px solid #2a3040;text-align:left}svg{background:#1c212c;border-radius:10px;width:100%}</style>
<h1>$g</h1><div>$stamp &middot; $mins min &middot; $n fotogramas</div>
<div class="s"><div class="c"><b>$avgFps</b>FPS medios</div><div class="c"><b>$low1</b>1% low</div><div class="c"><b>$worst ms</b>peor fotograma</div><div class="c"><b>$($sEvents.Count)</b>tirones</div></div>
<h3>Frametime (ms, maximo por tramo; linea roja = 50 ms)</h3>
<svg viewBox="0 0 800 200"><line x1="10" x2="790" y1="105" y2="105" stroke="#e5484d" stroke-dasharray="4"/><polyline fill="none" stroke="#4fb3ff" stroke-width="1.2" points="$pts"/></svg>
<h3>Causas mas frecuentes y que hacer</h3><table><tr><th>Causa</th><th>Veces</th><th>Solucion</th></tr>$ca</table>
<h3>Tirones</h3><table><tr><th>Hora</th><th>Duracion</th><th>Causa probable</th></tr>$ev</table>
<h3>Ultimas sesiones de este juego</h3><table><tr><th>Fecha</th><th>FPS medios</th><th>1% low</th><th>Tirones</th></tr>$rowsPrev</table>
"@
  $out = Join-Path $dir ("informe-{0}-{1}.html" -f ($g -replace '[^\w\-]','_'), (Get-Date -f 'yyyyMMdd-HHmm'))
  $html | Set-Content $out -Encoding UTF8; $out
}
$lastReport = ''

function PingStart($k,$addr) { if ($addr -and (-not $pingTasks[$k])) { $pingTasks[$k] = $pings[$k].SendPingAsync($addr,800) } }
function PingRead($k) {
  $t = $pingTasks[$k]; if (-not $t -or -not $t.IsCompleted) { return }
  $pingTasks[$k] = $null
  if ($t.IsFaulted -or $t.IsCanceled -or $t.Result.Status -ne 'Success') { Log "(ping $k fallo: $(if ($t.IsFaulted) { $t.Exception.GetBaseException().Message } elseif ($t.IsCanceled) { 'cancelado' } else { $t.Result.Status }))"; $pingMs[$k] = 800; $pingLoss[$k] = [Math]::Min(100,$pingLoss[$k]+34) }
  else { $pingMs[$k] = [int]$t.Result.RoundtripTime; $pingLoss[$k] = [Math]::Max(0,$pingLoss[$k]-34) }
}

# Las consultas a Windows (WMI) tardan ~1,5 s en total: se hacen en un hilo aparte para no bloquear nunca
# el icono, el menu ni el overlay. El hilo principal solo recoge la ultima muestra.
$shared = [hashtable]::Synchronized(@{ game = ''; snap = $null; stop = $false; nvidia = $hasNvidia })
$sampler = [powershell]::Create(); $samplerRs = [runspacefactory]::CreateRunspace(); $samplerRs.ApartmentState = 'MTA'; $samplerRs.Open()
$sampler.Runspace = $samplerRs
[void]$sampler.AddScript({
  param($sh)
  $gpu = @{ util=0; clk=0; temp=0; thr=0; vram=0 }; $n = 0
  while (-not $sh.stop) {
    try {
      $n++; $game = $sh.game
      $cores = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor
      $tot = $cores | ? Name -eq '_Total'
      $maxCore = ($cores | ? Name -ne '_Total' | measure PercentProcessorTime -Maximum).Maximum
      $perf = 100; try { $perf = (Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'").PercentProcessorPerformance } catch {}
      $os = Get-CimInstance Win32_OperatingSystem
      $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
      $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
      $procs = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process
      $gp = if ($game) { $procs | ? { $_.Name -like "$game*" } | select -First 1 } else { $null }
      $o = $procs | ? { $_.Name -notin '_Total','Idle' -and $_.Name -notlike 'WmiPrvSE*' -and $_.Name -notlike 'powershell*' -and ((-not $game) -or $_.Name -notlike "$game*") } | sort PercentProcessorTime -Desc | select -First 1
      if ($n % 2 -eq 0 -and $sh.nvidia) {
        $g = (& nvidia-smi --query-gpu=utilization.gpu,clocks.gr,temperature.gpu,clocks_throttle_reasons.active,memory.used,memory.total --format=csv,noheader,nounits 2>$null) -replace ' ',''
        $c = $g -split ','
        if ($c.Count -ge 6) { $gpu.util=[int]$c[0]; $gpu.clk=[int]$c[1]; $gpu.temp=[int]$c[2]
          $gpu.thr=[Convert]::ToInt32($c[3].Replace('0x',''),16); $gpu.vram=[int](100*[double]$c[4]/[double]$c[5]) }
      } elseif ($n % 2 -eq 0) {
        # AMD / Intel: solo uso de GPU, via contadores de Windows (sin temperatura ni VRAM)
        try { $e = Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop | ? Name -like '*engtype_3D*'
          $gpu.util = [int][Math]::Min(100,($e | measure UtilizationPercentage -Sum).Sum) } catch {}
      }
      $sh.snap = @{ stamp=[datetime]::Now.Ticks; forGame=$game; gameRunning=[bool]$gp
        cpu=$tot.PercentProcessorTime; core=$maxCore; perf=$perf; dpc=$tot.PercentDPCTime; intr=$tot.PercentInterruptTime
        ram=[int]($os.FreePhysicalMemory/1024); pages=$mem.PagesPersec; diskQ=$disk.CurrentDiskQueueLength
        gpu=$gpu.util; gpuClk=$gpu.clk; temp=$gpu.temp; thr=$gpu.thr; vram=$gpu.vram
        top=$o.Name; topCpu=($o.PercentProcessorTime/[Environment]::ProcessorCount); gameCpu=$gp.PercentProcessorTime }
    } catch { }
    Start-Sleep -Milliseconds 400
  }
}).AddArgument($shared)
$samplerHandle = $sampler.BeginInvoke()
$lastStamp = 0L

# Recoge la ultima muestra del hilo de fondo (instantaneo) y le anade el ping.
function Sample {
  $script:shared.game = $script:curGame -replace '\.exe$',''
  if ($script:tick % 3 -eq 0) { PingStart 'internet' '1.1.1.1'; PingStart 'router' $gw }
  PingRead 'internet'; PingRead 'router'
  $s = $shared.snap
  if (-not $s -or $s.stamp -eq $script:lastStamp) { return }
  $script:lastStamp = $s.stamp
  $snap = $s.Clone()
  $snap.ping = $pingMs.internet; $snap.rping = $pingMs.router; $snap.loss = $pingLoss.internet; $snap.rloss = $pingLoss.router
  if ($snap.forGame -and ($snap.forGame -eq ($script:curGame -replace '\.exe$',''))) {
    $script:gameRunning = $snap.gameRunning
    if (-not $snap.gameRunning) { Log "Juego cerrado: $($script:curGame)"; EndSession; $script:curGame = ''; $script:frames.Clear() }
  } elseif (-not $script:curGame) { $script:gameRunning = $false }
  $hist.Add($snap); if ($hist.Count -gt 3) { $hist.RemoveAt(0) }
}

# peor valor de las ultimas muestras
function Peak($k) { ($hist | % { $_[$k] } | measure -Maximum).Maximum }
function Low($k)  { ($hist | % { $_[$k] } | measure -Minimum).Minimum }

# Cada causa lleva su solucion. $script:fixMap[causa corta] = que hacer (para el informe).
$script:fixMap = @{}; $script:lastFix = ''; $script:seen = @{}
function Causas {
  if ($hist.Count -eq 0) { return 'sin datos del PC' }
  $c = @(); $fx = @(); $last = $hist[$hist.Count-1]
  $add = {
    param($id, $txt, $fix)
    if ($id) { $script:seen[$id] = @{ text=$txt; fix=$fix } }
    $script:c += $txt; if ($fix) { $script:fx += $fix }
    $k = ($txt -replace '\s*\(.*$','').Trim(); if ($k -and $fix) { $script:fixMap[$k] = $fix }
  }
  $script:c = @(); $script:fx = @()
  if ((Low 'ram') -lt 1500) { & $add 'ram' "poca RAM libre ($(Low 'ram') MB)" 'Cierra navegador, Discord, Spotify y otros programas antes de jugar. Si pasa siempre, necesitas mas RAM.' }
  if ((Peak 'pages') -ge 1500 -and (Low 'ram') -lt 4000) { & $add 'pages' "Windows usando el disco como RAM ($(Peak 'pages') paginas/s)" 'Libera RAM cerrando programas y deja el archivo de paginacion en automatico y en el SSD (Configuracion > Sistema > Acerca de > Config. avanzada > Rendimiento).' }
  if ((Peak 'diskQ') -ge 4) { & $add 'disk' "disco saturado (cola $(Peak 'diskQ'))" 'Instala el juego en el SSD NVMe, pausa descargas, OneDrive y escaneos del antivirus mientras juegas.' }
  if ((Peak 'dpc') -ge 5 -or (Peak 'intr') -ge 5) { & $add 'dpc' "latencia de drivers alta (DPC $(Peak 'dpc')%, interrupciones $(Peak 'intr')%)" 'Actualiza los drivers de red, audio y chipset; desactiva el Bluetooth/Wi-Fi que no uses; para ver que driver es, usa LatencyMon.' }
  if ((Peak 'temp') -ge 83) { & $add 'temp' "GPU muy caliente ($(Peak 'temp') C)" 'Limpia el polvo, mejora la ventilacion de la caja, sube la curva del ventilador de la GPU (MSI Afterburner) o limita los FPS.' }
  $thr = [int](Peak 'thr'); if ($thr -band 0xE8) { & $add 'thr' 'la GPU se frena por temperatura o energia' 'Revisa temperaturas y la fuente de alimentacion; pon el plan de energia en Alto rendimiento y en el panel NVIDIA "Preferir maximo rendimiento".' }
  if ((Peak 'vram') -ge 95) { & $add 'vram' "VRAM casi llena ($(Peak 'vram')%): baja texturas" 'Baja la calidad de texturas un nivel, reduce la resolucion o cierra programas que usan la GPU (Chrome, OBS).' }
  if ((Peak 'gpu') -ge 97) { & $add 'gpu' "GPU al limite ($(Peak 'gpu')%): baja graficos o resolucion" 'Baja sombras, efectos y reflejos; activa DLSS/FSR si el juego lo tiene; limita los FPS unos 3 por debajo de los Hz del monitor.' }
  if ((Peak 'cpu') -ge 90) { & $add 'cpu' "CPU al limite ($(Peak 'cpu')%)" 'Cierra programas en segundo plano y baja los ajustes que dependen de la CPU (distancia de vision, poblacion, sombras, fisicas).' }
  elseif ((Peak 'core') -ge 92) { & $add 'core' "un nucleo de CPU saturado ($(Peak 'core')%): el juego esta limitado por un solo hilo" 'Baja ajustes que cargan la CPU (distancia de dibujado, poblacion, fisicas, sombras); cerrar otros programas ayuda poco: es limite del propio juego.' }
  if ((Low 'perf') -lt 60 -and (Peak 'cpu') -ge 40) { & $add 'perf' "la CPU baja su frecuencia ($(Low 'perf')% del reloj base): ahorro de energia o calor" 'Pon el plan de energia en Alto rendimiento (o Maximo) y revisa la refrigeracion de la CPU.' }
  if ((Peak 'topCpu') -ge 15 -and $last.top -and $last.top -notlike (($script:curGame -replace '\.exe$','') + '*')) {
    switch -Wildcard ($last.top) {
      'MsMpEng*' { & $add 'av' "el antivirus (Windows Defender) esta escaneando ($([int](Peak 'topCpu'))%)" 'Anade la carpeta del juego a las exclusiones de Defender (Seguridad de Windows > Proteccion contra virus > Exclusiones) y programa los analisis fuera de tus horas de juego.' }
      'TiWorker*' { & $add 'update' "Windows Update esta instalando algo ($([int](Peak 'topCpu'))%)" 'Deja que termine o pausa las actualizaciones (Configuracion > Windows Update > Pausar) mientras juegas.' }
      'TrustedInstaller*' { & $add 'update' "Windows Update esta instalando algo ($([int](Peak 'topCpu'))%)" 'Deja que termine o pausa las actualizaciones (Configuracion > Windows Update > Pausar) mientras juegas.' }
      'SearchIndexer*' { & $add 'search' "el indexado de busqueda de Windows ($([int](Peak 'topCpu'))%)" 'Ya va a terminar solo; si se repite, desactiva el indexado de la unidad del juego (Opciones de indexacion).' }
      default { & $add 'other' "otro programa gasta CPU: $($last.top) ($([int](Peak 'topCpu'))%)" "Cierra $($last.top) antes de jugar (Administrador de tareas > Finalizar tarea) o quitalo del inicio de Windows." }
    }
  }
  if ((Peak 'ping') -ge 150 -or (Peak 'loss') -ge 30) {
    if ((Peak 'rping') -ge 100 -or (Peak 'rloss') -ge 30) { & $add 'router' "mala conexion con tu router (ping $(Peak 'rping') ms): wifi o cable" 'Usa cable de red en vez de Wi-Fi; si es Wi-Fi, usa la banda de 5 GHz y acercate al router; reinicia el router y pausa descargas en otros dispositivos.' }
    else { & $add 'isp' "ping alto a internet ($(Peak 'ping') ms, perdida $(Peak 'loss')%): problema de tu operador o del servidor" 'Prueba otro servidor o region del juego, desactiva VPN y descargas, reinicia el router; si dura, avisa a tu operador.' }
  }
  if ($script:c.Count -eq 0) { & $add 'unknown' 'ninguna causa clara en el PC; probable carga del propio juego (mapa, shaders, fisicas) o del servidor' 'Instala el juego en el SSD, actualiza el driver de la GPU, borra la cache de shaders, verifica los archivos del juego y baja la calidad de sombras/efectos. Si solo pasa al cargar mapa o entrar en partida, es normal.' }
  $script:lastFix = ($script:fx | select -Unique) -join ' | '
  $script:c -join '; '
}

function SystemAlert {
  if (-not $gameRunning -or $hist.Count -eq 0) { return $false }
  ((Peak 'cpu') -ge 97) -or ((Low 'ram') -lt 800) -or ((Peak 'temp') -ge 88) -or ((Peak 'dpc') -ge 10) -or ((Peak 'vram') -ge 98) -or
  ((Peak 'ping') -ge 150) -or ((Peak 'loss') -ge 60) -or ([int](Peak 'thr') -band 0x68) -or ((Peak 'diskQ') -ge 8) -or (((Peak 'pages') -ge 3000) -and ((Low 'ram') -lt 3000))
}

function ReadFrames {
  $path = $Csv
  if ($script:chunks) {
    $files = @(Get-ChildItem $dir -Filter 'frames-*.csv' -ErrorAction SilentlyContinue | sort LastWriteTime -Descending)
    if ($files.Count -eq 0) { return }
    $path = $files[0].FullName
    if ($files.Count -gt 1) { CleanChunks }                                  # los trozos antiguos ya no hacen falta
    if ($path -ne $script:curCsv) { if ($script:curCsv) { $script:pos = -1 }; $script:curCsv = $path; $script:rest = '' }   # trozo nuevo: leer desde el principio
  }
  if (-not (Test-Path $path)) { return }
  try { $fs = [IO.File]::Open($path,'Open','Read','ReadWrite,Delete') } catch { return }
  try {
    if ($script:pos -lt 0) { $script:pos = 0 }
    elseif ($script:pos -eq 0) { $script:pos = [Math]::Max(0,$fs.Length-4000) }
    if ($fs.Length -lt $script:pos) { $script:pos = 0 }
    if ($fs.Length -le $script:pos) { return }
    $fs.Position = $script:pos; $buf = New-Object byte[] ($fs.Length-$script:pos)
    [void]$fs.Read($buf,0,$buf.Length); $script:pos = $fs.Length
  } finally { $fs.Close() }
  $cl = New-Object 'System.Collections.Generic.List[byte]'
  foreach ($b in $buf) { if ($b -ne 0 -and $b -ne 255 -and $b -ne 254 -and $b -ne 13) { $cl.Add($b) } }
  $lines = ($script:rest + [Text.Encoding]::ASCII.GetString($cl.ToArray())) -split "`n"
  $script:rest = $lines[-1]
  foreach ($l in $lines[0..($lines.Length-2)]) {
    $c = $l.Split(',')
    if ($c[0] -eq 'Application') { $i = [Array]::IndexOf($c,'msBetweenPresents'); if ($i -ge 0) { $script:iMs = $i }; continue }
    if ($c.Length -le $script:iMs -or $c[0] -notlike '*.exe') { continue }
    $script:lastSeen[$c[0].ToLower()] = Get-Date
    if ($c[0] -ine "$($script:curGame).exe") { continue }
    $ms = [double]::Parse($c[$script:iMs],$inv); $script:totalFrames++
    if ($sFrames.Count -lt 500000) { $sFrames.Add($ms) }
    $avg = if ($frames.Count -gt 0) { ($frames | Measure-Object -Average).Average } else { 16 }
    if ($ms -ge [Math]::Max([double]$cfg.stutterMs, 4*$avg)) { $script:stutters++; $script:pending += [pscustomobject]@{ ms=$ms; causa=(Causas) } }
    $frames.Add($ms); if ($frames.Count -gt 60) { $frames.RemoveAt(0) }
  }
}

# ---------- bandeja ----------
$tray = New-Object Windows.Forms.NotifyIcon
$tray.Icon = [Drawing.SystemIcons]::Shield; $tray.Visible = $true; $tray.Text = 'StutterHunter: vigilando'
$menu = New-Object Windows.Forms.ContextMenuStrip
$mRec = $menu.Items.Add('Grabar fotogramas (pide permiso de administrador)')
$mStop = $menu.Items.Add('Parar grabacion de fotogramas')
$mGame = $menu.Items.Add('Ignorar un programa (no es un juego)...')
$mFix = $menu.Items.Add('Arreglar problemas...')
$mLog = $menu.Items.Add('Ver registro de hoy')
$mRep = $menu.Items.Add('Ver ultimo informe')
$mCfg = $menu.Items.Add('Abrir configuracion (config.json)')
$mOv = $menu.Items.Add('Overlay de FPS sobre el juego'); $mOv.CheckOnClick = $true; $mOv.Checked = [bool]$cfg.overlay
$mUpd = $menu.Items.Add("Buscar actualizaciones (v$($script:Version))")
$mAuto = $menu.Items.Add('Arrancar con Windows'); $mAuto.CheckOnClick = $true
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$mAuto.Checked = [bool](Get-ItemProperty $runKey -Name StutterHunter -ErrorAction SilentlyContinue)
$mExit = $menu.Items.Add('Salir')
$tray.ContextMenuStrip = $menu

$pmUrl  = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/PresentMon-2.6.1-x64.exe'
$pmHash = '809C339627136CB618B1C702A330045614D90BED42A9A4C74F0D817D8142845A'
function Ensure-PresentMon {
  $exe = Join-Path $dir 'PresentMon.exe'
  if (Test-Path $exe) { return $true }
  $ask = [Windows.Forms.MessageBox]::Show("StutterHunter necesita PresentMon (herramienta gratuita de Intel, ~1 MB) para medir los fotogramas.`n`nDescargar de:`n$pmUrl`n`n/ StutterHunter needs Intel's PresentMon to measure frames. Download it?",'StutterHunter','YesNo','Question')
  if ($ask -ne 'Yes') { return $false }
  try {
    Invoke-WebRequest -Uri $pmUrl -OutFile $exe -UseBasicParsing
    if ((Get-FileHash $exe -Algorithm SHA256).Hash -ne $pmHash) { Remove-Item $exe -Force; Log 'PresentMon: hash incorrecto, descarga descartada'; $tray.ShowBalloonTip(5000,'StutterHunter','La descarga no coincide con el archivo esperado y se ha descartado.','Error'); return $false }
    Log 'PresentMon descargado y verificado'; return $true
  } catch { Log "PresentMon: fallo de descarga: $_"; return $false }
}
$mRec.Add_Click({
  if (Get-Process PresentMon -ErrorAction SilentlyContinue) { $tray.ShowBalloonTip(4000,'StutterHunter','Ya esta grabando. Para empezar de nuevo usa antes "Parar grabacion de fotogramas".','Info'); return }
  if (-not (Ensure-PresentMon)) { return }
  $cmd = Join-Path $dir 'grabar.cmd'
  $ex = ($blocked + @($cfg.ignore) | % { '--exclude ' + ($_ -replace '\.exe$','') + '.exe' }) -join ' '
  # graba en trozos de 5 minutos (frames-N.csv) para que el disco no crezca; los trozos viejos los borra StutterHunter.
  # La plantilla se detiene sola si PresentMon falla 3 veces seguidas (nunca entra en bucle).
  $tpl = Join-Path $dir 'grabar.template.cmd'
  if (-not (Test-Path $tpl)) { Log 'falta grabar.template.cmd: reinstala StutterHunter'; return }
  ((Get-Content $tpl -Raw) -replace "`r?`n","`r`n").Replace('__DIR__',$dir).Replace('__EXCLUDES__',$ex).Replace('__SECONDS__','300') | Set-Content $cmd -Encoding ASCII
  Start-Process cmd -Verb RunAs -WindowStyle Minimized -ArgumentList '/c',"`"$cmd`""
  $tray.ShowBalloonTip(4000,'StutterHunter','Acepta el aviso de Windows para empezar a medir los fotogramas.','Info')
})
$mStop.Add_Click({
  if (-not (Get-Process PresentMon -ErrorAction SilentlyContinue)) { $tray.ShowBalloonTip(3000,'StutterHunter','No hay ninguna grabacion en marcha.','Info'); return }
  New-Item (Join-Path $dir 'stop.flag') -ItemType File -Force | Out-Null      # el grabador no lanzara mas trozos
  $ps1 = Join-Path $dir 'Parar-Grabacion.ps1'
  if (Test-Path $ps1) { Start-Process powershell -Verb RunAs -WindowStyle Hidden -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$ps1`"",'-Dir',"`"$dir`"" }
  Log 'grabacion: parada solicitada'
  $tray.ShowBalloonTip(5000,'StutterHunter','Acepta el aviso de Windows para cerrar PresentMon. Si lo cancelas, la grabacion termina sola en 5 min como mucho.','Info')
})
$mGame.Add_Click({
  $r = [Microsoft.VisualBasic.Interaction]::InputBox('Nombre del .exe que NO es un juego y debo ignorar (Administrador de tareas > Detalles):','Ignorar programa',$script:curGame)
  if ($r) { $cfg.ignore = @($cfg.ignore) + $r; Save-Cfg; Log "ignorando $r"; if ($script:curGame -ieq ($r -replace '\.exe$','')) { $script:curGame = '' } }
})
$mLog.Add_Click({ if (Test-Path $logPath) { Start-Process notepad $logPath } })
$mRep.Add_Click({
  $r = if ($script:lastReport) { $script:lastReport } else { (Get-ChildItem $dir -Filter 'informe-*.html' -ErrorAction SilentlyContinue | sort LastWriteTime -Desc | select -First 1).FullName }
  if ($r) { Start-Process $r } else { $tray.ShowBalloonTip(3000,'StutterHunter','Aun no hay informes: se crean al cerrar un juego.','Info') }
})
$mCfg.Add_Click({ Save-Cfg; Start-Process notepad $cfgPath })

# ---------- overlay opcional: ventanita encima del juego (solo funciona con juegos en ventana o sin bordes) ----------
$ov = $null
function Set-Overlay($on) {
  if ($on -and -not $script:ov) {
    $f = New-Object Windows.Forms.Form
    $f.FormBorderStyle = 'None'; $f.TopMost = $true; $f.ShowInTaskbar = $false; $f.StartPosition = 'Manual'
    $f.Location = New-Object Drawing.Point(20,20); $f.Size = New-Object Drawing.Size(240,96)
    $f.BackColor = [Drawing.Color]::Black; $f.Opacity = 0.72
    $f.Add_Shown({ $s = [FG]::GetWindowLong($this.Handle,-20); [void][FG]::SetWindowLong($this.Handle,-20,($s -bor 0x80000 -bor 0x20 -bor 0x80)) })  # el raton la atraviesa
    $dbl = [Windows.Forms.Control].GetProperty('DoubleBuffered',[Reflection.BindingFlags]'Instance,NonPublic')
    $p = New-Object Windows.Forms.Panel; $p.Dock = 'Fill'; $dbl.SetValue($p,$true); $f.Controls.Add($p)
    $script:ovBig = New-Object Drawing.Font('Consolas',15,[Drawing.FontStyle]::Bold); $script:ovSm = New-Object Drawing.Font('Consolas',9)
    $p.Add_Paint({
      $g = $_.Graphics; $n = $script:frames.Count; if ($n -lt 10) { return }
      $last = $script:frames.ToArray(); $avg = ($last | Measure-Object -Average).Average; $worst = ($last | Measure-Object -Maximum).Maximum
      $col = if ($worst -ge 50) { [Drawing.Brushes]::Red } elseif ($worst -ge 25) { [Drawing.Brushes]::Orange } else { [Drawing.Brushes]::LimeGreen }
      $g.DrawString(('{0:N0} FPS' -f (1000/$avg)),$script:ovBig,$col,4,0)
      $g.DrawString(('peor {0:N0} ms' -f $worst),$script:ovSm,[Drawing.Brushes]::White,6,26)
      $bw = 230.0/60
      for ($i=0; $i -lt $n; $i++) { $v = [Math]::Min($last[$i],50.0); $bh = [int]($v/50.0*48)
        $br = if ($last[$i] -ge 50) { [Drawing.Brushes]::Red } elseif ($last[$i] -ge 25) { [Drawing.Brushes]::Orange } else { [Drawing.Brushes]::DeepSkyBlue }
        $g.FillRectangle($br,[single](5+$i*$bw),[single](92-$bh),[single][Math]::Max($bw-0.5,1),[single]$bh) }
    })
    $script:ov = $f; $script:ovPanel = $p
  } elseif (-not $on -and $script:ov) { $script:ov.Close(); $script:ov = $null }
}
$mOv.Add_Click({ $cfg.overlay = $mOv.Checked; Save-Cfg; Set-Overlay $mOv.Checked })
$mAuto.Add_Click({
  if ($mAuto.Checked) { Set-ItemProperty $runKey -Name StutterHunter -Value "powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$dir\StutterHunter.ps1`""; Log 'arranque con Windows: activado' }
  else { Remove-ItemProperty $runKey -Name StutterHunter -ErrorAction SilentlyContinue; Log 'arranque con Windows: desactivado' }
})
$mExit.Add_Click({
  Log 'SALIR'; if (-not $Csv -and -not $Test) { Remove-Item (Join-Path $dir 'running.lock') -Force -ErrorAction SilentlyContinue }
  EndSession; $shared.stop = $true
  Log "FIN: fotogramas $totalFrames, tirones detectados: $stutters"
  $tray.Visible = $false; [Windows.Forms.Application]::Exit()
})

# ---- actualizacion: compara VERSION en GitHub; si hay una mas nueva, pregunta y reemplaza los archivos del programa ----
$script:updTask = $null; $script:updManual = $false; $script:nextUpd = (Get-Date).AddSeconds(25)
function Start-UpdateCheck($manual) {
  if ($script:updTask) { return }
  $script:updManual = $manual
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'StutterHunter'
    $script:updTask = $wc.DownloadStringTaskAsync($updBase + 'VERSION?' + [guid]::NewGuid().ToString('N'))
  } catch { Log "actualizacion: $_" }
}
function Apply-Update($newVer) {
  $tmp = Join-Path $env:TEMP ('sh-upd-' + [guid]::NewGuid().ToString('N').Substring(0,8)); New-Item -ItemType Directory $tmp | Out-Null
  try {
    $files = 'StutterHunter.ps1','grabar.template.cmd','Parar-Grabacion.ps1'
    $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'StutterHunter'
    foreach ($f in $files) {
      $wc.DownloadFile($updBase + $f + '?' + [guid]::NewGuid().ToString('N'), (Join-Path $tmp $f))
      if ((Get-Item (Join-Path $tmp $f)).Length -lt 50) { throw "archivo vacio: $f" }
      if ($f -like '*.ps1') { $e = $null; [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $tmp $f),[ref]$null,[ref]$e); if ($e.Count) { throw "$f no es valido" } }
    }
    $bk = Join-Path $dir 'backup'; New-Item -ItemType Directory $bk -Force | Out-Null
    foreach ($f in $files) { if (Test-Path (Join-Path $dir $f)) { Copy-Item (Join-Path $dir $f) $bk -Force }; Copy-Item (Join-Path $tmp $f) $dir -Force }
    Log "actualizado a $newVer (copia de la version anterior en backup\)"
    $cmd = "Start-Sleep 4; Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File','$dir\StutterHunter.ps1'"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile','-EncodedCommand',$enc
    $mExit.PerformClick()
  } catch { Log "actualizacion fallida: $_"; [Windows.Forms.MessageBox]::Show("No se pudo actualizar: $_`nSe sigue usando la version actual.",'StutterHunter','OK','Warning') | Out-Null }
  finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
function Poll-Update {
  if (-not $script:updTask -and $cfg.autoUpdate -and (Get-Date) -ge $script:nextUpd -and -not $script:curGame -and -not $Csv -and -not $Test) {
    $script:nextUpd = (Get-Date).AddHours(24); Start-UpdateCheck $false
  }
  if (-not $script:updTask -or -not $script:updTask.IsCompleted) { return }
  $t = $script:updTask; $script:updTask = $null; $manual = $script:updManual
  if ($t.IsFaulted -or $t.IsCanceled) { Log 'actualizacion: sin conexion con GitHub'; if ($manual) { $tray.ShowBalloonTip(3000,'StutterHunter','No se pudo comprobar (sin conexion).','Warning') }; return }
  $v = $null
  if (-not [version]::TryParse($t.Result.Trim(), [ref]$v)) { Log 'actualizacion: version ilegible'; return }
  if ($v -gt [version]$script:Version) {
    $a = [Windows.Forms.MessageBox]::Show("Hay una version nueva de StutterHunter: $v (tienes $($script:Version)).`n`nSe descargara de github.com/lilzsix/StutterHunter y se reiniciara el programa. Se guarda una copia de la actual en la carpeta backup.`n`nActualizar ahora?",'StutterHunter','YesNo','Question')
    if ($a -eq 'Yes') { Apply-Update $v } else { Log "actualizacion $v pospuesta" }
  } elseif ($manual) { $tray.ShowBalloonTip(3000,'StutterHunter',"Ya tienes la ultima version ($($script:Version)).",'Info') }
}
$mUpd.Add_Click({ Start-UpdateCheck $true })

# ---- arreglos de un clic ----
# Niveles: Arreglar (lo hace y, si se puede, se deshace), Abrir (te lleva al ajuste), Consejo.
# Nada se aplica sin confirmar ni con un juego en marcha. Ningun arreglo necesita administrador.
$script:runPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:approvedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$script:dvrPaths = @(@('HKCU:\System\GameConfigStore','GameDVR_Enabled'), @('HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR','AppCaptureEnabled'))
$script:undoPath = Join-Path $dir 'arreglos.json'
# nunca se ofrece cerrar esto: Windows, antivirus, anticheats, este programa
$script:protected = '^(System|Idle|Registry|Memory Compression|smss|csrss|wininit|winlogon|services|lsass|svchost|fontdrvhost|dwm|explorer|audiodg|sihost|ctfmon|taskhostw|conhost|RuntimeBroker|ShellExperienceHost|StartMenuExperienceHost|SearchHost|TextInputHost|ApplicationFrameHost|SecurityHealthSystray|SecurityHealthService|MsMpEng|NisSrv|powershell|pwsh|PresentMon|cmd|WindowsTerminal|claude|nvcontainer|NVDisplay\.Container|EasyAntiCheat.*|BEService.*|vgc|vgtray|vgk|EAAntiCheat.*|FACEIT.*)$'

function Get-Undo { if (Test-Path $script:undoPath) { $x = Get-Content $script:undoPath -Raw | ConvertFrom-Json; @($x) } else { @() } }
function Add-Undo($item) { $l = @(Get-Undo) + $item; ConvertTo-Json -InputObject @($l) -Depth 4 | Set-Content $script:undoPath -Encoding UTF8 }

function Get-HeavyApps {
  $me = (Get-Process -Id $PID).SessionId; $game = $script:curGame -replace '\.exe$',''
  Get-Process | ? { $_.SessionId -eq $me -and $_.ProcessName -notmatch $script:protected -and $_.ProcessName -ne $game } |
    Group-Object ProcessName | ? { @($_.Group | ? { $_.MainWindowHandle -ne 0 }).Count } | % { [pscustomobject]@{ name=$_.Name; mb=[int](($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB) } } |
    ? { $_.mb -ge 80 } | Sort-Object mb -Descending | Select-Object -First 12
}
function Close-App($name) {
  if ($name -match $script:protected) { return }
  # se le pide que se cierre (como pulsar la X); nunca se fuerza
  @(Get-Process -Name $name -ErrorAction SilentlyContinue | ? { $_.MainWindowHandle -ne 0 }) | % { [void]$_.CloseMainWindow() }
  Log "arreglo: pedido cerrar $name"
}

function Get-StartupApps {
  $k = Get-Item $script:runPath -ErrorAction SilentlyContinue; if (-not $k) { return }
  foreach ($n in $k.GetValueNames()) {
    if (-not $n -or $n -eq 'StutterHunter') { continue }
    $b = (Get-ItemProperty $script:approvedPath -Name $n -ErrorAction SilentlyContinue).$n
    if ($b -and ($b[0] % 2) -eq 1) { continue }      # ya desactivado
    $n
  }
}
function Disable-Startup($name) {
  if (-not (Test-Path $script:approvedPath)) { New-Item $script:approvedPath -Force | Out-Null }
  $old = (Get-ItemProperty $script:approvedPath -Name $name -ErrorAction SilentlyContinue).$name
  $val = [byte[]](@(3,0,0,0) + [BitConverter]::GetBytes([DateTime]::Now.ToFileTime()))
  Add-Undo ([pscustomobject]@{ id='startup'; name=$name; prev=$(if ($old) { [Convert]::ToBase64String($old) } else { '' }) })
  New-ItemProperty $script:approvedPath -Name $name -PropertyType Binary -Value $val -Force | Out-Null
  Log "arreglo: $name ya no arranca con Windows"
}

function Set-PowerHigh {
  $cur = [regex]::Match((powercfg /getactivescheme | Out-String), '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}').Value
  powercfg /setactive SCHEME_MIN 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) { return $false }
  Add-Undo ([pscustomobject]@{ id='power'; name='plan de energia'; prev=$cur }); Log 'arreglo: plan de energia Alto rendimiento'; $true
}

function Disable-GameDvr {
  foreach ($d in $script:dvrPaths) {
    if (-not (Test-Path $d[0])) { New-Item $d[0] -Force | Out-Null }
    $old = (Get-ItemProperty $d[0] -Name $d[1] -ErrorAction SilentlyContinue).($d[1])
    if ($old -eq 0) { continue }
    Add-Undo ([pscustomobject]@{ id='dvr'; name=$d[1]; path=$d[0]; prev=$(if ($null -ne $old) { "$old" } else { '' }) })
    New-ItemProperty $d[0] -Name $d[1] -PropertyType DWord -Value 0 -Force | Out-Null
  }
  Log 'arreglo: grabacion en segundo plano de Xbox desactivada'
}

function Undo-Fixes {
  $list = @(Get-Undo); [array]::Reverse($list)
  foreach ($u in $list) {
    switch ($u.id) {
      'startup' { if ($u.prev) { New-ItemProperty $script:approvedPath -Name $u.name -PropertyType Binary -Value ([Convert]::FromBase64String($u.prev)) -Force | Out-Null } else { Remove-ItemProperty $script:approvedPath -Name $u.name -ErrorAction SilentlyContinue } }
      'power'   { if ($u.prev) { powercfg /setactive $u.prev 2>$null | Out-Null } }
      'dvr'     { if ($u.prev) { New-ItemProperty $u.path -Name $u.name -PropertyType DWord -Value ([int]$u.prev) -Force | Out-Null } else { Remove-ItemProperty $u.path -Name $u.name -ErrorAction SilentlyContinue } }
    }
    Log "arreglo deshecho: $($u.name)"
  }
  Remove-Item $script:undoPath -Force -ErrorAction SilentlyContinue
  $list.Count
}

function Get-FixCatalog {
  @(
    @{ id='close';   tier='Arreglar'; causes='ram','pages','cpu','core','other'; title='Cerrar programas que gastan memoria'; desc='Pide a los programas abiertos que elijas que se cierren. Guarda antes. Algunos solo se esconden junto al reloj: salte de ellos desde alli.' }
    @{ id='startup'; tier='Arreglar'; causes='ram','cpu','other'; title='Quitar programas del inicio de Windows'; desc='Eliges cuales. Se puede deshacer.' }
    @{ id='power';   tier='Arreglar'; causes='perf','thr'; title='Plan de energia: Alto rendimiento'; desc='Evita que la CPU baje de frecuencia. Se puede deshacer.' }
    @{ id='dvr';     tier='Arreglar'; causes=@(); title='Desactivar la grabacion en segundo plano de Xbox'; desc='Quita una carga que no usas si no grabas clips con Windows. Se puede deshacer.' }
    @{ id='av';      tier='Abrir'; causes=@('av'); title='Antivirus escaneando'; desc='Abre Seguridad de Windows. Puedes programar el analisis o excluir la carpeta del juego (excluir reduce la proteccion).'; open='windowsdefender:' }
    @{ id='update';  tier='Abrir'; causes=@('update'); title='Windows Update'; desc='Abre Windows Update para pausar actualizaciones mientras juegas.'; open='ms-settings:windowsupdate' }
    @{ id='search';  tier='Abrir'; causes=@('search'); title='Indexado de busqueda'; desc='Abre las opciones de indexacion.'; open='control.exe'; arg='srchadmin.dll' }
    @{ id='pagefile';tier='Abrir'; causes=@('pages'); title='Archivo de paginacion'; desc='Abre opciones de rendimiento (Opciones avanzadas > Memoria virtual).'; open='SystemPropertiesPerformance.exe' }
    @{ id='graphics';tier='Abrir'; causes='gpu','vram'; title='Graficos de Windows'; desc='Elige que GPU y preferencia usa cada juego. Los ajustes de texturas y sombras van dentro del juego.'; open='ms-settings:display-advancedgraphics' }
    @{ id='net';     tier='Abrir'; causes='router','isp'; title='Red'; desc='Abre los ajustes de red. Usa cable si puedes, y cierra descargas y VPN.'; open='ms-settings:network' }
  )
}

function Select-Items($title, $items) {
  $f = New-Object Windows.Forms.Form; $f.Text = $title; $f.ClientSize = '380,360'; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.TopMost = $true
  $l = New-Object Windows.Forms.CheckedListBox; $l.SetBounds(10,10,360,300); $l.CheckOnClick = $true
  foreach ($i in $items) { [void]$l.Items.Add($i) }
  $ok = New-Object Windows.Forms.Button; $ok.Text = 'Aceptar'; $ok.SetBounds(200,320,80,28); $ok.DialogResult = 'OK'
  $no = New-Object Windows.Forms.Button; $no.Text = 'Cancelar'; $no.SetBounds(290,320,80,28); $no.DialogResult = 'Cancel'
  $f.Controls.AddRange(@($l,$ok,$no)); $f.AcceptButton = $ok; $f.CancelButton = $no
  if ($f.ShowDialog() -eq 'OK') { @($l.CheckedItems | % { [string]$_ }) } else { @() }
}
function Confirm-Fix($text) { [Windows.Forms.MessageBox]::Show($text,'StutterHunter','YesNo','Question') -eq 'Yes' }

function Invoke-Fix($id) {
  $fix = Get-FixCatalog | ? { $_.id -eq $id }
  if ($fix.tier -eq 'Abrir') {
    try { if ($fix.arg) { Start-Process $fix.open $fix.arg } else { Start-Process $fix.open } } catch { Log "arreglo $id`: $_" }
    return
  }
  if ($script:curGame) { [Windows.Forms.MessageBox]::Show('Hay un juego en marcha. Aplica los arreglos cuando lo cierres.','StutterHunter') | Out-Null; return }
  switch ($id) {
    'close' {
      $apps = @(Get-HeavyApps); if (-not $apps.Count) { [Windows.Forms.MessageBox]::Show('No hay programas grandes que cerrar.','StutterHunter') | Out-Null; return }
      $sel = @(Select-Items 'Que programas cierro?' ($apps | % { "$($_.name)  ($($_.mb) MB)" })) | % { $_ -replace '\s+\(\d+ MB\)$','' }
      if ($sel -and (Confirm-Fix "Voy a cerrar: $($sel -join ', ').`nPerderas lo que no hayas guardado. Continuar?")) { $sel | % { Close-App $_ } }
    }
    'startup' {
      $apps = @(Get-StartupApps); if (-not $apps.Count) { [Windows.Forms.MessageBox]::Show('No hay programas activados en el inicio de tu usuario.','StutterHunter') | Out-Null; return }
      $sel = @(Select-Items 'Cuales NO deben arrancar con Windows?' $apps)
      if ($sel -and (Confirm-Fix "Dejaran de arrancar con Windows: $($sel -join ', ').`nContinuar?")) { $sel | % { Disable-Startup $_ } }
    }
    'power' { if ((powercfg /getactivescheme | Out-String) -match '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') { [Windows.Forms.MessageBox]::Show('Ya esta puesto Alto rendimiento.','StutterHunter') | Out-Null } elseif (Confirm-Fix 'Cambiar el plan de energia a Alto rendimiento?') { if (-not (Set-PowerHigh)) { [Windows.Forms.MessageBox]::Show('Este PC no tiene el plan Alto rendimiento.','StutterHunter') | Out-Null } } }
    'dvr'   { if (-not @($script:dvrPaths | ? { (Get-ItemProperty $_[0] -Name $_[1] -ErrorAction SilentlyContinue).($_[1]) -ne 0 }).Count) { [Windows.Forms.MessageBox]::Show('Ya estaba desactivada.','StutterHunter') | Out-Null } elseif (Confirm-Fix 'Desactivar la grabacion en segundo plano de Xbox (Game DVR)?') { Disable-GameDvr } }
  }
}

function New-FixForm {
  $f = New-Object Windows.Forms.Form; $f.Text = 'StutterHunter - Arreglar'; $f.ClientSize = '660,560'; $f.StartPosition = 'CenterScreen'
  $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.BackColor = [Drawing.Color]::FromArgb(18,21,28); $f.ForeColor = [Drawing.Color]::WhiteSmoke
  $f.Font = New-Object Drawing.Font('Segoe UI',9)
  $p = New-Object Windows.Forms.FlowLayoutPanel; $p.SetBounds(0,0,660,510); $p.FlowDirection = 'TopDown'; $p.WrapContents = $false; $p.AutoScroll = $true; $p.Padding = '10,10,0,0'
  $head = { param($t) $h = New-Object Windows.Forms.Label; $h.Text = $t; $h.AutoSize = $true; $h.Font = New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold); $h.Margin = '0,8,0,6'; $p.Controls.Add($h) }
  $row = { param($title,$desc,$button,$id)
    $r = New-Object Windows.Forms.Panel; $r.Size = '615,66'; $r.BackColor = [Drawing.Color]::FromArgb(28,33,44); $r.Margin = '0,0,0,6'
    $a = New-Object Windows.Forms.Label; $a.Text = $title; $a.Font = New-Object Drawing.Font('Segoe UI',9.5,[Drawing.FontStyle]::Bold); $a.SetBounds(10,6,485,20); $a.AutoEllipsis = $true
    $b = New-Object Windows.Forms.Label; $b.Text = $desc; $b.SetBounds(10,28,485,36); $b.ForeColor = [Drawing.Color]::Silver; $b.AutoEllipsis = $true
    (New-Object Windows.Forms.ToolTip).SetToolTip($b, $desc)
    $r.Controls.AddRange(@($a,$b))
    if ($button) { $c = New-Object Windows.Forms.Button; $c.Text = $button; $c.Tag = $id; $c.SetBounds(505,18,100,30); $c.FlatStyle = 'Flat'; $c.Add_Click({ Invoke-Fix $this.Tag }); $r.Controls.Add($c) }
    $p.Controls.Add($r) }
  $cat = Get-FixCatalog; $seen = @($script:seen.Keys)
  $hit = @($cat | ? { @($_.causes | ? { $seen -contains $_ }).Count })
  $rest = @($cat | ? { $hit.id -notcontains $_.id -and $_.tier -eq 'Arreglar' })
  & $head 'Segun lo detectado'
  if (-not $seen.Count) { & $row 'Todavia no se ha detectado ningun problema' 'Juega un rato con StutterHunter abierto. Las causas que encuentre apareceran aqui.' $null $null }
  foreach ($x in $hit) { & $row "$($x.title)" $x.desc $(if ($x.tier -eq 'Abrir') { 'Abrir' } else { 'Arreglar' }) $x.id }
  foreach ($k in $seen) { if (-not @($cat | ? { $_.causes -contains $k }).Count) { & $row "Consejo: $($script:seen[$k].text)" $script:seen[$k].fix $null $null } }
  & $head 'Otros arreglos'
  foreach ($x in $rest) { & $row $x.title $x.desc 'Arreglar' $x.id }
  $u = New-Object Windows.Forms.Button; $u.Text = 'Deshacer arreglos'; $u.SetBounds(10,518,150,30); $u.FlatStyle = 'Flat'
  $u.Add_Click({
    if (-not @(Get-Undo).Count) { [Windows.Forms.MessageBox]::Show('No hay nada que deshacer.','StutterHunter') | Out-Null }
    elseif (Confirm-Fix "Deshacer $(@(Get-Undo).Count) cambios hechos por StutterHunter?") { $n = Undo-Fixes; [Windows.Forms.MessageBox]::Show("Deshechos: $n",'StutterHunter') | Out-Null }
  })
  $f.Controls.AddRange(@($p,$u))
  $f
}
function Show-Fixes {
  if ($script:fixForm -and -not $script:fixForm.IsDisposed) { $script:fixForm.Activate(); return }
  $script:fixForm = New-FixForm; $script:fixForm.Show(); $script:fixForm.Activate()
}
$mFix.Add_Click({ Show-Fixes })
$tray.Add_BalloonTipClicked({ if (-not $script:curGame -and $script:seen.Count) { Show-Fixes } })

$lockPath = Join-Path $dir 'running.lock'
if (-not $Csv -and -not $Test) {
  if (Test-Path $lockPath) {
    $alive = (Get-Item $lockPath).LastWriteTime
    $boot = try { (Get-CimInstance Win32_OperatingSystem).LastBootUpTime } catch { [datetime]::MinValue }
    if ($alive -gt $boot) {                       # si el PC se apago despues, no es un fallo del programa
      Log "AVISO: la vez anterior el programa se cerro sin usar Salir (ultima senal: $($alive.ToString('dd/MM HH:mm')))"
      $tray.ShowBalloonTip(6000,'StutterHunter',"La vez anterior el programa se cerro sin avisar (hacia las $($alive.ToString('HH:mm'))).",'Warning')
    }
  }
  Set-Content $lockPath "$PID"
}

$timer = New-Object Windows.Forms.Timer; $timer.Interval = 1500
$timer.Add_Tick({
  try {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $script:tick++
    DetectGame; $t1 = $sw.ElapsedMilliseconds
    Sample; $t2 = $sw.ElapsedMilliseconds
    ReadFrames; $t3 = $sw.ElapsedMilliseconds
    Poll-Update
    if ($script:tick % 40 -eq 0 -and -not $Csv -and -not $Test) { Set-Content $lockPath "$PID" }
    if (SystemAlert) { $script:pending += [pscustomobject]@{ ms=0; causa=(Causas) } }
    $since = ((Get-Date)-$script:lastAlert).TotalSeconds
    if ($script:pending.Count -gt 0 -and $since -ge 10) {
      $worst = $script:pending | sort ms -Desc | select -First 1; $n = $script:pending.Count
      $t = if ($worst.ms -gt 0) { "Tiron de $([int]$worst.ms) ms ($n en total)" } else { 'Posible problema en el PC o la red' }
      Log "$t -> $($worst.causa)"; if ($script:lastFix) { Log "   Solucion: $($script:lastFix)" }
      if ($worst.ms -gt 0 -and $sGame) { $sEvents.Add(@{ t=(Get-Date); ms=$worst.ms; causa=$worst.causa })
        foreach ($cz in ($worst.causa -split '; ')) { $k = ($cz -replace '\s*\(.*$','').Trim(); if ($k) { $sCauses[$k] = 1 + [int]$sCauses[$k] } } }
      if ($cfg.sound) { [Media.SystemSounds]::Exclamation.Play() }
      $bt = $worst.causa; if ($script:lastFix) { $bt += "`nQue hacer: " + ($script:lastFix -split ' \| ')[0] }
      if ($bt.Length -gt 250) { $bt = $bt.Substring(0,247) + '...' }
      $tray.ShowBalloonTip(8000,"StutterHunter: $t",$bt,'Warning')
      $script:pending = @(); $script:lastAlert = Get-Date
    } elseif ($script:pending.Count -gt 0) {
      Log ('(agrupado) ' + (($script:pending | % { if ($_.ms) { "$([int]$_.ms) ms" } else { 'sistema' } }) -join ', ')); $script:pending = @()
    }
    $fps = if ($frames.Count -gt 5) { [int](1000/(($frames | Measure-Object -Average).Average)) } else { 0 }
    $tray.Text = ("StutterHunter: {0} FPS, {1} tirones" -f $fps, $script:stutters)
    if ($script:ov) { $show = [bool]$script:curGame -and $script:frames.Count -gt 5
      if ($show -and -not $script:ov.Visible) { $script:ov.Show() } elseif (-not $show -and $script:ov.Visible) { $script:ov.Hide() }
      if ($show) { $script:ovPanel.Invalidate() } }
    if ($sw.ElapsedMilliseconds -gt 400) { Log "(ciclo lento: $($sw.ElapsedMilliseconds) ms; juego $t1, muestra $($t2-$t1), fotogramas $($t3-$t2), resto $($sw.ElapsedMilliseconds-$t3))" }
  } catch { Log "error interno: $_" }
})
Log "INICIO (deteccion automatica de juego). Fotogramas: $(if ($chunks) { "trozos frames-*.csv" } else { $Csv }). Router: $gw"
$tray.ShowBalloonTip(4000,'StutterHunter activo','Detecto solo el juego que abras. Clic derecho en el icono > Grabar fotogramas para medir FPS.','Info')
if ($cfg.overlay) { Set-Overlay $true }
$timer.Start()
[Windows.Forms.Application]::Run()
$tray.Dispose()


