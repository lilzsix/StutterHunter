# Lanza un proceso oculto igual que el reinicio tras actualizar y comprueba que la ventana de arreglos se VE.
param([switch]$Child)
$root = Split-Path -Parent $PSScriptRoot
if ($Child) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $src = Get-Content (Join-Path $root 'StutterHunter.ps1') -Raw
  . ([scriptblock]::Create([regex]::Match($src,'(?ms)^Add-Type ''[^\r\n]*class WinFix.*?^if \(\$con[^\r\n]*').Value))
  $ast = [Management.Automation.Language.Parser]::ParseInput($src,[ref]$null,[ref]$null)
  $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ? { 'Get-Undo','Get-FixCatalog','New-FixForm','Show-Fixes','Invoke-Fix' -contains $_.Name } | % { . ([scriptblock]::Create($_.Extent.Text)) }
  $dir = $env:TEMP; $script:undoPath = Join-Path $dir 'sh-none.json'; $script:seen = @{}
  Show-Fixes; [Windows.Forms.Application]::DoEvents()
  $v = [WinFix]::IsWindowVisible($script:fixForm.Handle); $script:fixForm.Close()
  if ($v) { exit 0 } else { exit 1 }
}
$p = Start-Process powershell -WindowStyle Hidden -Wait -PassThru -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-STA','-File',"`"$PSCommandPath`"",'-Child'
'{0,-32} {1}' -f 'la ventana se ve', $(if ($p.ExitCode -eq 0) { 'OK' } else { 'FALLO' })
exit $p.ExitCode
