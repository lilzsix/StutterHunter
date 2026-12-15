# StutterWatch - detects stutter in whatever game you launch and tells you the likely cause.
# Tray icon. Right click: record frames (asks for admin), ignore a program, open log, exit.
# MIT License. Frame capture uses Intel's PresentMon (downloaded on demand, never bundled).
param([string]$Csv = '')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfgPath = Join-Path $dir 'config.json'
$logPath = Join-Path $dir ('registro-' + (Get-Date -f 'yyyy-MM-dd') + '.log')
if (-not $Csv) { $Csv = Join-Path $dir 'frametimes.csv' }
$inv = [Globalization.CultureInfo]::InvariantCulture
$cfg = if (Test-Path $cfgPath) { Get-Content $cfgPath -Raw | ConvertFrom-Json } else { [pscustomobject]@{ ignore = @() } }
if (-not $cfg.PSObject.Properties['ignore']) { $cfg | Add-Member -NotePropertyName ignore -NotePropertyValue @() }

# ---- deteccion automatica del juego: el programa en primer plano que dibuja fotogramas o esta a pantalla completa ----
Add-Type @"
using System;using System.Runtime.InteropServices;
public class FG{
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")]public static extern bool GetWindowRect(IntPtr h,out RECT r);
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
  if ($new -and $new -ne $script:curGame) { Log "Juego detectado: $new"; $script:frames.Clear(); $script:hist.Clear() }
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

function PingStart($k,$addr) { if ($addr -and (-not $pingTasks[$k])) { $pingTasks[$k] = $pings[$k].SendPingAsync($addr,800) } }
function PingRead($k) {
  $t = $pingTasks[$k]; if (-not $t -or -not $t.IsCompleted) { return }
  $pingTasks[$k] = $null
  if ($t.IsFaulted -or $t.IsCanceled -or $t.Result.Status -ne 'Success') { Log "(ping $k fallo: $(if ($t.IsFaulted) { $t.Exception.GetBaseException().Message } elseif ($t.IsCanceled) { 'cancelado' } else { $t.Result.Status }))"; $pingMs[$k] = 800; $pingLoss[$k] = [Math]::Min(100,$pingLoss[$k]+34) }
  else { $pingMs[$k] = [int]$t.Result.RoundtripTime; $pingLoss[$k] = [Math]::Max(0,$pingLoss[$k]-34) }
}

function Sample {
  $game = $script:curGame -replace '\.exe$',''
  $cores = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor
  $tot = $cores | ? Name -eq '_Total'
  $maxCore = ($cores | ? Name -ne '_Total' | measure PercentProcessorTime -Maximum).Maximum
  $perf = 100; try { $perf = (Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'").PercentProcessorPerformance } catch {}
  $os = Get-CimInstance Win32_OperatingSystem
  $mem = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
  $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
  $procs = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process
  $gp = if ($game) { $procs | ? { $_.Name -like "$game*" } | select -First 1 } else { $null }
  $script:gameRunning = [bool]$gp
  if ($game -and -not $gp) { Log "Juego cerrado: $game"; $script:curGame = ''; $script:frames.Clear() }
  $o = $procs | ? { $_.Name -notin '_Total','Idle' -and ((-not $game) -or $_.Name -notlike "$game*") } | sort PercentProcessorTime -Desc | select -First 1
  if ($script:tick % 2 -eq 0) {
    $g = (& nvidia-smi --query-gpu=utilization.gpu,clocks.gr,temperature.gpu,clocks_throttle_reasons.active,memory.used,memory.total --format=csv,noheader,nounits 2>$null) -replace ' ',''
    $c = $g -split ','
    if ($c.Count -ge 6) { $gpuCache.util=[int]$c[0]; $gpuCache.clk=[int]$c[1]; $gpuCache.temp=[int]$c[2]
      $gpuCache.thr=[Convert]::ToInt32($c[3].Replace('0x',''),16); $gpuCache.vram=[int](100*[double]$c[4]/[double]$c[5]) }
  }
  if ($script:tick % 3 -eq 0) { PingStart 'internet' '1.1.1.1'; PingStart 'router' $gw }
  PingRead 'internet'; PingRead 'router'
  $snap = @{ cpu=$tot.PercentProcessorTime; core=$maxCore; perf=$perf; dpc=$tot.PercentDPCTime; intr=$tot.PercentInterruptTime
    ram=[int]($os.FreePhysicalMemory/1024); pages=$mem.PagesPersec; diskQ=$disk.CurrentDiskQueueLength
    gpu=$gpuCache.util; gpuClk=$gpuCache.clk; temp=$gpuCache.temp; thr=$gpuCache.thr; vram=$gpuCache.vram
    ping=$pingMs.internet; rping=$pingMs.router; loss=$pingLoss.internet; rloss=$pingLoss.router
    top=$o.Name; topCpu=($o.PercentProcessorTime/[Environment]::ProcessorCount); gameCpu=$gp.PercentProcessorTime }
  $hist.Add($snap); if ($hist.Count -gt 3) { $hist.RemoveAt(0) }
}

# peor valor de las ultimas muestras
function Peak($k) { ($hist | % { $_[$k] } | measure -Maximum).Maximum }
function Low($k)  { ($hist | % { $_[$k] } | measure -Minimum).Minimum }

function Causas {
  if ($hist.Count -eq 0) { return 'sin datos del PC' }
  $c = @(); $last = $hist[$hist.Count-1]
  if ((Low 'ram') -lt 1500) { $c += "poca RAM libre ($(Low 'ram') MB)" }
  if ((Peak 'pages') -ge 1500 -and (Low 'ram') -lt 4000) { $c += "Windows usando el disco como RAM ($(Peak 'pages') paginas/s)" }
  if ((Peak 'diskQ') -ge 4) { $c += "disco saturado (cola $(Peak 'diskQ'))" }
  if ((Peak 'dpc') -ge 5 -or (Peak 'intr') -ge 5) { $c += "latencia de drivers alta (DPC $(Peak 'dpc')%, interrupciones $(Peak 'intr')%)" }
  if ((Peak 'temp') -ge 83) { $c += "GPU muy caliente ($(Peak 'temp') C)" }
  $thr = [int](Peak 'thr'); if ($thr -band 0xE8) { $c += 'la GPU se frena por temperatura o energia' }
  if ((Peak 'vram') -ge 95) { $c += "VRAM casi llena ($(Peak 'vram')%): baja texturas" }
  if ((Peak 'gpu') -ge 97) { $c += "GPU al limite ($(Peak 'gpu')%): baja graficos o resolucion" }
  if ((Peak 'cpu') -ge 90) { $c += "CPU al limite ($(Peak 'cpu')%)" }
  elseif ((Peak 'core') -ge 92) { $c += "un nucleo de CPU saturado ($(Peak 'core')%): el juego esta limitado por un solo hilo" }
  if ((Low 'perf') -lt 60 -and (Peak 'cpu') -ge 40) { $c += "la CPU baja su frecuencia ($(Low 'perf')% del reloj base): ahorro de energia o calor" }
  if ((Peak 'topCpu') -ge 15) { $c += "otro programa gasta CPU: $($last.top) ($([int](Peak 'topCpu'))%)" }
  if ((Peak 'ping') -ge 150 -or (Peak 'loss') -ge 30) {
    if ((Peak 'rping') -ge 100 -or (Peak 'rloss') -ge 30) { $c += "mala conexion con tu router (ping $(Peak 'rping') ms): wifi o cable" }
    else { $c += "ping alto a internet ($(Peak 'ping') ms, perdida $(Peak 'loss')%): problema de tu operador o del servidor" }
  }
  if ($c.Count -eq 0) { $c += 'ninguna causa clara en el PC; probable carga del propio juego (mapa, shaders, fisicas) o del servidor' }
  $c -join '; '
}

function SystemAlert {
  if (-not $gameRunning -or $hist.Count -eq 0) { return $false }
  ((Peak 'cpu') -ge 97) -or ((Low 'ram') -lt 800) -or ((Peak 'temp') -ge 88) -or ((Peak 'dpc') -ge 10) -or ((Peak 'vram') -ge 98) -or
  ((Peak 'ping') -ge 150) -or ((Peak 'loss') -ge 60) -or ([int](Peak 'thr') -band 0x68) -or ((Peak 'diskQ') -ge 8) -or (((Peak 'pages') -ge 3000) -and ((Low 'ram') -lt 3000))
}

function ReadFrames {
  if (-not (Test-Path $Csv)) { return }
  try { $fs = [IO.File]::Open($Csv,'Open','Read','ReadWrite,Delete') } catch { return }
  try {
    if ($script:pos -eq 0) { $script:pos = [Math]::Max(0,$fs.Length-4000) }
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
    $avg = if ($frames.Count -gt 0) { ($frames | Measure-Object -Average).Average } else { 16 }
    if ($ms -ge [Math]::Max(40, 4*$avg)) { $script:stutters++; $script:pending += [pscustomobject]@{ ms=$ms; causa=(Causas) } }
    $frames.Add($ms); if ($frames.Count -gt 60) { $frames.RemoveAt(0) }
  }
}

# ---------- bandeja ----------
$tray = New-Object Windows.Forms.NotifyIcon
$tray.Icon = [Drawing.SystemIcons]::Shield; $tray.Visible = $true; $tray.Text = 'StutterWatch: vigilando'
$menu = New-Object Windows.Forms.ContextMenuStrip
$mRec = $menu.Items.Add('Grabar fotogramas (pide permiso de administrador)')
$mGame = $menu.Items.Add('Ignorar un programa (no es un juego)...')
$mLog = $menu.Items.Add('Ver registro de hoy')
$mExit = $menu.Items.Add('Salir')
$tray.ContextMenuStrip = $menu

$pmUrl  = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.1/PresentMon-2.6.1-x64.exe'
$pmHash = '809C339627136CB618B1C702A330045614D90BED42A9A4C74F0D817D8142845A'
function Ensure-PresentMon {
  $exe = Join-Path $dir 'PresentMon.exe'
  if (Test-Path $exe) { return $true }
  $ask = [Windows.Forms.MessageBox]::Show("StutterWatch necesita PresentMon (herramienta gratuita de Intel, ~1 MB) para medir los fotogramas.`n`nDescargar de:`n$pmUrl`n`n/ StutterWatch needs Intel's PresentMon to measure frames. Download it?",'StutterWatch','YesNo','Question')
  if ($ask -ne 'Yes') { return $false }
  try {
    Invoke-WebRequest -Uri $pmUrl -OutFile $exe -UseBasicParsing
    if ((Get-FileHash $exe -Algorithm SHA256).Hash -ne $pmHash) { Remove-Item $exe -Force; Log 'PresentMon: hash incorrecto, descarga descartada'; $tray.ShowBalloonTip(5000,'StutterWatch','La descarga no coincide con el archivo esperado y se ha descartado.','Error'); return $false }
    Log 'PresentMon descargado y verificado'; return $true
  } catch { Log "PresentMon: fallo de descarga: $_"; return $false }
}
$mRec.Add_Click({
  if (-not (Ensure-PresentMon)) { return }
  $cmd = Join-Path $dir 'grabar.cmd'
  $ex = ($blocked + @($cfg.ignore) | % { '--exclude ' + ($_ -replace '\.exe$','') + '.exe' }) -join ' '
  "@echo off`r`ndel `"$Csv`" >nul 2>&1`r`n`"$dir\PresentMon.exe`" --stop_existing_session $ex --output_stdout --no_console_stats --v1_metrics > `"$Csv`" 2> `"$dir\presentmon-err.txt`"" | Set-Content $cmd -Encoding ASCII
  Start-Process cmd -Verb RunAs -WindowStyle Minimized -ArgumentList '/c',"`"$cmd`""
  $tray.ShowBalloonTip(4000,'StutterWatch','Acepta el aviso de Windows para empezar a medir los fotogramas.','Info')
})
$mGame.Add_Click({
  $r = [Microsoft.VisualBasic.Interaction]::InputBox('Nombre del .exe que NO es un juego y debo ignorar (Administrador de tareas > Detalles):','Ignorar programa',$script:curGame)
  if ($r) { $cfg.ignore = @($cfg.ignore) + $r; Save-Cfg; Log "ignorando $r"; if ($script:curGame -ieq ($r -replace '\.exe$','')) { $script:curGame = '' } }
})
$mLog.Add_Click({ if (Test-Path $logPath) { Start-Process notepad $logPath } })
$mExit.Add_Click({
  Log "FIN: fotogramas $totalFrames, tirones detectados: $stutters"
  $tray.Visible = $false; [Windows.Forms.Application]::Exit()
})

$timer = New-Object Windows.Forms.Timer; $timer.Interval = 1500
$timer.Add_Tick({
  try {
    $script:tick++; DetectGame; Sample; ReadFrames
    if (SystemAlert) { $script:pending += [pscustomobject]@{ ms=0; causa=(Causas) } }
    $since = ((Get-Date)-$script:lastAlert).TotalSeconds
    if ($script:pending.Count -gt 0 -and $since -ge 10) {
      $worst = $script:pending | sort ms -Desc | select -First 1; $n = $script:pending.Count
      $t = if ($worst.ms -gt 0) { "Tiron de $([int]$worst.ms) ms ($n en total)" } else { 'Posible problema en el PC o la red' }
      Log "$t -> $($worst.causa)"
      $tray.ShowBalloonTip(6000,"StutterWatch: $t",$worst.causa,'Warning')
      $script:pending = @(); $script:lastAlert = Get-Date
    } elseif ($script:pending.Count -gt 0) {
      Log ('(agrupado) ' + (($script:pending | % { if ($_.ms) { "$([int]$_.ms) ms" } else { 'sistema' } }) -join ', ')); $script:pending = @()
    }
    $fps = if ($frames.Count -gt 5) { [int](1000/(($frames | Measure-Object -Average).Average)) } else { 0 }
    $tray.Text = ("StutterWatch: {0} FPS, {1} tirones" -f $fps, $script:stutters)
  } catch { Log "error interno: $_" }
})
Log "INICIO v3 (deteccion automatica de juego). CSV: $Csv. Router: $gw"
$tray.ShowBalloonTip(4000,'StutterWatch activo','Detecto solo el juego que abras. Clic derecho en el icono > Grabar fotogramas para medir FPS.','Info')
$timer.Start()
[Windows.Forms.Application]::Run()
$tray.Dispose()


