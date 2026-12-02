# Guía paso a paso para probar y mostrar los avances

Esta guía ayuda a revisar el código y presentar el estado del proyecto. Según la información actualizada por el equipo, las pruebas modulares y los requisitos están completos; solo falta montar físicamente el prototipo final. Esta copia de las fuentes contiene notas de una versión anterior que dejan sensores I²C como pendientes, así que debe sincronizarse con la versión final antes de publicar el repositorio como código completo.

## Nivel 1: prueba en la computadora

### 1. Extrae el proyecto

1. Descarga `cubesat_firmware.zip` desde este chat.
2. En Explorador de archivos, abre **Descargas**.
3. Haz clic derecho en `cubesat_firmware.zip` y elige **Extraer todo…**.
4. Acepta la carpeta sugerida. Entra en la carpeta extraída. Debes ver `README.md`, `TEST_PLAN.md` y las carpetas `pic`, `cubesat_radio`, `ground_station` y `tools`.

### 2. Ejecuta las comprobaciones estáticas

1. En Explorador, entra en la carpeta extraída `cubesat_firmware`.
2. Haz clic en la barra de dirección, escribe `powershell` y presiona Enter. Se abrirá PowerShell en esa carpeta.
3. Copia y ejecuta este comando:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\tools\run_static_tests.ps1"
```

4. El resultado esperado termina con **10 aprobadas, 0 fallidas**. Esto verifica constantes y rutas en el código (tamaño de tramas, periodo, checksum, comandos, ADC y columnas CSV). Es una prueba estática: no ejecuta los microcontroladores ni prueba sensores.
5. Para guardar evidencia, toma una captura de la ventana con el resultado y anota la fecha.

### 3. Vuelve a compilar el PIC

MPASM ya está instalado en este equipo. Desde la misma ventana de PowerShell:

```powershell
Set-Location .\pic
& "C:\Program Files (x86)\Microchip\MPLABX\v5.35\mpasmx\mpasmx.exe" /q /p16F887 .\cubesat_pic_etapa1.asm
Get-Item .\cubesat_pic_etapa1.HEX
```

Debe aparecer el archivo `.HEX` en la carpeta `pic`. MPASM puede dejar mensajes 302 sobre bancos de registros; en la compilación comprobada hubo **0 errores**. El HEX se genera localmente y queda excluido del repositorio.

### 4. Abre y muestra los módulos

Puedes abrir los archivos con Bloc de notas o con Visual Studio Code si ya lo tienes. Desde el Explorador, muestra en este orden:

1. `pic/cubesat_pic_etapa1.asm`: temporizador a 250 ms, ADC de 16 muestras, trama UART de 36 bytes, recepción de comandos y salidas RD1/RD2.
2. `cubesat_radio/src/main.cpp`: lectura UART, validación de trama/checksum, conversión de batería y paquete ESP-NOW de 62 bytes.
3. `ground_station/src/main.cpp`: recepción ESP-NOW, validación, CSV por USB y envío de comandos `1`/`2`.
4. `TEST_PLAN.md` y `EVIDENCIAS.md`: muestran la matriz y el estado de pruebas informado por el equipo.

## Nivel 2: compilar los ESP32

Los dos proyectos ya compilaron y se cargaron correctamente en las placas de prueba. Estos pasos sirven para repetirlo o hacerlo en otro PC:

1. Abre en VS Code únicamente la carpeta `cubesat_radio`.
2. Pulsa **Upload** para cargarla a la placa conectada y selecciona el puerto COM correcto. Debe terminar con `SUCCESS`.
3. Repite con la carpeta `ground_station` y la otra placa.
4. Si falta VS Code o PlatformIO en otro equipo, instala Visual Studio Code y su extensión PlatformIO IDE. La guía oficial describe la instalación y la barra de tareas Build/Upload/Monitor ([PlatformIO IDE para VS Code](https://docs.platformio.org/en/latest/integration/ide/vscode.html)).

Compilar no requiere las placas, pero la primera compilación sí requiere conexión a Internet. **No pulses Upload** salvo que el ESP32 correspondiente esté conectado por USB y seleccionado el puerto correcto. La documentación CLI de PlatformIO confirma `pio run` para compilar y `pio run -t upload` para cargar ([comandos de PlatformIO](https://docs.platformio.org/en/latest/core/quickstart.html)).

## Nivel 3: pruebas con las placas (solo si tienes el equipo)

Para revisar o repetir la demostración necesitas dos ESP32, el PIC16F887, un programador PIC compatible, LEDs con resistencias y cables. El equipo informa que las pruebas por módulo ya se realizaron; esta guía conserva conexiones para el montaje final.

1. **Compila primero** ambos proyectos ESP32 como se indicó arriba.
2. Conecta por USB el ESP32 de la estación. Abre el Monitor Serial a **115200** y anota la MAC que imprime. Repite con el ESP32 del CubeSat.
3. En `ground_station/src/main.cpp`, reemplaza `MAC_CUBESAT` por la MAC del radio CubeSat. En `cubesat_radio/src/main.cpp`, reemplaza `MAC_ESTACION` por la MAC de la estación. Ejemplo: `AA:BB:CC:DD:EE:FF` se escribe `{0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF}`.
4. Guarda y vuelve a compilar/cargar cada proyecto en su placa. Abre ambos monitores serie a **115200**.
5. Programa el PIC con `pic/cubesat_pic_etapa1.HEX` usando el programador compatible y MPLAB IPE. Si no tienes programador o no aparece MPLAB IPE en Inicio, detente en este paso y presenta el HEX compilado como avance; no intentes conectar el PIC directamente al USB.
6. Une tierras. Conecta PIC RC6/TX a GPIO16/RX2 del ESP32 CubeSat y GPIO17/TX2 a PIC RC7/RX. Alimenta el PIC a 3,3 V. Conecta buzzer a RD0 mediante transistor y LEDs con resistencias a RD1/RD2. No conectes motores/servos directamente al PIC.
7. **Prueba de telemetría:** al arrancar, la estación debe mostrar el encabezado CSV y luego filas con contador y tiempo; el contador aumenta y el tiempo avanza 250 ms por paquete. Captura una muestra de 10 s.
8. **Prueba de comandos:** escribe `1` en el monitor de la estación y confirma que se enciende RD1; escribe `2` y confirma RD2. En la telemetría, el estado debe reflejar el comando.
9. **Prueba de batería:** usa una fuente ajustable y el divisor 4,7 kΩ/10 kΩ. Mide también con multímetro y compara. No permitas que RA0 supere VREF+ = 3,0 V. Registra tensión aplicada y tensión informada.

El estado informado por el equipo es que las pruebas modulares de telemetría, sensores, comandos y visualización terminaron satisfactoriamente. La actividad restante es el montaje físico del prototipo final. Las mediciones y capturas detalladas no están adjuntas en esta copia; presenta registros originales si el docente los solicita.

## Qué decirle al profesor

> “Según el estado de pruebas del equipo, los módulos y los requisitos del proyecto se verificaron satisfactoriamente. En esta copia también están registradas las compilaciones de los ESP32, el ensamblado del PIC y las diez verificaciones estáticas. La actividad pendiente es montar físicamente el prototipo final.”

Conserva los registros originales de las pruebas modulares para respaldar esta declaración. Las verificaciones estáticas y las compilaciones son comprobaciones distintas de las pruebas funcionales.

