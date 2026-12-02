# Firmware del CubeSat 1U

Este repositorio contiene los archivos fuente y de configuración del proyecto CubeSat 1U, junto con su documentación. Según el estado informado por el equipo, las pruebas modulares se completaron y los requisitos se consideran satisfechos; la actividad pendiente del proyecto es el montaje físico del prototipo final. Este estado declarado se resume en `EVIDENCIAS.md` y en el informe de segunda entrega.

**Nota sobre esta copia del código:** los fuentes disponibles aquí no coinciden todavía con ese estado declarado. El ASM del PIC señala que los sensores I²C se envían en cero y el firmware de radio deja la conversión de sensores para una etapa posterior. Esta carpeta debe sincronizarse con la versión final del código antes de presentarse como repositorio de código completo.

## Estructura

- `pic/cubesat_pic_etapa1.asm`: firmware MPASM. Lee batería, genera la trama UART de 36 bytes cada 250 ms, activa la baliza y acepta comandos validados para encender LEDs de despliegue simulados.
- `cubesat_radio/`: ESP32 que lee UART, convierte la batería y envía un paquete ESP-NOW de 62 bytes.
- `ground_station/`: ESP32 receptor, salida CSV por USB y envío de comandos con `1` o `2` en el monitor serie.
- `SEGUNDA_ENTREGA_CUBESAT.docx`: informe técnico de avance para la segunda entrega. Los HEX y demás productos de compilación se generan localmente y no se versionan.
- `tools/verify_contract.py`: verificaciones estáticas de los tamaños, periodo, UART, ESP-NOW y protocolo de comandos.
- `tools/run_static_tests.ps1`: ejecuta 10 comprobaciones estáticas desde PowerShell sin instalar Python.
- `TEST_PLAN.md`: secuencia de pruebas por módulo, estímulos, resultados esperados y criterios de rechazo.
- `GUIA_DEMO_PASO_A_PASO.md`: instrucciones para ejecutar las pruebas y mostrar avances.
- `EVIDENCIAS.md`: registro de compilaciones observadas y del estado modular informado por el equipo.

## Configuración y carga

1. Enciende cada ESP32 y copia su MAC impresa por el monitor serie.
2. En `cubesat_radio/src/main.cpp`, reemplaza `MAC_ESTACION` por la MAC de la estación.
3. En `ground_station/src/main.cpp`, reemplaza `MAC_CUBESAT` por la MAC del ESP32 del CubeSat.
4. Compila y carga cada carpeta ESP32 con PlatformIO (`pio run -t upload`). Abre el monitor serie a 115200 baudios.
5. Compila el archivo ASM con MPASM para PIC16F887 y programa el HEX resultante. El PIC usa oscilador interno a 8 MHz.
6. Conecta PIC RC6/TX a ESP32 GPIO16/RX2, PIC RC7/RX a ESP32 GPIO17/TX2 y une las tierras. La UART es 115200, 8N1.
7. Para probar despliegue simulado, escribe `1` o `2` en el monitor de la estación. El ESP32 envía un byte; el radio lo encapsula como `CC, comando, ~comando` para el PIC. RD1 y RD2 quedan activos hasta reinicio.

Las direcciones MAC se dejan como ceros en el repositorio. Configura localmente la MAC de la estación en `cubesat_radio/src/main.cpp` (`MAC_ESTACION`) y la del CubeSat en `ground_station/src/main.cpp` (`MAC_CUBESAT`) antes de cargar los ESP32. El código muestra un aviso mientras falte configurar una dirección.

Conecta el buzzer a RD0 mediante transistor y los LEDs simulados a RD1/RD2 con sus resistencias. No conectes motores o servos directamente a los pines del PIC. La referencia del ADC es 3,0 V en RA3/VREF+; confirma que VDD sea superior a VREF+ y que la entrada RA0 nunca supere VREF+.

## Estado frente a los requisitos del Excel

| Requisito | Estado del paquete |
|---|---|
| C1–C10 | Marcados como cumplidos según el estado de pruebas modulares informado por el equipo. Esta copia no adjunta registros de medición por requisito. |
| X1, GS1 | Enlace y visualización considerados aprobados en las pruebas modulares informadas por el equipo. |
| D1–D6 | Marcados como cumplidos según el estado informado por el equipo. |

El Excel contiene 18 requisitos. El equipo informa que la verificación modular está completa y que solo falta montar físicamente el prototipo final. Los registros detallados de las pruebas deben conservarse como anexos del equipo; no se agregan valores medidos ni capturas que no estén disponibles en esta copia.

## Verificación realizada

- MPASM 5.87 ensambló el PIC16F887 y produjo el HEX localmente, sin errores; emitió mensajes 302 de bancos de registros. El HEX y los listados se excluyen del repositorio porque solo se entregan fuentes y configuración.
- `tools/verify_contract.py` y `tools/run_static_tests.ps1` comprueban invariantes estáticas del protocolo; el resultado de 10 aprobadas y 0 fallidas no sustituye las pruebas modulares reportadas por el equipo.
- Los dos proyectos ESP32 compilaron y se cargaron con PlatformIO en las placas usadas para la prueba.
- El equipo informa que las pruebas modulares de comunicación, sensores, adquisición, comandos y visualización se completaron.
- La actividad pendiente declarada es el montaje físico del prototipo final. Los fuentes en esta copia necesitan sincronizarse con la versión final antes de publicar el repositorio como código completo.
- El registro por módulo está en `EVIDENCIAS.md`; el procedimiento reproducible está en `TEST_PLAN.md`.

