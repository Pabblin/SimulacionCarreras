#!/usr/bin/env bash
set -euo pipefail

HEALTH_URL="http://127.0.0.1:8080/health"
SERVICE_NAME="neogp"

echo "=== Neo-Tokyo GP: Chaos Testing Script ==="

if command -v systemctl >/dev/null 2>&1; then
    echo ">> Probando recuperación tras SIGKILL con systemd..."
    echo ">> Enviando SIGKILL a ${SERVICE_NAME}..."
    systemctl kill -s KILL "${SERVICE_NAME}" || true
else
    echo ">> Entorno sin systemd. Buscando proceso Erlang de neogp..."
    PID=$(pgrep -f "beam.*neogp" || true)
    if [ -n "$PID" ]; then
        echo ">> Matando PID $PID con kill -9..."
        kill -9 "$PID"
    else
        echo ">> No se encontró proceso neogp en ejecución."
    fi
fi

echo ">> Esperando recuperación de /health (máx 5s)..."
START_TIME=$(date +%s)
RECOVERED=0

for i in {1..10}; do
    if curl -s -f "$HEALTH_URL" > /dev/null 2>&1; then
        ELAPSED=$(( $(date +%s) - START_TIME ))
        echo ">> [OK] Backend recuperado y respondiendo en ${ELAPSED}s!"
        RECOVERED=1
        break
    fi
    sleep 0.5
done

if [ "$RECOVERED" -eq 1 ]; then
    echo "=== Prueba de caos superada con éxito ==="
    exit 0
else
    echo ">> [ERROR] El backend no respondió en 5s."
    exit 1
fi

