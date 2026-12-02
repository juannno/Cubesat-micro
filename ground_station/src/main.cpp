// Estación terrena - ESP32 receptor - ETAPA 1
// Recibe la telemetría del CubeSat por ESP-NOW y la imprime por USB en formato CSV
// (se puede copiar a una hoja de cálculo para graficar).
// Comandos: se escribe '1' o '2' en el monitor serie y se envían al CubeSat.

#include <Arduino.h>
#include <WiFi.h>
#include <esp_now.h>

// MAC del ESP32 DEL CUBESAT: se obtiene del monitor serie del CubeSat al arrancarlo
static const uint8_t MAC_CUBESAT[6] = {0x00, 0x00, 0x00, 0x00, 0x00, 0x00};

static bool macConfigurada(const uint8_t mac[6]) {
  uint8_t acumulado = 0;
  for (size_t i = 0; i < 6; ++i) acumulado |= mac[i];
  return acumulado != 0;
}

// Debe ser idéntica a la estructura del ESP32 del CubeSat (62 bytes)
struct __attribute__((packed)) Telemetria {
  uint8_t  cabecera[2];
  uint16_t contador;
  uint32_t tiempo_ms;
  float    presion_Pa;
  float    altitud_m;
  float    temperatura_C;
  float    voltaje_V;
  float    gyro[3];
  float    acel[3];
  float    mag[3];
  uint8_t  estado;
  uint8_t  suma;
};
static_assert(sizeof(Telemetria) == 62, "El paquete de telemetría debe medir 62 bytes");

static void alRecibir(const uint8_t *mac, const uint8_t *datos, int largo) {
  if (largo != (int)sizeof(Telemetria)) return;           // tamaño inesperado

  Telemetria t;
  memcpy(&t, datos, sizeof(t));
  if (t.cabecera[0] != 0xAA || t.cabecera[1] != 0x55) return;

  uint8_t s = 0;                                          // suma de verificación
  for (size_t i = 2; i < sizeof(t) - 1; i++) s += datos[i];
  if (s != t.suma) return;

  Serial.printf("%u,%lu,%.1f,%.1f,%.2f,%.3f,%.2f,%.2f,%.2f,%.3f,%.3f,%.3f,%.0f,%.0f,%.0f,%u\n",
                (unsigned int)t.contador, (unsigned long)t.tiempo_ms,
                t.presion_Pa, t.altitud_m, t.temperatura_C, t.voltaje_V,
                t.gyro[0], t.gyro[1], t.gyro[2],
                t.acel[0], t.acel[1], t.acel[2],
                t.mag[0], t.mag[1], t.mag[2],
                t.estado);
}

void setup() {
  Serial.begin(115200);
  WiFi.mode(WIFI_STA);
  Serial.print("MAC de este ESP32 (estación): ");
  Serial.println(WiFi.macAddress());                      // se copia en el código del CubeSat

  if (esp_now_init() != ESP_OK) {
    Serial.println("Error al iniciar ESP-NOW");
    return;
  }
  esp_now_register_recv_cb(alRecibir);

  esp_now_peer_info_t par = {};
  if (!macConfigurada(MAC_CUBESAT)) {
    Serial.println("Configura MAC_CUBESAT antes de enviar comandos");
  } else {
    memcpy(par.peer_addr, MAC_CUBESAT, 6);
    par.channel = 0;
    par.encrypt = false;
    if (esp_now_add_peer(&par) != ESP_OK) Serial.println("No se pudo agregar el CubeSat");
  }

  Serial.println("contador,tiempo_ms,presion_Pa,altitud_m,temp_C,vbat_V,"
                 "gx,gy,gz,ax,ay,az,mx,my,mz,estado");
}

void loop() {
  if (Serial.available()) {
    char c = Serial.read();
    if (c == '1' || c == '2') {                           // 1 y 2: mecanismos de despliegue
      if (!macConfigurada(MAC_CUBESAT)) {
        Serial.println("Comando no enviado: configura MAC_CUBESAT");
        return;                                           // loop() se invoca de nuevo en la siguiente iteración
      }
      uint8_t comando = c - '0';
      esp_err_t resultado = esp_now_send(MAC_CUBESAT, &comando, 1);
      if (resultado == ESP_OK) Serial.printf("comando enviado: %u\n", (unsigned int)comando);
      else Serial.printf("fallo al enviar comando: %d\n", (int)resultado);
    }
  }
}

