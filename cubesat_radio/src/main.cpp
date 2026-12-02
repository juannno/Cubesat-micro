// CubeSat 1U - ESP32 como radio - ETAPA 1
// Recibe la trama de 36 bytes del PIC por UART, la convierte a unidades
// físicas y la transmite por ESP-NOW a la estación terrena.
// También reenvía al PIC los comandos que llegan por ESP-NOW.
//
// Conexiones (todo a 3,3 V, tierras unidas):
//   PIC RC6 (TX)  -> ESP32 GPIO16 (RX2)
//   PIC RC7 (RX)  <- ESP32 GPIO17 (TX2)

#include <Arduino.h>
#include <WiFi.h>
#include <esp_now.h>

// ---------------- Ajustes ----------------
// MAC de la ESTACIÓN TERRENA: se obtiene del monitor serie de la estación al arrancarla
static const uint8_t MAC_ESTACION[6] = {0x00, 0x00, 0x00, 0x00, 0x00, 0x00};
static bool radioLista = false;

static bool macConfigurada(const uint8_t mac[6]) {
  uint8_t acumulado = 0;
  for (size_t i = 0; i < 6; ++i) acumulado |= mac[i];
  return acumulado != 0;
}

static const int PIN_RX_PIC = 16;           // RX2 del ESP32
static const int PIN_TX_PIC = 17;           // TX2 del ESP32
static const long BAUDIOS_PIC = 115200;     // velocidad de la UART con el PIC

// Medición de la batería (ADC del PIC)
static const float VREF = 3.0f;                              // referencia externa del PIC (V)
static const float K_DIV = 10000.0f / (4700.0f + 10000.0f);  // factor del divisor
static float calBateria = 1.0f;             // calibración de un punto: V_multímetro / V_leído

// ---------------- Paquete que se envía por radio (62 bytes) ----------------
struct __attribute__((packed)) Telemetria {
  uint8_t  cabecera[2];   // 0xAA 0x55
  uint16_t contador;      // número de paquete
  uint32_t tiempo_ms;     // tiempo desde el arranque del PIC
  float    presion_Pa;    // etapa 2
  float    altitud_m;     // etapa 2
  float    temperatura_C; // etapa 2
  float    voltaje_V;     // voltaje de la batería
  float    gyro[3];       // °/s (etapa 2)
  float    acel[3];       // m/s² (etapa 2)
  float    mag[3];        // mG (etapa 2)
  uint8_t  estado;        // estado de los mecanismos de despliegue
  uint8_t  suma;          // suma de verificación
};
static_assert(sizeof(Telemetria) == 62, "El paquete de telemetría debe medir 62 bytes");

// ---------------- Trama que llega del PIC ----------------
static const int LARGO_TRAMA = 36;
static uint8_t trama[LARGO_TRAMA];
static int idx = 0;

static bool sumaTramaCorrecta() {
  uint8_t s = 0;
  for (int i = 2; i <= 34; i++) s += trama[i];   // bytes 2 a 34
  return s == trama[35];
}

static void enviaTelemetria() {
  if (!radioLista) return;
  Telemetria t = {};
  t.cabecera[0] = 0xAA;
  t.cabecera[1] = 0x55;
  t.contador  = ((uint16_t)trama[2] << 8) | trama[3];
  t.tiempo_ms = ((uint32_t)trama[4] << 24) | ((uint32_t)trama[5] << 16) |
                ((uint32_t)trama[6] << 8)  | trama[7];

  // Batería: suma de 16 lecturas de 10 bits -> promedio -> voltaje real
  uint16_t sumaAdc = ((uint16_t)trama[32] << 8) | trama[33];
  float promedio = sumaAdc / 16.0f;
  t.voltaje_V = promedio * VREF / 1024.0f / K_DIV * calBateria;

  t.estado = trama[34];

  // Los sensores I2C (bytes 8 a 31 de la trama) se convierten en la etapa 2.

  // Suma de verificación del paquete de radio (bytes 2 hasta el penúltimo)
  const uint8_t *p = (const uint8_t *)&t;
  uint8_t s = 0;
  for (size_t i = 2; i < sizeof(t) - 1; i++) s += p[i];
  t.suma = s;

  const esp_err_t resultado = esp_now_send(MAC_ESTACION, (const uint8_t *)&t, sizeof(t));
  if (resultado != ESP_OK) {
    Serial.printf("fallo al enviar telemetria: %d\n", (int)resultado);
    return;
  }

  Serial.printf("paquete=%u  t=%lu ms  vbat=%.3f V  adc16=%u\n",
                (unsigned int)t.contador, (unsigned long)t.tiempo_ms, t.voltaje_V, (unsigned int)sumaAdc);
}

static void procesaByte(uint8_t b) {
  if (idx == 0) {                       // espera la primera cabecera
    if (b == 0xAA) trama[idx++] = b;
    return;
  }
  if (idx == 1) {                       // espera la segunda cabecera
    if (b == 0x55) trama[idx++] = b;
    else idx = (b == 0xAA) ? 1 : 0;
    return;
  }
  trama[idx++] = b;                     // datos y suma
  if (idx == LARGO_TRAMA) {
    idx = 0;
    if (sumaTramaCorrecta()) enviaTelemetria();
    else Serial.println("trama del PIC descartada: suma incorrecta");
  }
}

// Comando recibido por radio: se reenvía al PIC como 0xCC, comando, ~comando
// (el PIC lo interpretará en la etapa 3)
static void alRecibir(const uint8_t *mac, const uint8_t *datos, int largo) {
  if (largo < 1) return;
  if (datos[0] != 1 && datos[0] != 2) {
    Serial.println("comando rechazado: valor no reconocido");
    return;
  }
  Serial2.write((uint8_t)0xCC);
  Serial2.write(datos[0]);
  Serial2.write((uint8_t)~datos[0]);
  Serial.printf("comando recibido: %u\n", (unsigned int)datos[0]);
}

void setup() {
  Serial.begin(115200);                                    // monitor por USB
  Serial2.begin(BAUDIOS_PIC, SERIAL_8N1, PIN_RX_PIC, PIN_TX_PIC);

  WiFi.mode(WIFI_STA);
  Serial.print("MAC de este ESP32 (CubeSat): ");
  Serial.println(WiFi.macAddress());                       // se copia en el código de la estación

  if (esp_now_init() != ESP_OK) {
    Serial.println("Error al iniciar ESP-NOW");
    return;
  }
  esp_now_register_recv_cb(alRecibir);

  esp_now_peer_info_t par = {};
  if (!macConfigurada(MAC_ESTACION)) {
    Serial.println("Configura MAC_ESTACION para habilitar la telemetria ESP-NOW");
  } else {
    memcpy(par.peer_addr, MAC_ESTACION, 6);
    par.channel = 0;                                       // canal actual
    par.encrypt = false;
    radioLista = esp_now_add_peer(&par) == ESP_OK;
    if (!radioLista) Serial.println("No se pudo agregar la estación");
  }
}

void loop() {
  while (Serial2.available()) procesaByte((uint8_t)Serial2.read());
}

