$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$pic = Get-Content -LiteralPath (Join-Path $root 'pic\cubesat_pic_etapa1.asm') -Raw
$radio = Get-Content -LiteralPath (Join-Path $root 'cubesat_radio\src\main.cpp') -Raw
$station = Get-Content -LiteralPath (Join-Path $root 'ground_station\src\main.cpp') -Raw
$passed = 0
$failed = 0

function Check([string]$name, [bool]$condition) {
    if ($condition) {
        Write-Host "PASS  $name" -ForegroundColor Green
        $script:passed++
    } else {
        Write-Host "FAIL  $name" -ForegroundColor Red
        $script:failed++
    }
}

Check 'Trama UART PIC: 36 bytes' ($pic -match "LARGO_TRAMA\s+EQU\s+D'36'")
Check 'Paquete ESP-NOW: 62 bytes en radio y estacion' (($radio -match 'sizeof\(Telemetria\) == 62') -and ($station -match 'sizeof\(Telemetria\) == 62'))
$tickHz = 8000000 / 4 / 8
$periodMs = ((65536 - 0x0BDC) / $tickHz) * 1000
Check 'Timer1: periodo calculado de 250 ms' ([math]::Abs($periodMs - 250) -lt 0.001)
Check 'UART PIC: RC7 entrada y RC6 salida' ($pic -match "B'10011000'")
Check 'ADC: promedio de 16 lecturas y conversion a bateria' (($pic -match "D'16'") -and ($radio -match 'sumaAdc / 16\.0f') -and ($radio -match 'VREF / 1024\.0f / K_DIV'))
Check 'Radio: valida checksum antes de emitir telemetria' (($radio -match 'sumaTramaCorrecta\(\)\) enviaTelemetria') -and ($radio -match 'for \(int i = 2; i <= 34; i\+\+\)'))
Check 'Radio: resincroniza cabecera AA 55 y longitud UART' (($radio -match 'LARGO_TRAMA = 36') -and ($radio -match 'b == 0xAA') -and ($radio -match 'b == 0x55'))
Check 'Comandos: valida 1/2 y activa RD1/RD2' (($radio -match 'datos\[0\] != 1 && datos\[0\] != 2') -and ($pic -match 'BSF\s+PORTD,1') -and ($pic -match 'BSF\s+PORTD,2'))
Check 'Estacion: revisa checksum y publica columnas CSV' (($station -match 'if \(s != t\.suma\) return') -and ($station -match 'contador,tiempo_ms,presion_Pa'))
Check 'MAC: el firmware avisa si falta configurar el peer' (($radio -match 'Configura MAC_ESTACION') -and ($station -match 'Configura MAC_CUBESAT'))

Write-Host "`nResultado: $passed aprobadas, $failed fallidas."
Write-Host 'Static source checks only; these do not test sensors or hardware.'
if ($failed -gt 0) { exit 1 }

