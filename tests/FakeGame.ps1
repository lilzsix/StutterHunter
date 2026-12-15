# Ventana negra a pantalla completa que hace de "juego" en las pruebas. Se cierra sola.
param([int]$Seconds = 22)
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;using System.Runtime.InteropServices;
public class FGT{[DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")]public static extern void keybd_event(byte k,byte s,uint f,UIntPtr e);}
"@
$f = New-Object Windows.Forms.Form
$f.FormBorderStyle = 'None'; $f.WindowState = 'Maximized'; $f.TopMost = $true; $f.BackColor = 'Black'
$f.Add_Shown({
  [FGT]::keybd_event(0x12,0,0,[UIntPtr]::Zero); [FGT]::keybd_event(0x12,0,2,[UIntPtr]::Zero)   # pulsar/soltar ALT permite robar el foco
  [void][FGT]::SetForegroundWindow($f.Handle); $f.Activate() })
$x = New-Object Windows.Forms.Timer; $x.Interval = $Seconds * 1000; $x.Add_Tick({ $f.Close() }); $x.Start()
[Windows.Forms.Application]::Run($f)
