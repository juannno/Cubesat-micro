"""Static checks for protocol and timing constants shared by the firmware."""

from pathlib import Path
import re
import struct
import unittest


ROOT = Path(__file__).resolve().parents[1]
PIC = (ROOT / "pic" / "cubesat_pic_etapa1.asm").read_text(encoding="utf-8")
RADIO = (ROOT / "cubesat_radio" / "src" / "main.cpp").read_text(encoding="utf-8")
STATION = (ROOT / "ground_station" / "src" / "main.cpp").read_text(encoding="utf-8")


class FirmwareContractTests(unittest.TestCase):
    def test_espnow_struct_is_62_bytes(self):
        # 2-byte header + u16 + u32 + 4 scalars + 9 vector floats + 2 flags.
        self.assertEqual(struct.calcsize("<2sHI4f9f2B"), 62)
        for source in (RADIO, STATION):
            self.assertIn("sizeof(Telemetria) == 62", source)

    def test_pic_uart_frame_and_checksum_ranges(self):
        self.assertRegex(PIC, r"LARGO_TRAMA\s+EQU\s+D'36'")
        self.assertRegex(PIC, r"LARGO_DATOS\s+EQU\s+D'33'")
        self.assertIn("for (int i = 2; i <= 34; i++)", RADIO)
        self.assertIn("for (size_t i = 2; i < sizeof(t) - 1; i++)", RADIO)
        self.assertIn("for (size_t i = 2; i < sizeof(t) - 1; i++)", STATION)

    def test_timer_is_250ms_at_8mhz(self):
        fosc = 8_000_000
        prescaler = 8
        timer_tick_hz = fosc / 4 / prescaler
        preload = 0x0BDC
        interval_s = (65536 - preload) / timer_tick_hz
        self.assertAlmostEqual(interval_s, 0.25)
        self.assertIn("MOVLW   0x0B", PIC)
        self.assertIn("MOVLW   0xDC", PIC)
        self.assertIn("MOVLW   D'250'", PIC)

    def test_uart_tx_pin_and_command_guard(self):
        self.assertRegex(PIC, r"MOVLW\s+B'10011000'")  # RC7 input, RC6 output
        self.assertIn("0xCC", PIC)
        self.assertIn("COMF    RX_CMD,W", PIC)
        self.assertIn("ACTIVA_MECANISMO_1", PIC)
        self.assertIn("ACTIVA_MECANISMO_2", PIC)
        self.assertIn("datos[0] != 1 && datos[0] != 2", RADIO)

    def test_adc_module_averages_16_samples_and_scales_battery(self):
        self.assertIn("MOVLW   D'16'", PIC)
        self.assertIn("uint16_t sumaAdc = ((uint16_t)trama[32] << 8) | trama[33]", RADIO)
        self.assertIn("float promedio = sumaAdc / 16.0f", RADIO)
        self.assertIn("promedio * VREF / 1024.0f / K_DIV * calBateria", RADIO)

    def test_radio_uart_module_checks_length_header_and_checksum(self):
        self.assertIn("if (idx == LARGO_TRAMA)", RADIO)
        self.assertIn("if (sumaTramaCorrecta()) enviaTelemetria()", RADIO)
        self.assertIn("b == 0xAA", RADIO)
        self.assertIn("t.cabecera[0] = 0xAA", RADIO)
        self.assertIn("t.cabecera[1] = 0x55", RADIO)

    def test_command_module_sets_both_outputs_and_telemetry_state(self):
        self.assertIn("BTFSS   STATUS,Z", PIC)
        self.assertIn("BSF     PORTD,1", PIC)
        self.assertIn("BSF     PORTD,2", PIC)
        self.assertIn("BSF     B_ESTADO,0", PIC)
        self.assertIn("BSF     B_ESTADO,1", PIC)
        self.assertIn("Serial.read()", STATION)

    def test_station_module_exposes_all_telemetry_columns(self):
        for col in ("contador", "tiempo_ms", "presion_Pa", "altitud_m", "temp_C", "vbat_V", "gx", "ax", "mx", "estado"):
            self.assertIn(col, STATION)
        self.assertIn("if (s != t.suma) return", STATION)

    def test_espnow_payload_limit_and_frequency_are_configured(self):
        self.assertIn("LARGO_TRAMA = 36", RADIO)
        self.assertIn("sizeof(Telemetria) == 62", RADIO)
        self.assertLessEqual(struct.calcsize("<2sHI4f9f2B"), 250)
        self.assertIn("monitor_speed = 115200", (ROOT / "cubesat_radio" / "platformio.ini").read_text())
        self.assertIn("monitor_speed = 115200", (ROOT / "ground_station" / "platformio.ini").read_text())
        self.assertIn("esp_now_send(MAC_ESTACION", RADIO)
        self.assertIn("esp_now_send(MAC_CUBESAT", STATION)


if __name__ == "__main__":
    unittest.main(verbosity=2)

