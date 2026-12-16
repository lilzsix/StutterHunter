# Changelog

## 0.6.3
- No deja lanzar dos grabaciones a la vez (se peleaban y ninguna grababa).
- Si el programa se cierra sin usar Salir, lo avisa y lo anota al volver a abrirlo.
- Los "ciclo lento" indican en que paso se va el tiempo.

## 0.6.2
- Corrige que la ventana **Arreglar problemas** quedaba invisible cuando el programa se arrancaba oculto (por ejemplo tras actualizarse).
- Prueba nueva `tests/Test-Window.ps1`.

## 0.6.1
- Corrige el reinicio tras actualizar (los archivos se instalaban pero el programa no se volvia a abrir y avisaba de un error).
- Cerrar programas solo lista apps con ventana y nunca fuerza el cierre.
- Prueba nueva `tests/Test-Update.ps1`.

## 0.6.0
- Ventana **Arreglar problemas**: botones para cerrar programas, quitarlos del inicio de Windows, plan de energia y grabacion de Xbox (con confirmacion y **Deshacer**), atajos a ajustes de Windows y consejos segun lo detectado.
- Prueba nueva `tests/Test-Fixes.ps1`.

## 0.5.0
- Cada causa detectada trae su **solucion** (que hacer): se muestra en el aviso, en el registro (`Solucion:`) y en una tabla del informe.
- El sondeo de StutterHunter (WmiPrvSE) y PowerShell ya no se acusan como "otro programa", y el propio juego tampoco.

## 0.4.1
- Actualización: al abrir (y cada 24 h, solo si no hay juego en marcha) compara `VERSION` con GitHub; si hay una nueva, pregunta y reemplaza los archivos del programa, guardando copia en `backup\`. Menú **Buscar actualizaciones**; se desactiva con `"autoUpdate": false` en config.json.

## 0.4.0
- Nuevo botón **Parar grabación de fotogramas** en el menú (`Parar-Grabacion.ps1` + señal `stop.flag`).

## 0.3.3
- Corrige un bucle del grabador: si PresentMon fallaba al arrancar se relanzaba sin parar creando miles de archivos vacíos. Ahora hay pausa entre trozos, se detiene tras 3 fallos seguidos y tiene un tope total (`grabar.template.cmd`).
- Prueba nueva `tests/Test-Recorder.ps1`.

## 0.3.2
- Los fotogramas se graban en trozos de 5 min y los leídos se borran solos: el disco ya no crece.
- README: dónde iniciar el programa y cómo hacer que arranque con Windows.

## 0.3.1
- Corrige el bloqueo del icono y el menu (cursor con la ruedita azul): las consultas a Windows, que tardaban ~1,5 s por ciclo, ahora corren en un hilo aparte.
- Se registra en el log si un ciclo tarda mas de 400 ms.

## 0.3.0
- Overlay opcional de FPS y frametime sobre el juego (menú o `"overlay": true`).
- `Install.ps1`: instalación por usuario con acceso directo en el menú Inicio y desinstalación.
- Una sola copia a la vez (mutex).
- Capturas en el README; prueba de simulación más fiable (`tests/FakeGame.ps1` fuerza el foco).

## 0.2.0
- Nombre nuevo: **StutterHunter**.
- Informe HTML al cerrar el juego, con gráfica, causas frecuentes y comparación con sesiones anteriores (`historial.csv`).
- Arranque con Windows desde el menú (clave `HKCU\...\Run`, reversible).
- `config.json`: `stutterMs`, `sound`, `ignore`.
- Lectura de uso de GPU en AMD/Intel vía contadores de Windows (sin probar).
- Causas más claras: antivirus, Windows Update, indexado.
- Prueba de simulación (`tests/Test-Simulation.ps1`) y CI de sintaxis.

## 0.1.0
- Detección automática del juego, avisos con causa probable, descarga verificada de PresentMon.
