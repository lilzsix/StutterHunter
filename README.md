# StutterHunter 🎯

[![CI](https://github.com/lilzsix/StutterHunter/actions/workflows/ci.yml/badge.svg)](https://github.com/lilzsix/StutterHunter/actions/workflows/ci.yml)
![License](https://img.shields.io/badge/license-MIT-blue)
![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)

**ES** · [EN below](#english)

Programa de bandeja para Windows que **detecta solo el juego que abres**, te avisa con una notificación cuando hay un tirón y te dice la **causa probable** (CPU, GPU, VRAM, RAM, disco, drivers, red, otro programa...). Al cerrar el juego genera un **informe HTML** con gráfica.

<p align="center">
  <img src="docs/report.png" width="430" alt="Informe de la partida">
  &nbsp;
  <img src="docs/overlay.png" width="230" alt="Overlay de FPS">
</p>
<p align="center"><sub>Capturas de una prueba con datos simulados: informe de la partida y overlay. Los avisos usan las notificaciones de Windows.</sub></p>

## Qué vigila
| Área | Qué mira |
|---|---|
| **Fotogramas** | Frametime de cada fotograma con [PresentMon](https://github.com/GameTechDev/PresentMon) de Intel; avisa de los picos (por defecto ≥ 40 ms y 4× la media) |
| **CPU** | Uso total, núcleo más cargado (juegos limitados por un hilo) y bajadas de frecuencia |
| **GPU** | Uso; con Nvidia además temperatura, VRAM y frenado por temperatura/energía |
| **RAM / disco** | Poca RAM libre, Windows paginando, cola de disco |
| **Drivers** | Latencia DPC / interrupciones |
| **Red** | Ping y pérdida a tu router y a internet (distingue fallo local de fallo del operador) |
| **Otros programas** | Quién se come la CPU: antivirus escaneando, Windows Update, indexado... |

## Cómo detecta el juego
El programa en primer plano que dibuja fotogramas (según PresentMon) o está a pantalla completa. Navegadores, launchers, Discord, etc. están en una lista de ignorados; añade más desde el menú del icono.

## Instalación
Descarga el repositorio y ejecuta (sin administrador):
```powershell
powershell -ExecutionPolicy Bypass -File Install.ps1
```
Instala en `%LOCALAPPDATA%\StutterHunter` y crea un acceso directo en el menú Inicio. Para quitarlo: `Install.ps1 -Uninstall` (con `-KeepData` conserva tus informes). También puedes usarlo sin instalar, con `Iniciar StutterHunter.bat`.

## Uso
1. Abre **StutterHunter** desde el menú Inicio (o `Iniciar StutterHunter.bat`). Aparece un icono en la bandeja.
2. **Clic derecho → Grabar fotogramas.** Pide permiso de administrador (PresentMon lo necesita para leer eventos ETW); la primera vez ofrece descargar PresentMon y verifica su SHA-256.
3. Juega. Si hay un tirón recibes una notificación con la causa. Todo queda en `registro-AAAA-MM-DD.log`.
4. Al cerrar el juego se crea `informe-<juego>-<fecha>.html` con FPS medios, 1 % low, gráfica, causas más frecuentes y comparación con tus últimas sesiones (`historial.csv`).

Sin grabar fotogramas sigue vigilando PC y red, pero no ve el frametime.

**Soluciones:** junto a cada causa el aviso, el registro y el informe dicen que hacer (cerrar un programa, bajar un ajuste, exclusion del antivirus, cable de red...).

**Arreglar problemas:** clic derecho > *Arreglar problemas...* (o clic en el aviso, fuera del juego). *Arreglar* aplica el cambio tras confirmar y se puede deshacer (salvo cerrar programas); *Abrir* te lleva al ajuste de Windows; el resto son consejos. No toca antivirus, anticheats ni procesos de Windows.

**Actualizaciones:** al abrirse (y una vez al día, sin juego en marcha) consulta GitHub; si hay versión nueva te pregunta antes de instalarla. También en el menú: *Buscar actualizaciones*. Para desactivarlo: `"autoUpdate": false` en `config.json`.

**Parar la grabación:** clic derecho → **Parar grabación de fotogramas** (acepta el aviso de Windows, porque PresentMon corre con administrador). Salir de StutterHunter no para PresentMon.

### ¿Dónde lo inicio? ¿Y que arranque con Windows?
- **Manual:** busca **StutterHunter** en el menú Inicio (o `Iniciar StutterHunter.bat` si no lo instalaste).
- **Automático:** clic derecho en el icono → **Arrancar con Windows** (se puede quitar igual). El programa se queda en la bandeja; la grabación de fotogramas sí hay que activarla en cada sesión del PC porque pide permiso de administrador.

### Espacio en disco
El programa instalado ocupa ~1 MB. Los fotogramas se graban en trozos de 5 minutos (`frames-N.csv`) y los ya leídos se borran solos, así que el disco no crece aunque juegues horas. Informes, historial y registros son de unos pocos KB.

### Menú del icono
Grabar fotogramas · Parar grabación · Ignorar un programa · Ver registro · Ver último informe · Abrir configuración · Overlay de FPS · Arrancar con Windows · Salir

### Configuración (`config.json`)
| Clave | Por defecto | Qué hace |
|---|---|---|
| `stutterMs` | `40` | Milisegundos mínimos de un fotograma para contarlo como tirón |
| `sound` | `false` | Reproduce un sonido al avisar |
| `overlay` | `false` | Ventanita de FPS y frametime sobre el juego (solo en ventana o sin bordes; el ratón la atraviesa) |
| `ignore` | `[]` | `.exe` que no son juegos |

## Requisitos y límites
- Windows 10/11 y PowerShell 5.1.
- Temperatura, VRAM y frenado de GPU solo con Nvidia (`nvidia-smi`). Con AMD/Intel solo se lee el uso de GPU, vía contadores de Windows (**sin probar en hardware AMD/Intel**; se agradecen reportes).
- No mide la temperatura de la CPU ni la compilación de shaders (sale como "ninguna causa clara en el PC").
- El overlay no se ve en juegos a pantalla completa exclusiva; usa "ventana sin bordes".
- No se inyecta en los juegos: solo lee eventos de Windows (ETW) y contadores del sistema.

## Privacidad
Todo se queda en tu PC. Lo único que sale a la red son los pings a tu router y a `1.1.1.1`, y la descarga opcional de PresentMon desde su GitHub oficial.

## Pruebas
```powershell
powershell -STA -ExecutionPolicy Bypass -File tests\Test-Simulation.ps1
```
`tests\Test-Recorder.ps1` prueba el grabador con un PresentMon falso (se detiene solo si falla 3 veces seguidas, graba trozos si funciona y se para con la señal de parada).

`Test-Simulation.ps1` simula un juego a pantalla completa con un tirón y comprueba detección, aviso, informe, borrado de trozos viejos y que no haya errores internos (muestra una ventana negra ~25 s; no uses el PC mientras corre).

## Hoja de ruta
Publicar en winget · temperatura de CPU · soporte completo AMD/Intel · overlay en pantalla completa exclusiva.

## Licencia
MIT. PresentMon es de Intel y tiene su propia licencia; no se incluye en este repositorio.

---

## English

Windows tray app that **auto-detects the game you launch**, notifies you when it stutters and tells you the **likely cause** (CPU, GPU, VRAM, RAM, disk, drivers, network, another program...). When the game closes it writes an **HTML report** with a frametime chart.

**Watches:** per-frame frametime (via Intel's [PresentMon](https://github.com/GameTechDev/PresentMon)), total and single-core CPU load and clock drops, GPU load (plus temperature/VRAM/throttling on Nvidia), low RAM and paging, disk queue, DPC/interrupt latency, ping and packet loss to your router and the internet, and other programs eating CPU (antivirus, Windows Update...).

**Game detection:** the foreground program that presents frames (per PresentMon) or runs fullscreen. Browsers, launchers, Discord, etc. are ignored; add more from the tray menu.

**Install:** `powershell -ExecutionPolicy Bypass -File Install.ps1` (per-user, no admin; adds a Start menu shortcut; `-Uninstall` removes it).

**Usage:** open StutterHunter, tray icon → right click → *Grabar fotogramas* (record frames; asks for admin, offers to download PresentMon the first time and verifies its SHA-256). Alerts are shown as notifications and logged to `registro-YYYY-MM-DD.log`; reports are saved as `informe-<game>-<date>.html`; history in `historial.csv`. Settings live in `config.json` (`stutterMs`, `sound`, `overlay`, `ignore`). Optional FPS/frametime overlay for windowed or borderless games.

**Limits:** Windows 10/11, PowerShell 5.1; GPU temperature/VRAM need Nvidia (AMD/Intel: GPU load only, untested); no CPU temperature or shader-compilation detection; the overlay is hidden by exclusive fullscreen. It does not inject into games.

**Privacy:** everything stays local; the only network traffic is pings to your router and `1.1.1.1`, plus the optional PresentMon download.

License: MIT. PresentMon is Intel's and is not included here.
