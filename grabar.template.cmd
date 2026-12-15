@echo off
setlocal enabledelayedexpansion
rem Grabador de fotogramas: trozos de __SECONDS__ s en frames-N.csv. Se detiene solo si PresentMon falla 3 veces seguidas o si existe stop.flag.
del "__DIR__\frames-*.csv" "__DIR__\frametimes.csv" "__DIR__\stop.flag" >nul 2>&1
del "__DIR__\presentmon-err.txt" >nul 2>&1
set N=100000
set FAIL=0
:loop
if exist "__DIR__\stop.flag" goto end
set /a N+=1
"__DIR__\PresentMon.exe" --stop_existing_session __EXCLUDES__ --output_stdout --no_console_stats --v1_metrics --timed __SECONDS__ --terminate_after_timed > "__DIR__\frames-!N!.csv" 2>> "__DIR__\presentmon-err.txt"
if exist "__DIR__\stop.flag" goto end
if errorlevel 1 (set /a FAIL+=1) else (set FAIL=0)
if !FAIL! GEQ 3 goto end
if !N! GEQ 100400 goto end
ping -n 3 127.0.0.1 >nul
goto loop
:end
