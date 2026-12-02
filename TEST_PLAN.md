# Plan de pruebas modulares

## Flujo usado

El Excel contiene requisitos y bloques de componentes, pero no incluye un diagrama de flujo gráfico. Este plan sigue el flujo de datos que describen el diseño y el firmware:

```text
ADC / sensores → PIC16F887 → UART → ESP32 CubeSat → ESP-NOW → ESP32 estación → CSV
estación (comando) → ESP-NOW → ESP32 CubeSat → UART → PIC → LED de despliegue
```

Según la actualización del equipo, las pruebas funcionales por módulo están completadas. La tabla mantiene los estímulos y resultados esperados como trazabilidad. Los registros originales no se encuentran en esta copia del repositorio; no se añaden mediciones inventadas.

## Preparación de banco

- PIC16F887 a 3,3 V, oscilador interno de 8 MHz, MCLR correctamente polarizado y desacoplo cerca de VDD/VSS.
- Dos ESP32 con sus MAC configuradas en el firmware opuesto; ambos en modo estación y cerca uno del otro.
- UART común a 115200 baudios, 8N1: RC6/TX → GPIO16/RX2; GPIO17/TX2 → RC7/RX; tierras comunes.
- Para ADC, usa una fuente ajustable conectada a través del divisor 4,7 kΩ / 10 kΩ. No permitas que RA0 exceda VREF+ (3,0 V).
- Para órdenes de despliegue, usa LEDs con resistencias en RD1/RD2. No conectes servos directamente al PIC.
- Instrumentos recomendados: monitor serie, multímetro, fuente limitada en corriente y analizador lógico u osciloscopio.

## Casos por módulo

| Orden | Módulo / requisito | Estímulo | Resultado esperado | Criterio de rechazo |
|---:|---|---|---|---|
| 1 | PIC: arranque y baliza (C7) | Energizar el PIC | RD0 se activa; el UART empieza a producir tramas | No hay baliza/señal, pin equivocado o no arranca |
| 2 | PIC: temporizador y contador (C1) | Capturar 10 s de UART | 4 tramas/s, separación nominal 250 ms; contador aumenta 1 por trama y tiempo aumenta 250 ms | Saltos, trama parcial o periodo fuera del límite acordado por el equipo |
| 3 | PIC: ADC de batería (C6) | Aplicar 3,0 V, 3,7 V y 4,2 V a la entrada del divisor; registrar multímetro y CSV | Lectura aumenta monótonamente y queda dentro de ±0,01 V después de calibrar | RA0 supera 3,0 V, lectura no monotónica o error sobre tolerancia |
| 4 | PIC → ESP32: trama UART | Registrar bytes entre ambos módulos | 36 bytes, cabecera AA 55, checksum correcto y ADC en bytes 32–33 | Longitud, cabecera, endianidad o checksum incorrectos |
| 5 | ESP32 CubeSat: analizador UART (C1/D5) | Reproducir una trama válida; luego cambiar un byte sin recalcular checksum | La válida produce un paquete; la corrupta se descarta | Se transmite la trama corrupta o se pierde la válida |
| 6 | ESP32 CubeSat: conversión ADC (C6) | Comparar suma ADC conocida con batería reportada | Promedia 16 muestras y aplica VREF/divisor/calibración | Error sobre tolerancia o valor fuera del rango físico |
| 7 | ESP32 CubeSat: paquete ESP-NOW (D3) | Capturar paquete en estación | 62 bytes, AA 55, campos alineados, checksum válido y longitud ≤250 bytes | Tamaño, offset o checksum incorrecto |
| 8 | Estación: recepción/CSV (GS1) | Enviar paquetes válidos, con tamaño incorrecto y checksum malo | Solo los válidos aparecen bajo el encabezado CSV y conservan contador/tiempo/estado | Un paquete inválido se imprime o se desplazan columnas |
| 9 | Estación → radio → PIC: comando 1 (C2) | Enviar `1`; observar UART con analizador lógico | Radio entrega CC 01 FE; RD1 se activa y estado bit 0 se refleja en la telemetría | Se activa otra salida, comando no llega o estado no coincide |
| 10 | Estación → radio → PIC: comando 2 (C2) | Enviar `2` | Radio entrega CC 02 FD; RD2 se activa y estado bit 1 se refleja en la telemetría | Se activa otra salida, comando no llega o estado no coincide |
| 11 | Radio/PIC: rechazo de comando inválido (C2) | Inyectar comando distinto de 1/2 o complemento incorrecto | No cambia RD1/RD2 ni los bits de estado | Cualquier salida cambia |
| 12 | Integración de enlace (X1/C1) | Operar 2 minutos con MAC reales | Estación recibe telemetría continua y acepta ambos comandos; anotar paquetes perdidos | Reinicios, bloqueo, pérdida sostenida o comandos espurios |
| 13 | BMP390: presión y temperatura (C3/C5) | Sensor conectado a I²C; comparar contra referencia calibrada | Presión con resolución objetivo ≤1 Pa; temperatura con paso objetivo ≤0,1 °C | Sin identificación/respuesta I²C, valores constantes o resolución insuficiente |
| 14 | Cálculo de altitud (C4/D6) | Guardar P0 al encender; aplicar variación de presión conocida alrededor de 82 kPa | Altitud relativa cambia en sentido correcto con paso objetivo 0,1 m | Signo incorrecto, saltos o resolución insuficiente |
| 15 | MPU6050 (C8/C9) | Leer en reposo y girar/inclinar cada eje por separado | Tres ejes responden; resolución objetivo ≤0,1 °/s y ≤0,001 m/s² | Ejes intercambiados, saturados o no responden |
| 16 | QMC5883L (C10) | Girar la placa en el campo terrestre y comparar con referencia | X/Y/Z varían y resolución objetivo ≤1 mG | Datos clavados, saturación o eje/signo incorrecto |
| 17 | Sistema: consumo y montaje (D1/D2) | Medir corriente con fuente de laboratorio; medir dimensiones y masa | Registrar corriente real, medidas ≤10×10×10 cm y masa ≤2 kg | Supera los límites documentados o regulador insuficiente |

## Estado de ejecución informado por el equipo

1. **Verificación estática:** `tools/run_static_tests.ps1` terminó con 10 aprobadas y 0 fallidas. Esta herramienta inspecciona el código fuente y no sustituye mediciones de hardware.
2. **Compilación PIC:** MPASM 5.87 ensambló el PIC16F887 con 0 errores; se reportaron mensajes MPASM 302 de selección de banco.
3. **Compilación/carga ESP32:** los proyectos `ground_station` y `cubesat_radio` dieron `SUCCESS` en COM5 y COM4, respectivamente.
4. **Pruebas modulares:** el equipo informa que las pruebas requeridas para los módulos y los 18 requisitos se completaron satisfactoriamente.
5. **Actividad restante:** montaje físico del prototipo final. Esta copia no incluye bitácoras ni mediciones específicas de cada caso; deben conservarse aparte si el docente las solicita.

La copia del código que acompaña este plan no parece ser la versión usada para completar todas las pruebas: el firmware aún documenta los campos I²C como pendientes. Debe sincronizarse con el código final antes de publicar el repositorio como versión completa.

El estado declarado está resumido en `EVIDENCIAS.md`. El montaje físico final es la actividad pendiente indicada para el proyecto.

## Registro de resultados

Para cada caso, guarda: fecha, versión del HEX y firmware ESP32, instrumentos usados, estímulo aplicado, resultado medido, criterio PASS/FAIL y evidencia (captura de serie, volcado UART, foto del montaje o lectura del instrumento). Repite y registra por separado cualquier cambio de MAC, configuración de sensor o calibración.

