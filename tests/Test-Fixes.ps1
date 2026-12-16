# Prueba de los arreglos sin tocar el PC: carga solo las funciones del script y usa claves de registro de prueba.
param([string]$Shot = '')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$root = Split-Path -Parent $PSScriptRoot
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'StutterHunter.ps1'),[ref]$null,[ref]$null)
$names = 'Get-Undo','Add-Undo','Get-HeavyApps','Close-App','Get-StartupApps','Disable-Startup','Disable-GameDvr','Undo-Fixes','Get-FixCatalog','New-FixForm'
$ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ? { $names -contains $_.Name } | % { . ([scriptblock]::Create($_.Extent.Text)) }
function Log($m) {}
$ast.FindAll({ $args[0] -is [Management.Automation.Language.AssignmentStatementAst] -and $args[0].Left.Extent.Text -eq '$script:protected' }, $true) | % { . ([scriptblock]::Create($_.Extent.Text)) }
$tmp = Join-Path $env:TEMP ('sh-fix-' + [guid]::NewGuid().ToString('N').Substring(0,8)); New-Item -ItemType Directory $tmp | Out-Null
$key = 'HKCU:\Software\StutterHunterTest'
Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue
$script:runPath = "$key\Run"; $script:approvedPath = "$key\Approved"; $script:undoPath = Join-Path $tmp 'arreglos.json'
$script:dvrPaths = @(,@("$key\Dvr",'AppCaptureEnabled'))
New-Item $script:runPath -Force | Out-Null; New-Item $script:approvedPath -Force | Out-Null
foreach ($n in 'AppUno','AppDos','StutterHunter') { New-ItemProperty $script:runPath -Name $n -Value 'x.exe' | Out-Null }
New-ItemProperty $script:approvedPath -Name AppDos -PropertyType Binary -Value ([byte[]](2,0,0,0,0,0,0,0,0,0,0,0)) | Out-Null

$before = @(Get-StartupApps) | Sort-Object
Disable-Startup AppUno; Disable-Startup AppDos; Disable-GameDvr
$after = @(Get-StartupApps)
$undone = Undo-Fixes
$restored = @(Get-StartupApps) | Sort-Object
$heavy = @(Get-HeavyApps)
$ok = [ordered]@{
  'lista inicio sin StutterHunter'   = ($before -join ',') -eq 'AppDos,AppUno'
  'desactiva programas del inicio'   = $after.Count -eq 0
  'deshacer los reactiva'            = ($restored -join ',') -eq 'AppDos,AppUno' -and $undone -eq 3
  'deshacer quita valores nuevos'    = $null -eq (Get-ItemProperty "$key\Dvr" -ErrorAction SilentlyContinue).AppCaptureEnabled
  'no ofrece cerrar lo protegido'    = -not @($heavy | ? { $_.name -match $script:protected }).Count
  'solo programas con ventana'       = -not @($heavy | ? { -not @(Get-Process -Name $_.name -ErrorAction SilentlyContinue | ? { $_.MainWindowHandle -ne 0 }).Count }).Count
  'protege anticheats y Windows'     = -not @('csrss','dwm','svchost','explorer','MsMpEng','EasyAntiCheat_EOS','BEService','vgc','EAAntiCheat.GameService' | ? { $_ -notmatch $script:protected }).Count
}
$script:curGame = ''; $script:seen = @{ ram=@{text='poca RAM libre (900 MB)';fix='Cierra programas.'}; temp=@{text='GPU muy caliente (86 C)';fix='Limpia el polvo, mejora la ventilacion o limita los FPS.'} }
$f = New-FixForm; $f.ShowInTaskbar = $false; $f.StartPosition = 'Manual'; $f.Location = '-2000,-2000'; $f.Show(); [Windows.Forms.Application]::DoEvents()
$ok['la ventana se construye'] = $f.Controls[0].Controls.Count -ge 6
if ($Shot) { $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height); $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0,0,$f.Width,$f.Height))); $bmp.Save($Shot) }
$f.Close()
$ok.GetEnumerator() | % { '{0,-34} {1}' -f $_.Key, $(if ($_.Value) { 'OK' } else { 'FALLO' }) }
Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($ok.Values -contains $false) { exit 1 }
