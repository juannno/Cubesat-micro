# Evidencias de compilación y pruebas

Este registro distingue las compilaciones y verificaciones observadas de la actualización de estado comunicada por el equipo. Las placas se identifican por función; sus direcciones MAC no se incluyen en el repositorio.

## Resultados confirmados

| Módulo | Prueba | Resultado | Alcance |
|---|---|---|---|
| Verificación estática | `tools/run_static_tests.ps1` | 10 aprobadas, 0 fallidas | Revisa patrones del código y cálculo del periodo; no ejecuta hardware. |
| PIC16F887 | Ensamblar con MPASM 5.87 | 0 errores; HEX generado localmente | Esta evidencia conserva el resultado de compilación observado. El equipo informa que las pruebas modulares del PIC también se completaron. MPASM emitió mensajes 302 de bancos. El HEX no se incluye. |
| ESP32 CubeSat | Build y Upload por PlatformIO | `SUCCESS` en COM4 | Firmware compilado y cargado en la placa de prueba. |
| ESP32 estación | Build y Upload por PlatformIO | `SUCCESS` en COM5 | Firmware compilado y cargado en la placa de prueba. |
| Estación → ESP-NOW → CubeSat | Enviar `1` y `2` desde COM5 | El CubeSat mostró `comando recibido: 1` y `comando recibido: 2` | Prueba de recepción de comandos confirmada por el usuario con ambos monitores serie abiertos. |
| Estación | Inicio del monitor serie | En una sesión se observó el encabezado CSV | El equipo informa que después completó las pruebas de recepción de telemetría; no se adjuntan registros adicionales de esa prueba en esta copia. |
| Pruebas modulares del proyecto | Requisitos C1–C10, X1, GS1 y D1–D6 | El equipo informa que las pruebas están completas y que los requisitos se cumplen. | Resultado consolidado informado por el equipo; esta copia no contiene bitácoras, lecturas ni capturas detalladas para cada caso. |

## Estado actual del proyecto

- Según el estado informado por el equipo, las pruebas funcionales por módulo y la verificación de requisitos se completaron.
- La única actividad pendiente del proyecto es montar físicamente el prototipo final.
- No se inventan valores de medición ni capturas. Si se requieren evidencias instrumentales para la entrega, deben anexarse los registros originales de las pruebas realizadas.

## Nota de coherencia del código fuente

Los archivos fuente disponibles en esta copia todavía contienen comentarios que indican que los sensores I²C se dejan en cero o para una etapa posterior. Por tanto, deben reemplazarse por la versión final usada en las pruebas antes de publicar este repositorio como código completo.

## Cómo repetir las comprobaciones estáticas

Desde la raíz del repositorio, en PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tools\run_static_tests.ps1"
```

Para volver a compilar los ESP32, ejecuta `pio run` desde `cubesat_radio` y desde `ground_station`. Para cargar, añade el puerto de la placa, por ejemplo `pio run -t upload --upload-port COM4`.

