# StutterHunter ðŸŽ¯

[![CI](https://github.com/lilzsix/StutterHunter/actions/workflows/ci.yml/badge.svg)](https://github.com/lilzsix/StutterHunter/actions/workflows/ci.yml)
![License](https://img.shields.io/badge/license-MIT-blue)
![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)

**ES** Â· [EN below](#english)

Programa de bandeja para Windows que **detecta solo el juego que abres**, te avisa con una notificaciÃ³n cuando hay un tirÃ³n y te dice la **causa probable** (CPU, GPU, VRAM, RAM, disco, drivers, red, otro programa...). Al cerrar el juego genera un **informe HTML** con grÃ¡fica.

## QuÃ© vigila
| Ãrea | QuÃ© mira |
|---|---|
| **Fotogramas** | Frametime de cada fotograma con [PresentMon](https://github.com/GameTechDev/PresentMon) de Intel; avisa de los picos (por defecto â‰¥ 40 ms y 4Ã— la media) |
| **CPU** | Uso total, nÃºcleo mÃ¡s cargado (juegos limitados por un hilo) y bajadas de frecuencia |
| **GPU** | Uso; con Nvidia ademÃ¡s temperatura, VRAM y frenado por temperatura/energÃ­a |
| **RAM / disco** | Poca RAM libre, Windows paginando, cola de disco |
| **Drivers** | Latencia DPC / interrupciones |
| **Red** | Ping y pÃ©rdida a tu router y a internet (distingue fallo local de fallo del operador) |
| **Otros programas** | QuiÃ©n se come la CPU: antivirus escaneando, Windows Update, indexado... |

## CÃ³mo detecta el juego
El programa en primer plano que dibuja fotogramas (segÃºn PresentMon) o estÃ¡ a pantalla completa. Navegadores, launchers, Discord, etc. estÃ¡n en una lista de ignorados; aÃ±ade mÃ¡s desde el menÃº del icono.

## Uso
1. Doble clic en `Iniciar StutterHunter.bat` (o `powershell -STA -File StutterHunter.ps1`).
2. Icono en la bandeja â†’ **clic derecho â†’ Grabar fotogramas**. Pide permiso de administrador (PresentMon lo necesita para leer eventos ETW); la primera vez ofrece descargar PresentMon y verifica su SHA-256.
3. Juega. Si hay un tirÃ³n recibes una notificaciÃ³n con la causa. Todo queda en `registro-AAAA-MM-DD.log`.
4. Al cerrar el juego se crea `informe-<juego>-<fecha>.html` con FPS medios, 1 % low, grÃ¡fica, causas mÃ¡s frecuentes y comparaciÃ³n con tus Ãºltimas sesiones (`historial.csv`).

Sin grabar fotogramas sigue vigilando PC y red, pero no ve el frametime.

### MenÃº del icono
Grabar fotogramas Â· Ignorar un programa Â· Ver registro Â· Ver Ãºltimo informe Â· Abrir configuraciÃ³n Â· Arrancar con Windows Â· Salir

### ConfiguraciÃ³n (`config.json`)
| Clave | Por defecto | QuÃ© hace |
|---|---|---|
| `stutterMs` | `40` | Milisegundos mÃ­nimos de un fotograma para contarlo como tirÃ³n |
| `sound` | `false` | Reproduce un sonido al avisar |
| `ignore` | `[]` | `.exe` que no son juegos |

## Requisitos y lÃ­mites
- Windows 10/11 y PowerShell 5.1.
- Temperatura, VRAM y frenado de GPU solo con Nvidia (`nvidia-smi`). Con AMD/Intel solo se lee el uso de GPU, vÃ­a contadores de Windows (**sin probar en hardware AMD/Intel**; se agradecen reportes).
- No mide la temperatura de la CPU ni la compilaciÃ³n de shaders (sale como "ninguna causa clara en el PC").
- No se inyecta en los juegos: solo lee eventos de Windows (ETW) y contadores del sistema.

## Privacidad
Todo se queda en tu PC. Lo Ãºnico que sale a la red son los pings a tu router y a `1.1.1.1`, y la descarga opcional de PresentMon desde su GitHub oficial.

## Pruebas
`powershell -STA -File tests\Test-Simulation.ps1` simula un juego a pantalla completa con un tirÃ³n y comprueba detecciÃ³n, aviso e informe (muestra una ventana negra ~25 s).

## Hoja de ruta
Overlay opcional en pantalla Â· instalador / winget Â· temperatura de CPU Â· soporte completo AMD/Intel.

## Licencia
MIT. PresentMon es de Intel y tiene su propia licencia; no se incluye en este repositorio.

---

## English

Windows tray app that **auto-detects the game you launch**, notifies you when it stutters and tells you the **likely cause** (CPU, GPU, VRAM, RAM, disk, drivers, network, another program...). When the game closes it writes an **HTML report** with a frametime chart.

**Watches:** per-frame frametime (via Intel's [PresentMon](https://github.com/GameTechDev/PresentMon)), total and single-core CPU load and clock drops, GPU load (plus temperature/VRAM/throttling on Nvidia), low RAM and paging, disk queue, DPC/interrupt latency, ping and packet loss to your router and the internet, and other programs eating CPU (antivirus, Windows Update...).

**Game detection:** the foreground program that presents frames (per PresentMon) or runs fullscreen. Browsers, launchers, Discord, etc. are ignored; add more from the tray menu.

**Usage:** run `Iniciar StutterHunter.bat`, then tray icon â†’ right click â†’ *Grabar fotogramas* (record frames; asks for admin, offers to download PresentMon the first time and verifies its SHA-256). Alerts are shown as notifications and logged to `registro-YYYY-MM-DD.log`; reports are saved as `informe-<game>-<date>.html`; history in `historial.csv`. Settings live in `config.json` (`stutterMs`, `sound`, `ignore`).

**Limits:** Windows 10/11, PowerShell 5.1; GPU temperature/VRAM need Nvidia (AMD/Intel: GPU load only, untested); no CPU temperature or shader-compilation detection. It does not inject into games.

**Privacy:** everything stays local; the only network traffic is pings to your router and `1.1.1.1`, plus the optional PresentMon download.

License: MIT. PresentMon is Intel's and is not included here.

