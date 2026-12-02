;==============================================================================
; CubeSat 1U - Firmware del PIC16F887 - ETAPA 1
; Ensamblador MPASM (MPLAB X)
;
; Qué hace esta etapa:
;   - Enciende la baliza (buzzer) al arrancar            (RD0)
;   - Cada 250 ms (4 Hz) mide la batería con el ADC      (C1, C6)
;       * 16 muestras sumadas, referencia externa en VREF+ (RA3)
;   - Arma una trama de 36 bytes y la envía por UART al ESP32
;   - Los campos de los sensores I2C van en cero (se llenan en la etapa 2)
;
; Hardware supuesto:
;   - PIC alimentado a 3,3 V, oscilador interno de 8 MHz
;   - RA0 (AN0)  : divisor de la batería (4,7 kΩ arriba, 10 kΩ abajo)
;   - RA3 (VREF+): referencia externa de 3,0 V
;   - RC6 (TX)   : hacia RX2 (GPIO16) del ESP32
;   - RC7 (RX)   : desde TX2 (GPIO17) del ESP32
;   - RD0        : baliza (buzzer) a través de un transistor
;   - RD1 / RD2  : salidas de despliegue simuladas (LEDs)
;                  (un buzzer de 30 mA excede lo que soporta un pin del PIC)
;   - MCLR con resistencia de 10 kΩ a VDD y condensador de 100 nF en VDD/VSS
;
; Trama enviada (36 bytes):
;   0   : 0xAA (cabecera 1)           1   : 0x55 (cabecera 2)
;   2-3 : contador de paquete         4-7 : tiempo en ms (32 bits)
;   8-10: presión cruda (BMP390)      11-13: temperatura cruda (BMP390)
;   14-19: giroscopio X,Y,Z (crudo)   20-25: acelerómetro X,Y,Z (crudo)
;   26-31: magnetómetro X,Y,Z (crudo) 32-33: suma de 16 lecturas del ADC
;   34  : estado de mecanismos        35  : suma de verificación (bytes 2 a 34)
;==============================================================================

        LIST    P=16F887                ; microcontrolador usado
        #INCLUDE <P16F887.INC>          ; nombres de registros y bits

; Bits de configuración (revisa los nombres en tu P16F887.INC si MPLAB marca error)
        __CONFIG _CONFIG1, _INTRC_OSC_NOCLKOUT & _WDT_OFF & _PWRTE_ON & _MCLRE_ON & _CP_OFF & _CPD_OFF & _BOR_ON & _IESO_OFF & _FCMEN_OFF & _LVP_OFF
        __CONFIG _CONFIG2, _BOR21V & _WRT_OFF   ; reinicio por bajo voltaje en 2,1 V (con VDD = 3,3 V)

;------------------------------------------------------------------------------
; Memoria RAM: trama de salida en el banco 0 (direcciones 0x20 a 0x43)
;------------------------------------------------------------------------------
B_HDR1      EQU     0x20                ; cabecera 1 (0xAA)
B_HDR2      EQU     0x21                ; cabecera 2 (0x55)
B_CONT_H    EQU     0x22                ; contador de paquete, byte alto
B_CONT_L    EQU     0x23                ; contador de paquete, byte bajo
B_T3        EQU     0x24                ; tiempo en ms, byte más alto
B_T2        EQU     0x25                ; tiempo en ms
B_T1        EQU     0x26                ; tiempo en ms
B_T0        EQU     0x27                ; tiempo en ms, byte más bajo
B_PRES      EQU     0x28                ; presión cruda (3 bytes, 0x28 a 0x2A)
B_TEMP      EQU     0x2B                ; temperatura cruda (3 bytes, 0x2B a 0x2D)
B_GYRO      EQU     0x2E                ; giroscopio (6 bytes, 0x2E a 0x33)
B_ACC       EQU     0x34                ; acelerómetro (6 bytes, 0x34 a 0x39)
B_MAG       EQU     0x3A                ; magnetómetro (6 bytes, 0x3A a 0x3F)
B_ADC_H     EQU     0x40                ; suma de 16 lecturas del ADC, byte alto
B_ADC_L     EQU     0x41                ; suma de 16 lecturas del ADC, byte bajo
B_ESTADO    EQU     0x42                ; estado de los mecanismos de despliegue
B_CHK       EQU     0x43                ; suma de verificación

LARGO_TRAMA EQU     D'36'               ; bytes de la trama
LARGO_DATOS EQU     D'33'               ; bytes que entran en la suma (0x22 a 0x42)

; Variables de trabajo (banco 0)
MUESTRAS    EQU     0x44                ; contador de muestras del ADC
SUM_H       EQU     0x45                ; acumulador del ADC, byte alto
SUM_L       EQU     0x46                ; acumulador del ADC, byte bajo
IDX         EQU     0x47                ; contador de bytes en bucles
ACUM        EQU     0x48                ; acumulador de la suma de verificación
DLY1        EQU     0x49                ; contador del retardo de adquisición
RX_STATE    EQU     0x4A                ; estado del parser de comandos UART
RX_CMD      EQU     0x4B                ; comando recibido
RX_BYTE     EQU     0x4C                ; byte UART actual

; Memoria compartida entre bancos (0x70 a 0x7F): sirve para la interrupción
W_TEMP      EQU     0x70                ; copia de W durante la interrupción
STATUS_TEMP EQU     0x71                ; copia de STATUS durante la interrupción
PCLATH_TEMP EQU     0x72                ; copia de PCLATH durante la interrupción
FLAGS       EQU     0x73                ; banderas del programa
F_TICK      EQU     0                   ; bit 0 de FLAGS: pasaron 250 ms

GO_BIT      EQU     1                   ; bit GO/DONE de ADCON0

;------------------------------------------------------------------------------
; Vectores
;------------------------------------------------------------------------------
        ORG     0x0000                  ; vector de reinicio
        GOTO    INICIO                  ; salta al programa principal
        ORG     0x0004                  ; vector de interrupción
        GOTO    ISR                     ; salta a la rutina de interrupción

;------------------------------------------------------------------------------
; Rutina de interrupción: Timer1 cada 250 ms
;------------------------------------------------------------------------------
ISR:
        MOVWF   W_TEMP                  ; guarda W
        SWAPF   STATUS,W                ; copia STATUS sin alterar banderas
        MOVWF   STATUS_TEMP             ; guarda STATUS
        MOVF    PCLATH,W                ; lee PCLATH
        MOVWF   PCLATH_TEMP             ; guarda PCLATH
        CLRF    PCLATH                  ; página 0 de programa
        BANKSEL PIR1                    ; banco de PIR1
        BTFSS   PIR1,TMR1IF             ; ¿la interrupción fue del Timer1?
        GOTO    SALE_ISR                ; no: salir
        BCF     PIR1,TMR1IF             ; borra la bandera del Timer1
        BANKSEL TMR1H                   ; banco del Timer1
        MOVLW   0x0B                    ; valor inicial alto: 3036 = 0x0BDC
        MOVWF   TMR1H                   ; recarga byte alto
        MOVLW   0xDC                    ; valor inicial bajo
        MOVWF   TMR1L                   ; recarga byte bajo
        BSF     FLAGS,F_TICK            ; avisa al programa principal
SALE_ISR:
        MOVF    PCLATH_TEMP,W           ; recupera PCLATH
        MOVWF   PCLATH                  ; restaura PCLATH
        SWAPF   STATUS_TEMP,W           ; recupera STATUS
        MOVWF   STATUS                  ; restaura STATUS (incluye el banco)
        SWAPF   W_TEMP,F                ; prepara W sin alterar banderas
        SWAPF   W_TEMP,W                ; restaura W
        RETFIE                          ; vuelve y habilita interrupciones

;------------------------------------------------------------------------------
; Programa principal
;------------------------------------------------------------------------------
INICIO:
        CLRF    FLAGS                   ; sin banderas activas
        CALL    INIT_OSC                ; oscilador interno a 8 MHz
        CALL    INIT_PUERTOS            ; entradas y salidas
        CALL    INIT_ADC                ; ADC con referencia externa
        CALL    INIT_UART               ; UART a 115200 baudios
        CALL    INIT_BUFFER             ; limpia la trama y pone la cabecera
        BANKSEL PORTD                   ; banco de PORTD
        BSF     PORTD,0                 ; enciende la baliza (C7)
        CALL    INIT_TIMER1             ; Timer1 cada 250 ms con interrupción

BUCLE:
        CALL    PROCESA_RX              ; atiende comandos sin bloquear el ciclo
        BTFSS   FLAGS,F_TICK            ; ¿pasaron 250 ms?
        GOTO    BUCLE                   ; no: sigue esperando
        BCF     FLAGS,F_TICK            ; sí: borra la bandera
        CALL    ACTUALIZA               ; contador y tiempo
        CALL    LEE_ADC                 ; mide la batería (16 muestras)
        CALL    CALC_CHK                ; calcula la suma de verificación
        CALL    ENVIA_TRAMA             ; envía los 36 bytes al ESP32
        GOTO    BUCLE                   ; repite

;------------------------------------------------------------------------------
; Inicializaciones
;------------------------------------------------------------------------------
INIT_OSC:
        BANKSEL OSCCON                  ; banco de OSCCON
        MOVLW   B'01110001'             ; IRCF=111 (8 MHz), SCS=1 (oscilador interno)
        MOVWF   OSCCON                  ; configura el oscilador
ESPERA_OSC:
        BTFSS   OSCCON,HTS              ; ¿oscilador de 8 MHz estable?
        GOTO    ESPERA_OSC              ; no: espera
        RETURN                          ; listo

INIT_PUERTOS:
        BANKSEL PORTA                   ; banco 0
        CLRF    PORTA                   ; PORTA en 0
        CLRF    PORTC                   ; PORTC en 0
        CLRF    PORTD                   ; PORTD en 0 (baliza apagada)
        BANKSEL ANSEL                   ; banco 3
        MOVLW   B'00001001'             ; AN0 (batería) y AN3 (VREF+) analógicos
        MOVWF   ANSEL                   ; configura entradas analógicas
        CLRF    ANSELH                  ; el resto de pines, digitales
        BANKSEL TRISA                   ; banco 1
        MOVLW   B'00001001'             ; RA0 y RA3 como entradas
        MOVWF   TRISA                   ; configura PORTA
        MOVLW   B'10011000'             ; RC7 entrada RX; RC6 salida TX; RC4/RC3 I2C
        MOVWF   TRISC                   ; configura PORTC
        CLRF    TRISD                   ; PORTD todo salidas (baliza y mecanismos)
        RETURN                          ; listo

INIT_ADC:
        BANKSEL ADCON1                  ; banco 1
        MOVLW   B'10010000'             ; ADFM=1 (derecha), VCFG0=1 (VREF+ externa), VCFG1=0 (VSS)
        MOVWF   ADCON1                  ; configura referencias y formato
        BANKSEL ADCON0                  ; banco 0
        MOVLW   B'10000001'             ; Fosc/32 (4 us por bit), canal AN0, ADC encendido
        MOVWF   ADCON0                  ; configura el ADC
        RETURN                          ; listo

INIT_UART:
        BANKSEL BAUDCTL                 ; banco 3
        MOVLW   B'00001000'             ; BRG16=1 (generador de baudios de 16 bits)
        MOVWF   BAUDCTL                 ; configura el generador
        BANKSEL SPBRG                   ; banco 1
        CLRF    SPBRGH                  ; SPBRGH = 0
        MOVLW   D'16'                   ; SPBRG = 16 -> 8 MHz / (4 x 17) = 117647 baudios
        MOVWF   SPBRG                   ; error de unos 2,1 % respecto a 115200
        MOVLW   B'00100100'             ; TXEN=1 (transmisión), BRGH=1 (alta velocidad)
        MOVWF   TXSTA                   ; configura el transmisor
        BANKSEL RCSTA                   ; banco 0
        MOVLW   B'10010000'             ; SPEN=1 (puerto serie), CREN=1 (recepción)
        MOVWF   RCSTA                   ; configura el receptor
        RETURN                          ; listo

INIT_BUFFER:
        BANKSEL B_HDR1                  ; banco 0
        MOVLW   B_HDR1                  ; dirección inicial de la trama
        MOVWF   FSR                     ; FSR apunta al inicio
        MOVLW   LARGO_TRAMA             ; 36 bytes
        MOVWF   IDX                     ; contador de bytes
LIMPIA:
        CLRF    INDF                    ; borra el byte apuntado
        INCF    FSR,F                   ; siguiente dirección
        DECFSZ  IDX,F                   ; ¿terminó?
        GOTO    LIMPIA                  ; no: sigue
        MOVLW   0xAA                    ; cabecera 1
        MOVWF   B_HDR1                  ; la guarda
        MOVLW   0x55                    ; cabecera 2
        MOVWF   B_HDR2                  ; la guarda
        CLRF    RX_STATE                ; parser UART en espera
        RETURN                          ; listo

INIT_TIMER1:
        BANKSEL T1CON                   ; banco 0
        MOVLW   B'00110000'             ; prescaler 1:8, reloj interno, apagado
        MOVWF   T1CON                   ; configura el Timer1
        MOVLW   0x0B                    ; valor inicial alto (3036 = 0x0BDC)
        MOVWF   TMR1H                   ; 62500 cuentas de 4 us = 250 ms
        MOVLW   0xDC                    ; valor inicial bajo
        MOVWF   TMR1L                   ; carga el Timer1
        BCF     PIR1,TMR1IF             ; borra la bandera pendiente
        BANKSEL PIE1                    ; banco 1
        BSF     PIE1,TMR1IE             ; habilita la interrupción del Timer1
        BANKSEL T1CON                   ; banco 0
        BSF     T1CON,TMR1ON            ; enciende el Timer1
        BSF     INTCON,PEIE             ; habilita interrupciones de periféricos
        BSF     INTCON,GIE              ; habilita interrupciones globales
        RETURN                          ; listo

;------------------------------------------------------------------------------
; Rutinas del ciclo de 250 ms
;------------------------------------------------------------------------------
ACTUALIZA:
        BANKSEL B_CONT_L                ; banco 0
        INCF    B_CONT_L,F              ; contador + 1
        BTFSC   STATUS,Z                ; ¿dio la vuelta el byte bajo?
        INCF    B_CONT_H,F              ; sí: sube el byte alto
        MOVLW   D'250'                  ; 250 ms por paquete
        ADDWF   B_T0,F                  ; tiempo + 250 (byte bajo)
        BTFSS   STATUS,C                ; ¿hubo acarreo?
        RETURN                          ; no: terminó
        INCF    B_T1,F                  ; sí: propaga al byte siguiente
        BTFSS   STATUS,Z                ; ¿dio la vuelta?
        RETURN                          ; no: terminó
        INCF    B_T2,F                  ; propaga
        BTFSS   STATUS,Z                ; ¿dio la vuelta?
        RETURN                          ; no: terminó
        INCF    B_T3,F                  ; propaga al byte más alto
        RETURN                          ; listo

LEE_ADC:
        BANKSEL SUM_H                   ; banco 0
        CLRF    SUM_H                   ; acumulador en 0
        CLRF    SUM_L                   ; acumulador en 0
        MOVLW   D'16'                   ; 16 muestras
        MOVWF   MUESTRAS                ; contador de muestras
OTRA_MUESTRA:
        CALL    RETARDO_ADQ             ; espera el tiempo de adquisición (~18 us)
        BANKSEL ADCON0                  ; banco 0
        BSF     ADCON0,GO_BIT           ; inicia la conversión
ESPERA_ADC:
        BTFSC   ADCON0,GO_BIT           ; ¿terminó la conversión?
        GOTO    ESPERA_ADC              ; no: espera
        BANKSEL ADRESL                  ; banco 1
        MOVF    ADRESL,W                ; byte bajo del resultado
        BANKSEL SUM_L                   ; banco 0
        ADDWF   SUM_L,F                 ; suma al acumulador (byte bajo)
        BTFSC   STATUS,C                ; ¿hubo acarreo?
        INCF    SUM_H,F                 ; sí: sube el byte alto
        MOVF    ADRESH,W                ; byte alto del resultado (banco 0)
        ADDWF   SUM_H,F                 ; suma al acumulador (byte alto)
        DECFSZ  MUESTRAS,F              ; ¿ya son 16?
        GOTO    OTRA_MUESTRA            ; no: otra muestra
        MOVF    SUM_H,W                 ; suma final, byte alto
        MOVWF   B_ADC_H                 ; la copia a la trama
        MOVF    SUM_L,W                 ; suma final, byte bajo
        MOVWF   B_ADC_L                 ; la copia a la trama
        RETURN                          ; listo

RETARDO_ADQ:
        MOVLW   D'12'                   ; 12 repeticiones
        MOVWF   DLY1                    ; contador del retardo
DLY_LOOP:
        DECFSZ  DLY1,F                  ; descuenta y comprueba cero
        GOTO    DLY_LOOP                ; repite (3 ciclos por vuelta)
        RETURN                          ; listo

CALC_CHK:
        BANKSEL ACUM                    ; banco 0
        MOVLW   B_CONT_H                ; primer byte de la suma (0x22)
        MOVWF   FSR                     ; FSR apunta al primer byte
        MOVLW   LARGO_DATOS             ; 33 bytes
        MOVWF   IDX                     ; contador de bytes
        CLRF    ACUM                    ; suma en 0
SUMA_CHK:
        MOVF    INDF,W                  ; lee el byte apuntado
        ADDWF   ACUM,F                  ; lo suma (se descartan los acarreos)
        INCF    FSR,F                   ; siguiente byte
        DECFSZ  IDX,F                   ; ¿terminó?
        GOTO    SUMA_CHK                ; no: sigue
        MOVF    ACUM,W                  ; resultado de la suma
        MOVWF   B_CHK                   ; lo guarda en la trama
        RETURN                          ; listo

ENVIA_TRAMA:
        BANKSEL B_HDR1                  ; banco 0
        MOVLW   B_HDR1                  ; inicio de la trama
        MOVWF   FSR                     ; FSR apunta al primer byte
        MOVLW   LARGO_TRAMA             ; 36 bytes
        MOVWF   IDX                     ; contador de bytes
ENVIA_LOOP:
        MOVF    INDF,W                  ; lee el byte apuntado
        CALL    TX_BYTE                 ; lo envía por la UART
        INCF    FSR,F                   ; siguiente byte
        DECFSZ  IDX,F                   ; ¿terminó?
        GOTO    ENVIA_LOOP              ; no: sigue
        RETURN                          ; listo

TX_BYTE:
        BANKSEL PIR1                    ; banco 0
ESPERA_TX:
        BTFSS   PIR1,TXIF               ; ¿el registro de transmisión está libre?
        GOTO    ESPERA_TX               ; no: espera
        MOVWF   TXREG                   ; sí: envía el byte que está en W
        RETURN                          ; listo

;------------------------------------------------------------------------------
; Comandos de la estación: 0xCC, comando, complemento del comando
; Comando 1 activa RD1; comando 2 activa RD2. Estado en bits 0 y 1.
;------------------------------------------------------------------------------
PROCESA_RX:
        BANKSEL RCSTA                   ; banco 0
        BTFSS   RCSTA,OERR              ; ¿se desbordó el receptor?
        GOTO    RX_REVISA_DATO          ; no: revisar FIFO
        BCF     RCSTA,CREN              ; reinicia el receptor UART
        BSF     RCSTA,CREN
RX_REVISA_DATO:
        BANKSEL PIR1                    ; banco 0
        BTFSS   PIR1,RCIF               ; ¿hay un byte recibido?
        RETURN                          ; no: volver al bucle
        BANKSEL RCREG                   ; banco 0
        MOVF    RCREG,W                 ; lee el byte (borra RCIF si FIFO vacía)
        BANKSEL RX_BYTE                ; banco 0
        MOVWF   RX_BYTE                 ; conserva el byte
        MOVF    RX_STATE,F              ; ¿estado inicial?
        BTFSC   STATUS,Z                ; sí
        GOTO    RX_ESPERA_CABECERA      ; busca 0xCC
        MOVLW   D'1'                    ; estado de lectura del comando
        XORWF   RX_STATE,W              ; ¿RX_STATE == 1?
        BTFSC   STATUS,Z                ; sí
        GOTO    RX_LEE_COMANDO
        GOTO    RX_VALIDA_COMPLEMENTO   ; estado 2

RX_ESPERA_CABECERA:
        MOVLW   0xCC                    ; cabecera de comandos
        XORWF   RX_BYTE,W               ; compara el byte
        BTFSS   STATUS,Z                ; ¿coincide?
        RETURN                          ; no: seguir esperando
        MOVLW   D'1'
        MOVWF   RX_STATE                ; siguiente byte es el comando
        RETURN

RX_LEE_COMANDO:
        MOVF    RX_BYTE,W               ; copia el comando
        MOVWF   RX_CMD
        MOVLW   D'2'
        MOVWF   RX_STATE                ; siguiente byte es el complemento
        RETURN

RX_VALIDA_COMPLEMENTO:
        CLRF    RX_STATE                ; siempre resincroniza tras 3 bytes
        COMF    RX_CMD,W                ; complemento esperado
        XORWF   RX_BYTE,W               ; compara con el byte recibido
        BTFSS   STATUS,Z                ; ¿complemento válido?
        RETURN                          ; no: descartar
        MOVLW   D'1'
        XORWF   RX_CMD,W                ; ¿comando 1?
        BTFSC   STATUS,Z
        GOTO    ACTIVA_MECANISMO_1
        MOVLW   D'2'
        XORWF   RX_CMD,W                ; ¿comando 2?
        BTFSC   STATUS,Z
        GOTO    ACTIVA_MECANISMO_2
        RETURN                          ; comandos no reconocidos se descartan

ACTIVA_MECANISMO_1:
        BANKSEL PORTD
        BSF     PORTD,1                 ; activa LED/mecanismo 1
        BSF     B_ESTADO,0              ; refleja el estado en telemetría
        RETURN

ACTIVA_MECANISMO_2:
        BANKSEL PORTD
        BSF     PORTD,2                 ; activa LED/mecanismo 2
        BSF     B_ESTADO,1              ; refleja el estado en telemetría
        RETURN

        END                             ; fin del programa

