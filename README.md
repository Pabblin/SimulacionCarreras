# Demo Proyecto en Erlang: Neo-Tokyo GP (Simulación de carreras)
### CAMACHO OTAÑEZ JUAN PABLO
### No.Control: 23211928
### Materia: Programación Lógica y Funcional
### Horario: 4:00PM

# Neo-Tokyo GP — Documentación del Proyecto

> Simulador de carreras de motos en tiempo real con bookie (cuotas, boletos y liquidación), construido con Erlang/OTP + Cowboy en backend y HTML/CSS/JavaScript puro en frontend, desplegado en AWS EC2 con Nginx.

## 1. Resumen

Neo-Tokyo GP es un sistema de simulación de carreras de motos en tiempo real que:

- Ejecuta una carrera con un proceso por piloto (BEAM), una máquina de estados por carrera y eventos aleatorios.
- Expone datos por REST y WebSocket mediante Cowboy.
- Incluye un bookie (Fase 8) con cuotas dinámicas, boletos, saldo y liquidación.
- Se mide con Prometheus y se diagnostica con `recon`.
- Se despliega como release Erlang + systemd, con Nginx sirviendo el frontend estático.
- Se valida con pruebas de caos.

**Stack:** OTP 27+, rebar3, Cowboy 2.x, `prometheus.erl`, `recon`, `gun`. Frontend: HTML5, CSS3, JavaScript ES modules. Sin React, TypeScript, Vite, Tailwind ni npm en producción.

## 2. Arquitectura general

```
Navegador (HTML/CSS/JS)
       |  HTTPS :443
       v
    NGINX  --->  /var/www/neogp/current (estáticos)
       |-- /api/*, /ws/*, /health --> Cowboy 127.0.0.1:8080
       |
Cowboy --> Erlang/OTP (simulación, procesos, supervisión)
              ETS/DETS --> /var/lib/neogp
systemd --> mantiene el nodo activo
```

- **Nginx**: TLS, estáticos, compresión, caché, proxy inverso.
- **Cowboy**: REST y WebSocket (solo `127.0.0.1:8080`).
- **Erlang/OTP**: lógica de negocio, carreras, pilotos, supervisión, persistencia.
- **systemd**: supervisión del nodo entero.

Cowboy **no** sirve el frontend; Nginx sirve `/` y reenvía `/api/`, `/ws/` y `/health`.

## 3. Modelo del dominio

| Concepto | Representación | Estado |
|---|---|---|
| Piloto | `gen_server` (uno por piloto) | velocidad, posición, vuelta, desgaste, temperatura, estado (`en_pista`, `reiniciando`, `dnf`) |
| Carrera | `gen_statem` (`parrilla`, `en_curso`, `bandera`, `final`) | vuelta líder, bandera, reloj, clasificación |
| Eventos aleatorios | `gen_server` | agenda de eventos |
| Pista | `gen_server` | circuito, sectores, clima, tablas ETS |
| Cuotas (Fase 8) | `gen_server` por carrera | mercados y cuotas vigentes |
| Boletos/saldos (Fase 8) | `gen_server` global | jugadores, saldos, boletos |
| Árbol de supervisión | `supervisor`s | reglas de reinicio |

### Árbol de supervisión

```
neogp_sup (one_for_one)
├── resultados_store
├── boletos_server (Fase 8)
├── neogp_metrics
├── cowboy listeners
└── carreras_sup (one_for_one, dinámico)
    └── carrera_sup #N (rest_for_one, 3/5s)
        ├── 1. pista_server
        ├── 2. carrera_fsm
        ├── 3. pilotos_sup (one_for_one, transient)
        │      └── piloto_server x N
        ├── 4. eventos_server
        └── 5. cuotas_server (Fase 8)
```

## 4. Backend — Estructura del código

- Módulos puros (sin procesos, testeables): `fisica`, `clasificacion`, `puntos`, `mercados`.
- `priv/pistas.eterm` y `priv/pilotos.eterm`: catálogo canónico.
- Release: `rebar3 as prod tar` → `/opt/neogp`.

### Ciclo de un tick (100 ms)

1. `carrera_fsm` envía `{tick, Dt, Contexto}` a cada piloto.
2. Cada piloto actualiza física y escribe snapshot en ETS.
3. Eventos puntuales llegan al FSM: `{vuelta_completada, ...}`, `{abandono, ...}`.
4. En el siguiente tick el FSM lee el tablero, ordena, detecta adelantamientos y publica.

### API (Cowboy, `127.0.0.1:8080`)

| Ruta | Función |
|---|---|
| `POST /api/carreras` | Crea carrera → `201 {id, estado, ws}` |
| `POST /api/carreras/:id/salida` | Fuerza salida |
| `GET /api/carreras`, `/:id` | Lobby/estado |
| `GET /api/catalogo` | Catálogo canónico |
| `GET /api/carreras/:id/pilotos/:dorsal` | Telemetría |
| `GET /api/resultados`, `/:id` | Clasificación final |
| `WS /ws/carreras/:id` | Posiciones en vivo |
| `POST /api/carreras/:id/caos`, `/eventos` | Inyector (solo admin/loopback) |
| `GET /health` | Health check |
| Fase 8: `POST /api/jugadores`, `GET /api/jugadores/me`, `GET /api/carreras/:id/mercados`, `POST /api/boletos`, `GET /api/boletos` | Bookie |

### Protocolo WebSocket (JSON)

`posiciones`, `evento`, `clasificacion_reordenada`, `final`; Fase 8 añade `cuotas`, `boleto_liquidado`, `cobro`. Incluye `server_time`.

### Métricas Prometheus (`/metrics`, solo loopback)

`neogp_vueltas_total`, `neogp_adelantamientos_total`, `neogp_abandonos_total`, `neogp_tiempo_vuelta_seconds`, `neogp_carreras_activas`, `neogp_pilotos_vivos`, `neogp_reinicios_total`, `neogp_ws_conexiones`, `neogp_ws_descartados_total`, `neogp_tick_duracion_seconds`. Fase 8: `neogp_boletos_total`, `neogp_apostado_total`, `neogp_pagado_total`, `neogp_mercados_abiertos`, `neogp_cuotas_recalculo_seconds`.

### Diagnóstico

`recon` incluido en el release; `GET /diag/top?by=memory` solo en loopback.

## 5. Frontend — Estructura

```
frontend/
├── index.html, pages/ (lobby, carrera, bookie, piloto, resultado, operador)
├── css/ (tokens, base, layout, components, pages, responsive)
├── js/ (app, config, router, state/, api/, websocket/, components/, pages/, utils/)
├── assets/ (fonts, icons, images, tracks)
└── mocks/
```

- HTML semántico, CSS modular con variables, JS ES modules.
- Navegación: páginas HTML independientes (recomendado) o SPA con History API.
- REST con `fetch()`, tiempo real con `WebSocket` nativo.
- Renderizado de pista: SVG/Canvas 2D.
- Dinero y cuotas en enteros/centésimas, servidor como fuente de verdad.
- Accesibilidad (contraste 4.5:1, `aria-live`, teclado, `prefers-reduced-motion`), responsive (360/768/1280 px).

## 6. Bookie (Fase 8)

- `cuotas_server` (por carrera): recalcula cada ~1 s mediante simulación de vueltas restantes; cuota = `max(1.01, (1 - margen)/p)` en centésimas. Mercados: ganador, podio, abandono antes de vuelta N, número de abandonos, próximo incidente, head-to-head, vuelta rápida, especiales pre-largada.
- `boletos_server` (global): único escritor de dinero (serialización). ETS `jugadores`/`boletos`, persistencia DETS con `dets:sync`.
- Sellar boleto: valida jugador, importe ≥ 100 ≤ saldo, mercados abiertos; compara cuota (409 si cambió y no `auto_aceptar`); descuenta y guarda (`TK-NNNN`). Idempotencia por `Idempotency-Key`.
- Liquidación al `final`: `mercados:evaluar/3`; abona, marca liquidado, emite `boleto_liquidado`/`cobro`. Idempotente; reconciliación al arrancar.
- Anulaciones/reembolsos: piloto retirado, head-to-head, muerte definitiva de `carrera_sup` (monitor → reembolso).

## 7. Despliegue en AWS EC2

- Instancia Ubuntu 22.04/24.04. Acceso por **Session Manager** (preferido, sin SSH) o EC2 Instance Connect.
- Directorios: `/opt/neogp/releases`, `/var/www/neogp/releases`, `/var/lib/neogp`, `/etc/neogp`.
- Usuario de servicio `neogp` (sin sudo). Secretos en `/etc/neogp/neogp.env` (`RELEASE_COOKIE`, `PORT`, `ADMIN_TOKEN`).
- Firewall: solo 80/443 públicos; 8080/9100/9200/4369 solo loopback.
- Nginx config: proxy `/api/`, `/ws/`, `/health` a Cowboy; bloquea `/metrics`, `/diag`, `/operador` públicamente.
- systemd: `Restart=on-failure`, `LimitNOFILE=65536`.
- TLS con Certbot/Let's Encrypt sobre dominio.
- Despliegue desde terminal web AWS: `git pull`, pruebas, `rebar3 as prod tar`, copiar frontend, cambiar enlaces `current`, reiniciar `neogp`, recargar Nginx. Conservar versiones anteriores para rollback.

## 8. Pruebas de caos

Common Test (`chaos_SUITE`) con `gun`:
1. `piloto_crash_carrera_sigue`: kill al piloto P2 → FSM mismo PID, `clasificacion_reordenada` por WS <1 s, piloto reaparece con `reinicios=1`, métrica sube, carrera termina con 5 entradas.
2. `piloto_crash_repetido`: 4 kills en 5 s → piloto DNF por `fallo_proceso`.
3. `eventos_crash_no_arrastra`: mata `eventos_server`, FSM y pilotos no cambian.
4. `fsm_crash_reanuda`: FSM muere, pilotos se reinician, FSM retoma snapshot.
5. `pista_crash_aislada`: mata `pista_server` en A → todo A reinicia (`rest_for_one`), B inmutable.
6. `caos_aleatorio_60s`: invariantes (permutación, vueltas monótonas, sin huérfanos).
7. `scripts/chaos.sh`: kill del nodo, `/health` vuelve <5 s.
8. Fase 8: `boletos_crash_en_liquidacion`, `conservacion_del_dinero`, `cuotas_crash`, `doble_envio`, `carrera_abortada_reembolsa`.

## 9. Criterios de aceptación

- Cowboy no sirve HTML/CSS/JS/recursos estáticos; Nginx sirve el frontend.
- Frontend consume API con `fetch` y WebSocket nativos; backend entrega snapshot completo y `server_time`.
- Endpoints administrativos solo en loopback, no accesibles por dominio público.
- Nginx es la única entrada pública; Erlang permanece activo vía systemd.
- No se requiere SSH desde el equipo local ni transferencia manual desde Mac.
- Dinero siempre en enteros (N-yen, cuotas en centésimas); servidor es fuente de verdad.
- UI responde a 10 Hz sin reconstruir toda la página; WebSocket se recupera con snapshot.
- HTTPS y renovación funcionan con dominio; rollback posible desde terminal web AWS.


## 10. Grabacion de pantalla en LOOM
https://www.loom.com/share/38312a1b1a734c0dab873f24d849aacb
