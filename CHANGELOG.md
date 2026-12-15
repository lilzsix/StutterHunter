# Changelog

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
