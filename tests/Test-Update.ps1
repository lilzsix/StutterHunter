# Prueba del actualizador: descarga desde una carpeta local (file://) y comprueba archivos, copia y reinicio.
$root = Split-Path -Parent $PSScriptRoot
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'StutterHunter.ps1'),[ref]$null,[ref]$null)
$ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq 'Apply-Update' }, $true) | % { . ([scriptblock]::Create($_.Extent.Text)) }
$tmp = Join-Path $env:TEMP ('sh-updtest-' + [guid]::NewGuid().ToString('N').Substring(0,8))
$src = Join-Path $tmp 'src'; $dir = Join-Path $tmp 'instalado'; New-Item -ItemType Directory $src,$dir | Out-Null
foreach ($f in 'StutterHunter.ps1','grabar.template.cmd','Parar-Grabacion.ps1') { Copy-Item (Join-Path $root $f) $src; Set-Content (Join-Path $dir $f) 'viejo' }
$updBase = ([Uri]($src + '\')).AbsoluteUri
# sustitutos: WebClient real no admite '?' en file://, y no queremos lanzar nada de verdad
function New-Object { param([Parameter(Position=0)]$TypeName,[Parameter(Position=1)]$ArgumentList)
  if ($TypeName -eq 'Net.WebClient') {
    $o = [pscustomobject]@{ Headers = @{} }
    $o | Add-Member ScriptMethod DownloadFile { param($u,$d) Copy-Item ([Uri]($u -replace '\?.*$','')).LocalPath $d } -PassThru
  } else { Microsoft.PowerShell.Utility\New-Object $TypeName $ArgumentList }
}
$script:launched = $null; $script:exited = $false; $script:log = @()
function Start-Process { param([Parameter(Position=0)]$FilePath, $ArgumentList, $WindowStyle) $script:launched = @($ArgumentList) }
function Log($m) { $script:log += $m }
$mExit = [pscustomobject]@{} | Add-Member ScriptMethod PerformClick { $script:exited = $true } -PassThru
Add-Type -AssemblyName System.Windows.Forms
Apply-Update '9.9.9'
$cmd = if ($script:launched -and $script:launched.Count -eq 3) { [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:launched[2])) } else { '' }
$ok = [ordered]@{
  'reemplaza los archivos'        = (Get-Content (Join-Path $dir 'StutterHunter.ps1') -Raw).Length -gt 1000
  'guarda copia en backup'        = (Get-Content (Join-Path $dir 'backup\StutterHunter.ps1') -Raw).Trim() -eq 'viejo'
  'relanza el programa instalado' = $cmd -like "*Start-Process powershell*$dir\StutterHunter.ps1*"
  'cierra la copia vieja'         = $script:exited
  'sin errores'                   = -not @($script:log | ? { $_ -like '*fallida*' }).Count
}
$ok.GetEnumerator() | % { '{0,-32} {1}' -f $_.Key, $(if ($_.Value) { 'OK' } else { 'FALLO' }) }
$script:log
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
if ($ok.Values -contains $false) { exit 1 }
