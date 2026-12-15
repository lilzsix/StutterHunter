# StutterWatch

**ES** · [EN below](#english)

Programa de bandeja para Windows que **detecta solo el juego que abres** y te avisa con una notificación cuando hay un tirón, diciéndote la **causa probable** (CPU, GPU, VRAM, RAM, disco, drivers, red, otro programa...).

## Qué vigila
- **Frametime** de cada fotograma (con [PresentMon](https://github.com/GameTechDev/PresentMon) de Intel): avisa de los fotogramas muy por encima de lo normal (≥ 50 ms).
- **CPU:** total, núcleo más cargado (juegos limitados por un hilo) y bajada de frecuencia.
- **GPU (Nvidia):** uso, temperatura, VRAM y frenado por temperatura/energía.
- **RAM y disco:** poca RAM libre, Windows paginando, cola de disco.
- **Drivers:** latencia DPC / interrupciones.
- **Red:** ping a tu router y a internet, y pérdida de paquetes (distingue fallo local de fallo del operador).
- **Otros programas** que se comen la CPU mientras juegas.

## Cómo detecta el juego
El programa en primer plano que dibuja fotogramas (según PresentMon) o está a pantalla completa. Navegadores, launchers, Discord, etc. están en una lista de ignorados; puedes añadir más desde el menú del icono.

## Uso
1. Doble clic en `Iniciar StutterWatch.bat` (o `powershell -STA -File StutterWatch.ps1`).
2. Aparece un icono en la bandeja. **Clic derecho → Grabar fotogramas** (pide permiso de administrador una vez por sesión; la primera vez ofrece descargar PresentMon y verifica su hash SHA-256).
3. Juega. Si hay un tirón recibes una notificación con la causa. Todo queda en `registro-AAAA-MM-DD.log`.

Sin la grabación de fotogramas sigue vigilando PC y red, pero no ve el frametime.

## Requisitos y límites
- Windows 10/11 y PowerShell 5.1.
- Lectura de GPU, VRAM y temperatura solo con Nvidia (`nvidia-smi`) por ahora.
- No mide la temperatura de la CPU ni la compilación de shaders (sale como "ninguna causa clara en el PC").
- No se inyecta en los juegos: solo lee eventos de Windows (ETW) y contadores del sistema.

## Privacidad
Todo se queda en tu PC. Lo único que sale a la red son los pings a tu router y a `1.1.1.1`, y la descarga opcional de PresentMon desde su GitHub oficial.

## Ideas / hoja de ruta
Soporte AMD e Intel, informe de la partida con gráfica, overlay opcional, historial por juego, arranque con Windows, instalador.

## Licencia
MIT. PresentMon es de Intel y tiene su propia licencia; no se incluye en este repositorio.

---

## English

Windows tray app that **auto-detects the game you launch** and notifies you when it stutters, telling you the **likely cause** (CPU, GPU, VRAM, RAM, disk, drivers, network, another program...).

**Watches:** per-frame frametime (via Intel's [PresentMon](https://github.com/GameTechDev/PresentMon)), total and single-core CPU load and clock drops, Nvidia GPU load/temperature/VRAM/throttling, low RAM and paging, disk queue, DPC/interrupt latency, ping and packet loss to your router and the internet, and other programs eating CPU.

**Game detection:** the foreground program that presents frames (per PresentMon) or runs fullscreen. Browsers, launchers, Discord, etc. are ignored; add more from the tray menu.

**Usage:** run `Iniciar StutterWatch.bat`, then tray icon → right click → *Record frames* (asks for admin; offers to download PresentMon the first time and verifies its SHA-256). Alerts show as notifications and are logged to `registro-YYYY-MM-DD.log`.

**Limits:** Windows 10/11, PowerShell 5.1; GPU metrics need Nvidia; no CPU temperature or shader-compilation detection. It does not inject into games.

**Privacy:** everything stays local; the only network traffic is pings to your router and `1.1.1.1`, plus the optional PresentMon download.

License: MIT. PresentMon is Intel's and is not included here.
