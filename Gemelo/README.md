# Gemelo digital — Carreras simuladas

Servidor Prolog (SWI-Prolog) con API JSON bajo /api/ y archivos estáticos de la interfaz en web/.

## Despliegue en la instancia

- Ubuntu 26.04.1, servicio `gemelo.service` (systemd, enabled), puerto 8081 (8080 lo ocupa el proceso Erlang neogp).
- La IP pública **cambia en cada reinicio** (no hay Elastic IP). IPs que ha tenido: 54.145.0.197 → 3.85.87.56 → 54.82.12.30 → 54.90.100.186. La actual se ve con `curl -s http://checkip.amazonaws.com` desde la instancia.
- Respaldo previo a la corrección de la auditoría: `~/gemelo.respaldo-20261203-085442`.
- Verificación externa: `curl http://<IP_PUBLICA>:8081/api/carreras`.
- Suite: `swipl -g run_tests -t halt tests/reglas_tests.pl`.

## Ejecución en la instancia

```bash
cd /home/ubuntu/gemelo
swipl servidor.pl                    # a mano, en el puerto de GEMELO_PUERTO
sudo systemctl restart gemelo        # tras cambiar reglas
journalctl -u gemelo -n 50 --no-pager
```

## Correcciones de la auditoría (2026-12-03)

1. El reembolso por «piloto sin dato» ya no alcanza a pilotos terminados ni declarados fuera: se deduce el estado con la variable libre y luego se compara. Las apuestas de pilotos con dato ahora se **pierden** con su razón.
2. Solo los 7 eventos de etapa definen la etapa; las declaraciones de la dirección se toman como ciertas sin cambiar la etapa, y las anotaciones de otras fuentes no valen.
3. Las llegadas simultáneas del fotofinish admiten ambos órdenes (ya no fallan por la anotación de fuera de carrera).
4. La línea de tiempo muestra TODOS los eventos: válidos, inválidos y en duda (incluidos los relojes de las apuestas y la cancelación que solo anotó la bitácora).
5. `eventos_invalidos` ya no incluye eventos ambiguos.
6. Las preguntas del Juez usan apuestas de la carrera seleccionada (la «apuesta 7» de c1, la primera de c2/c3; Luis en c1/c2) y la hipótesis de suspensión avisa si la carrera ya registró una real.
7. Estáticos inexistentes responden 404 y un AHORA no entero responde 400 con mensaje claro.
