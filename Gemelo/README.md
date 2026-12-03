# Gemelo digital de carreras simuladas

Documentación técnica y funcional del proyecto: qué es, cómo está construido,
cómo razona, cómo se consulta y cómo se ejecuta y actualiza en AWS.

---

## 1. Propósito

El **gemelo digital** es un modelo lógico de carreras de autos simuladas que
responde, a partir de hechos registrados (eventos, relojes, vueltas y apuestas),
qué está pasando y qué debe hacerse en cada momento: en qué etapa va la carrera,
si una apuesta cuenta, qué le pasa a un piloto que deja de reportar, cómo se
clasifica un fotofinish, cuánto se paga y qué falta para que cambie una decisión.

La idea central es que **ninguna regla del dominio vive en la interfaz ni en el
servidor HTTP**: todas las deducciones están escritas en Prolog (`reglas.pl`) y
se calculan a partir de los hechos (`hechos.pl`). El frontend y la API solo
consultan y muestran.

El sistema modela cinco situaciones problemáticas:

| Situación | Tema | Carrera(s) |
|---|---|---|
| 1 | La apuesta del segundo de la salida (dos relojes, dos «salidas») | c1 |
| 2 | El safety car y las tres paradas (eventos, etapas y órdenes) | c1 |
| 3 | El piloto que se calla (silencio, abandono y contradicción) | c1 |
| 4 | Dos autos con el mismo tiempo (fotofinish y parimutuel) | c1 y c3 |
| 5 | Suspendida o cancelada (fuentes, resultado válido y reembolsos) | c2 y c3 |

---

## 2. Tecnologías usadas

| Capa | Tecnología |
|---|---|
| Motor lógico | **SWI-Prolog 9.2.9** (x86_64 Linux) |
| Servidor HTTP | Librerías de SWI-Prolog: `http/thread_httpd`, `http/http_dispatch`, `http/http_json`, `http/http_files`, `http/http_parameters` |
| Reglas y pruebas | Prolog puro + `library(plunit)`, `library(lists)`, `library(apply)`, `library(aggregate)` |
| Frontend | HTML5, CSS3 y JavaScript vanilla (sin framework ni build) |
| Tipografía e iconos | Google Fonts (Space Grotesk, JetBrains Mono) y Material Symbols |
| Sistema operativo | Ubuntu 26.04.1 LTS |
| Servicio | systemd (`gemelo.service`) |
| Nube | AWS EC2 (IP pública efímera, sin Elastic IP) |
| Puerto | 8081 (el 8080 lo ocupa un proceso Erlang preexistente) |

No hay base de datos, ni autenticación, ni proceso de compilación del frontend.
El estado del mundo son hechos Prolog en archivos.

---

## 3. Estructura del repositorio

```text
gemelo/
├── hechos.pl              Hechos del escenario: carreras, pilotos, apuestas,
│                          eventos, lecturas de vuelta y el hecho ahora/1.
├── reglas.pl              Modelo lógico: todas las reglas R-* y los supuestos S-*.
├── servidor.pl            Servidor HTTP y API JSON. No contiene reglas de dominio.
├── tests/
│   └── reglas_tests.pl    Suite plunit (situaciones, preguntas, contrato y regresión).
├── web/                   Interfaz estática servida por el mismo SWI-Prolog.
│   ├── index.html         Vista «Pista».
│   ├── pages/
│   │   ├── bitacora.html  Vista «Bitácora».
│   │   ├── apuestas.html  Vista «Apuestas».
│   │   └── juez.html      Vista «Juez».
│   ├── css/
│   │   ├── variables.css  Tokens de color, tipografía y espaciado.
│   │   ├── styles.css     Estilos base y layout.
│   │   ├── components.css Componentes (tarjetas, badges, tablas).
│   │   └── responsive.css Ajustes móvil/escritorio.
│   └── js/
│       ├── main.js        Punto de entrada: arranca navbar, controles y módulo.
│       ├── components/
│       │   └── navbar.js  Navegación y barra de control (carrera / ahora).
│       ├── modules/
│       │   ├── pista.js     Etapa, clasificación y estado de pilotos.
│       │   ├── bitacora.js  Línea de tiempo y secuencias simultáneas.
│       │   ├── apuestas.js  Apuestas, distribución y liquidación.
│       │   └── juez.js      Decisión, qué falta, preguntas y explicación.
│       └── utils/
│           ├── api.js      Cliente HTTP y estado ?carrera=&ahora=.
│           └── helpers.js  Formato de términos Prolog y veredictos visuales.
├── README.md              Resumen de despliegue y correcciones de auditoría.
├── SUPUESTOS.md           Decisiones que el enunciado no fija (S1–S15).
└── DOCUMENTACION.md       Este documento.
```

`web/app.js` y `web/estilos.css` son archivos heredados que las páginas actuales
no referencian; se conservan como respaldo.

---

## 4. Arquitectura

```text
Navegador
  │  GET / , /pages/*, /css/*, /js/*
  │  GET /api/*?carrera=..&ahora=..
  ▼
SWI-Prolog (servidor.pl)
  ├── sirve archivos estáticos de web/
  ├── valida parámetros (carrera existente, ahora entero)
  ├── llama a decide/3, situacion/3, pregunta/3, liquidacion_en/4
  │        ▲
  │        │ consulta hechos y aplica reglas
  │        ▼
  ├── reglas.pl  (modelo lógico)
  └── hechos.pl  (datos del escenario)
```

Puntos clave de diseño:

- **Una sola fuente de verdad.** El servidor no decide nada por su cuenta: solo
  adapta HTTP/JSON a consultas Prolog.
- **Consultas con instante.** `?ahora=N` permite preguntar por un estado
  intermedio sin modificar el hecho `ahora/1`. Se implementa con hechos
  `thread_local` y `setup_call_cleanup`, de modo que dos peticiones simultáneas
  no se pisan.
- **Hipótesis aisladas.** Para preguntas «¿qué pasaría si…?» se añaden eventos
  temporales (`evento_hip/4`) en el hilo de la petición y se retiran al terminar.
- **Lógica trivalente.** Toda condición distingue `si`, `no` y `no_se_sabe`.
  `no_se_sabe` no se confunde con `no`: la ausencia de un hecho solo cuenta como
  dato cuando esa ausencia es precisamente el dato (por ejemplo, un aparato sin
  hora).
- **Aritmética entera.** Los repartos usan división entera para no perder fichas;
  se verifica el invariante `repartido + residuo + comisión = pozo`.

---

## 5. Modelo lógico: reglas y supuestos

### 5.1 Reglas escritas (se citan por Id en las explicaciones)

| Regla | Qué establece |
|---|---|
| `R-FUENTES` | La apertura la registra el servidor; el resto de la etapa y los abandonos, solo la dirección. Lo que anota solo la bitácora no basta. |
| `R-ETAPA` | La etapa es el último evento que define etapa con instante ≤ el consultado. |
| `R-VENTANA` | Manda el reloj del servidor; el del aparato contrasta. La ventana cierra con la salida real y el instante exacto cuenta como cerrada. |
| `R-DUDA` | Al liquidar, las apuestas «no se sabe» por sus relojes se juzgan solo con el reloj del servidor. |
| `R-EVENTOS` | Cada evento cabe solo en ciertas etapas. |
| `R-ORDENES` | Con eventos empatados solo cuentan los órdenes en que cada uno cabe en su etapa. |
| `R-ESTADOS` | Sin declaración de la dirección, el silencio es «no se sabe», nunca «abandonó». |
| `R-SILENCIO` | El silencio es dudoso tras una vuelta máxima típica; si otros también callan, apunta al sistema. |
| `R-CONTRADICCION` | Un registro posterior a una declaración de fuera se señala; la declaración manda. |
| `R-CLASIF` | La clasificación para pagar sale de las llegadas a meta, o de las posiciones al suspender. |
| `R-EMPATE` | Mismo tiempo en milésimas = empate explícito; ganan juntos, sin desempate al azar. |
| `R-LIQUIDACION` | Parimutuel en enteros; comisión de la casa; el residuo del reparto entero queda para la casa. |
| `R-SINGANADORES` | Pozo sin apuestas ganadoras se reembolsa entero y sin comisión. |
| `R-RESULTADO` | Una carrera detenida solo tiene resultado válido si se completó el mínimo de vueltas. |
| `R-RECHAZO` | La apuesta recibida tras la salida (o con la carrera detenida) se rechaza y se reembolsa. |
| `R-DECIDE` | La decisión se deduce de la etapa en el «ahora» y de las reglas escritas. |

Etapas posibles: `pre_apertura`, `apuestas_abiertas`, `en_curso`, `neutralizada`,
`suspendida`, `cancelada`, `terminada` y `no_se_sabe` (si dos fuentes discrepan).

Solo siete eventos definen etapa: `apertura_apuestas`, `salida_real`,
`safety_car`, `reanudacion`, `suspension`, `cancelacion` y `bandera_cuadros`.
Otros eventos de la dirección (una declaración de fuera de carrera, un parte de
lluvia) se registran pero **no** cambian la etapa.

### 5.2 Supuestos S1–S15

Las decisiones que el enunciado no fija están en `SUPUESTOS.md`. Resumen:

- **S1–S6:** manda el reloj del servidor; 5000 ms de desfase vuelve dudosa la
  hora; un aparato sin hora da «no se sabe»; el instante exacto de la salida
  cierra la ventana; se juzga con la salida real (o programada si no hay real);
  con safety car caben pits pero no adelantamientos.
- **S7–S9:** silencio dudoso tras una vuelta máxima típica (100000 ms); si varios
  callan se atribuye al sistema; el registro tardío de un declarado fuera se
  marca como contradicción y la dirección manda.
- **S10–S12:** comisión del 10 %; el residuo queda para la casa; sin ganadoras se
  reembolsa el pozo entero sin comisión.
- **S13–S15:** una carrera detenida necesita al menos 5 vueltas completadas; la
  cancelación la confirma la dirección (la bitácora sola da «no se sabe»); una
  apuesta sobre un piloto realmente sin dato al liquidar se reembolsa.

---

## 6. Datos del escenario

`hechos.pl` carga tres carreras de 6 pilotos y 10 vueltas cada una.

| Carrera | Pilotos | Apuestas | Qué ejercita |
|---|---|---|---|
| `c1` | `p1`–`p6` | `a1`–`a12` | Apuesta en la salida, safety car con tres paradas, piloto callado, fotofinish y liquidación parimutuel |
| `c2` | `q1`–`q6` | `a13`–`a17` | Suspendida por lluvia; cancelación anotada solo en la bitácora |
| `c3` | `r1`–`r6` | `a18`–`a20` | Cancelada confirmada, corrida 8 vueltas; nadie apostó al líder `r6` |

Hechos principales:

- `evento(Fuente, Sujeto, Evento, Instante)` con fuentes `servidor`, `aparato`,
  `cronometraje`, `direccion` y `bitacora`.
- `lectura(Piloto, Vuelta, Variable, Valor, Instante)` para los tiempos de vuelta.
- `apuesta(Apuesta, Apostador, Piloto, Fichas)`.
- `ahora(920000)`: instante por defecto del modelo. La API puede consultar otro
  instante con `?ahora=` sin tocar este hecho.

Resultados verificados del escenario:

- **c1:** pozo 335, comisión 33, neto 302, repartido 300, residuo 2. Ganadores
  `[p1, p2]` por llegada a meta; pagos `a5→116`, `a6→87`, `a9→68`, `a10→29`.
- **c2:** suspendida; `a13`–`a16` en «no se sabe»; `a17` rechazada y reembolsada
  (50); falta la confirmación de la dirección (4 vueltas < mínimo 5).
- **c3:** cancelada confirmada con 8 vueltas (≥ 5): se paga por posiciones al
  suspender (690000, líder `r6`); como nadie apostó a `r6`, el pozo de 100 se
  reembolsa entero sin comisión.

---

## 7. API JSON

Todas las rutas son `GET`. `carrera` acepta `c1`, `c2` o `c3` (por defecto `c1`);
`ahora` es un entero en milisegundos desde la apertura de apuestas.

| Ruta | Parámetros | Devuelve |
|---|---|---|
| `/api/carreras` | — | Lista de carreras y vueltas |
| `/api/estado` | `carrera`, `ahora` | Decisión + explicación + situaciones de una carrera. **Sin `carrera`: todas** |
| `/api/decide` | `carrera`, `ahora` | Igual que `/api/estado` para una carrera |
| `/api/situaciones` | `carrera`, `ahora` | Situaciones deducidas (etapa, acción, estados, ventanas, destinos, empates, etc.) |
| `/api/preguntas` | `carrera` | Las cinco preguntas del Juez con respuesta y evidencia |
| `/api/eventos` | `carrera` | Línea de tiempo: todos los eventos con etapa y validez |
| `/api/secuencias` | `carrera` | Instantes con varios eventos y sus órdenes compatibles |

Notas:

- `/api/preguntas` usa el hecho `ahora/1` del modelo (no el parámetro `ahora`).
- Un `ahora` no entero responde **400** con mensaje claro.
- Un archivo estático inexistente responde **404**.
- Un error inesperado responde **500** con el detalle.

### 7.1 Forma de la respuesta de estado

```json
{
  "ahora": 920000,
  "decision": {
    "carrera": "c1",
    "ahora": 920000,
    "etapa": "terminada",
    "accion": "declarar_resultado_y_liquidar",
    "detalle_accion": { "tipo": "empate_explicito", "args": [...] },
    "clasificacion": [["p1", "p2"], ["p3"], ["p5"], ["p6"]],
    "apuestas": [ { "apuesta": "a1", "apostador": "mariana", "piloto": "p3",
                    "fichas": 50, "ventana": "...", "destino": "...",
                    "razones": [...] } ],
    "pilotos": [ { "piloto": "p4", "estado": "...", "evidencia": [...] } ],
    "pago": { "pozo": 335, "comision": 33, "neto": 302, "repartido": 300,
              "residuo": 2, "pagos": [...], "ganadores": ["p1", "p2"] },
    "que_falta": [...],
    "contradicciones": [...],
    "eventos_invalidos": [...]
  },
  "explicacion": [ ... ],
  "situaciones": [ ... ]
}
```

### 7.2 Conversión Prolog → JSON

Los `dict` de Prolog se serializan tal cual. Los términos compuestos se
convierten a `{ "tipo": "nombre", "args": [...] }`. Por ejemplo:

```json
{ "tipo": "pierde", "args": [ { "tipo": "termino_sin_ganar", "args": [880800] } ] }
```

El frontend (`helpers.js`) vuelve a formatearlos como texto tipo Prolog
(`pierde(termino_sin_ganar(880800))`).

### 7.3 Ejemplos

```bash
curl -s http://<IP>:8081/api/carreras
curl -s "http://<IP>:8081/api/estado?carrera=c1"
curl -s "http://<IP>:8081/api/estado?carrera=c1&ahora=480000"
curl -s "http://<IP>:8081/api/eventos?carrera=c2"
curl -s "http://<IP>:8081/api/preguntas?carrera=c3"
```

---

## 8. Interfaz web

El frontend es estático y se sirve desde `web/`. No hay reglas de dominio en
JavaScript: solo formato y presentación.

- `main.js` lee `data-page` del `<body>` e inicializa:
  1. la barra de navegación,
  2. los controles de carrera e instante,
  3. el módulo de la página activa.
- Los módulos comparten `PrologApp.api`, que guarda `carrera` y `ahora` en la URL
  y en `sessionStorage`, y expone las llamadas a la API.
- `helpers.js` define los veredictos visuales: verde (`cuenta`, `gana`, `si`),
  rojo (`no`, `no_cuenta`, `pierde`, `rechazada`), ámbar (`no_se_sabe`, `en_duda`,
  `ambiguo`, `no_define_la_etapa`, `sin_resultado`) y neutro.

Vistas:

| Vista | Archivo | Muestra |
|---|---|---|
| Pista | `index.html` | Etapa y acción, clasificación vigente, estado de cada piloto |
| Bitácora | `pages/bitacora.html` | Línea de tiempo completa (válidos, inválidos y en duda), filtros y secuencias simultáneas |
| Apuestas | `pages/apuestas.html` | Cada apuesta con ventana y destino, distribución de fichas, liquidación y tabla de pagos; permite exportar el JSON |
| Juez | `pages/juez.html` | Decisión arbitral, qué falta, las cinco preguntas, contradicciones, situaciones y explicación paso a paso |

Controles globales: selector de carrera, campo «Ahora (ms)», botón «Ver
instante» y botón «Hecho» (vuelve al `ahora/1` del modelo).

---

## 9. Cómo funciona una consulta

1. El navegador pide `/api/estado?carrera=c1&ahora=480000`.
2. `servidor.pl` valida `carrera` y `ahora`; si algo no existe o no es entero,
   responde 404/400 sin llegar a Prolog.
3. Se activa el instante de consulta con `con_ahora/2` (hecho `thread_local`).
4. `decide/3` calcula:
   - la etapa (`etapa_en/4`),
   - la acción (`accion_en/6`),
   - la clasificación (`clasificacion_para/5`),
   - cada apuesta (`ventana_apuesta/5` y `destino_apuesta_en/5`),
   - cada piloto (`estado_piloto_en/5`),
   - la liquidación (`liquidacion_en/4`) si hay resultado válido,
   - lo que falta, las contradicciones y los eventos inválidos,
   - una explicación acumulada con las reglas aplicadas.
5. `estado_de/2` añade las situaciones deducidas y convierte todo a JSON.
6. El módulo JS de la vista pinta el resultado.

Para «¿qué pasaría si…?» se añaden eventos hipotéticos en el hilo
(`hipotesis_en/5`), se decide en el instante pedido y se retiran al terminar.

---

## 10. Ejecución local

Requisitos: SWI-Prolog 9.x.

```bash
cd gemelo
swipl servidor.pl
# abre http://localhost:8081/
```

El puerto se puede cambiar con la variable de entorno `GEMELO_PUERTO`:

```bash
GEMELO_PUERTO=9000 swipl servidor.pl
```

El proceso queda atendiendo peticiones en hilos del servidor HTTP y no termina;
`Ctrl+C` lo detiene.

---

## 11. Ejecución en AWS

### 11.1 Infraestructura actual

- Instancia EC2 con **Ubuntu 26.04.1 LTS**.
- Usuario `ubuntu`; proyecto en `/home/ubuntu/gemelo`.
- Servicio systemd `gemelo.service`, habilitado al arranque.
- Escucha en `0.0.0.0:8081`.
- **La IP pública cambia en cada reinicio** (no hay Elastic IP).

Unidad systemd (`/etc/systemd/system/gemelo.service`):

```ini
[Unit]
Description=Gemelo digital - Carreras simuladas (Prolog)
After=network.target

[Service]
Type=simple
User=ubuntu
WorkingDirectory=/home/ubuntu/gemelo
Environment=GEMELO_PUERTO=8081
ExecStart=/usr/bin/swipl /home/ubuntu/gemelo/servidor.pl
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
```

### 11.2 Conectarse y comprobar

```bash
ssh -i <ruta-a-Gemelo.pem> ubuntu@<IP_PUBLICA>

# estado del servicio
sudo systemctl status gemelo --no-pager
sudo systemctl is-active gemelo

# IP pública actual
curl -s http://checkip.amazonaws.com

# prueba interna y externa
curl -s http://localhost:8081/api/carreras
curl -s http://<IP_PUBLICA>:8081/api/carreras
```

El grupo de seguridad de la instancia debe permitir el puerto **8081** para el
acceso externo. Si solo se usa desde la propia instancia, no es necesario
abrirlo.

### 11.3 Actualizar el despliegue

Desde la máquina local (los archivos `reglas.pl`, `servidor.pl` y los tests son
los que cambian con más frecuencia):

```bash
scp -i <ruta-a-Gemelo.pem> \
    reglas.pl servidor.pl tests/reglas_tests.pl \
    ubuntu@<IP_PUBLICA>:/tmp/

ssh -i <ruta-a-Gemelo.pem> ubuntu@<IP_PUBLICA> '
  cp /tmp/reglas.pl        /home/ubuntu/gemelo/reglas.pl
  cp /tmp/servidor.pl      /home/ubuntu/gemelo/servidor.pl
  cp /tmp/reglas_tests.pl  /home/ubuntu/gemelo/tests/reglas_tests.pl
  sudo systemctl restart gemelo
  sleep 2
  sudo systemctl is-active gemelo
'
```

Para sincronizar todo el proyecto se puede usar `scp -r` o `rsync` sobre
`/home/ubuntu/gemelo`.

**Importante:** copiar archivos no basta; hay que **reiniciar** el servicio para
que SWI-Prolog recargue las reglas.

### 11.4 Logs y diagnóstico

```bash
journalctl -u gemelo -n 50 --no-pager      # últimas líneas
journalctl -u gemelo -f                    # seguir en vivo
```

Cada petición se registra como `[gemelo] <ruta> <path> <parámetros>` y los
errores como `[gemelo] ERROR: ...`.

### 11.5 Respaldo

Antes de una corrección grande se guardó una copia en:

```text
~/gemelo.respaldo-20261203-085442
```

Para restaurar, copiar los archivos de vuelta a `/home/ubuntu/gemelo` y
reiniciar el servicio.

---

## 12. Pruebas

La suite está en `tests/reglas_tests.pl` y usa `plunit`.

```bash
cd /home/ubuntu/gemelo
swipl -g run_tests -t halt tests/reglas_tests.pl
```

Cubre:

- las cinco situaciones (`situacion1_…` a `situacion5_…`),
- las cinco preguntas del Juez,
- el contrato de `decide/3`, `situacion/3` y las secuencias,
- la regresión de la auditoría (apuestas que pierden, eventos que definen etapa,
  fotofinish, preguntas por carrera, hipótesis, reembolsos prematuros, etc.).

Estado verificado: **76/76 pruebas pasan**.

Regla de metodología: las pruebas consultan la respuesta **libre** y después la
comparan. Amarrar la respuesta esperada en la consulta deja que Prolog elija otra
cláusula y puede ocultar veredictos equivocados.

---

## 13. Situaciones: qué deduce y qué contesta el gemelo

### Situación 1 — La apuesta del segundo de la salida (c1)

- Compara el reloj del servidor y el del aparato; usa la salida real (50800) y
  aplica el umbral de 5000 ms.
- `a1` cuenta; `a2` no cuenta (llega justo en la salida); `a3` no se sabe (sin
  hora de aparato); `a11` no se sabe (desfase de 6000 ms).
- Cada apuesta muestra su camino: aceptada → liquidada (gana/pierde) o rechazada
  → reembolsada, con la razón y el dato que faltaría.

### Situación 2 — El safety car y las tres paradas (c1)

- Deduce la etapa en cada instante y valida cada evento.
- `p5@460000` es ambiguo: solo es compatible el orden adelantamiento → safety car.
- `p6@490000` es inválido: no caben adelantamientos con la carrera neutralizada.
- Las tres entradas a pits son válidas.
- La clasificación para pagar ignora los adelantamientos inválidos.

### Situación 3 — El piloto que se calla (c1)

- Distingue «sigue», «abandonó» y «no se sabe», y si el silencio es del piloto o
  del sistema.
- En 562000 `p4` está `no_se_sabe(callado(sistema([p6])))`; en 600000,
  `callado(piloto)`; desde 690000, `abandono(declarado(690000))`.
- El registro tardío de la vuelta 8 se marca como contradicción.
- Mientras no hay resultado, las apuestas se mantienen; al liquidar, las del
  piloto declarado fuera pierden.

### Situación 4 — Dos autos con el mismo tiempo (c1 y c3)

- c1: empate explícito `[p1, p2]`; pozo 335, comisión 33, neto 302, repartido
  300, residuo 2; pagos exactos y sin fichas perdidas.
- c3: el líder al suspender es `r6` y nadie apostó por él; el pozo se reembolsa
  entero sin comisión.

### Situación 5 — Suspendida o cancelada (c2 y c3)

- c2: suspendida; la cancelación solo la anotó la bitácora → la decisión es
  resolver con la dirección; las apuestas quedan en duda y `a17` se rechaza por
  llegar con la carrera detenida.
- c3: cancelación confirmada y 8 vueltas (≥ 5) → se paga por las posiciones al
  suspender (690000); sin ganadores con apuestas, se reembolsa el pozo.

---

## 14. Limitaciones y consideraciones

- **Datos estáticos:** el escenario vive en `hechos.pl`; no hay base de datos ni
  captura en tiempo real. Cambiar la carrera implica editar hechos y reiniciar.
- **API de solo lectura:** no acepta apuestas ni modifica el estado.
- **Sin autenticación:** está pensada para demostración; no exponerla
  públicamente sin protección.
- **IP pública efímera:** al reiniciar la instancia cambia; usar Elastic IP o
  consultar `checkip.amazonaws.com` si se necesita una dirección fija.
- **`?ahora=`** permite simular instantes, pero no avanza el tiempo solo.
- **Concurrencia:** las hipótesis y el instante de consulta son `thread_local`,
  pero el modelo no está pensado para escrituras concurrentes.
- **Aritmética entera:** el reparto puede dejar residuo; por diseño queda para la
  casa y se muestra en la liquidación.

---

## 15. Mantenimiento rápido

- **Añadir o cambiar una carrera:** editar `hechos.pl` (carrera, pilotos,
  apuestas, eventos, lecturas) y reiniciar.
- **Cambiar una regla:** editar `reglas.pl`, ejecutar la suite y reiniciar.
- **Añadir un endpoint:** declarar `http_handler` en `servidor.pl`, apoyarse en
  predicados de `reglas.pl` y convertir con `a_json/2`.
- **Añadir una prueba:** agregar un bloque `begin_tests/end_tests` en
  `tests/reglas_tests.pl`, consultando libre y comparando después.
- **Antes de desplegar:** `swipl -g run_tests -t halt tests/reglas_tests.pl`,
  copiar archivos, `sudo systemctl restart gemelo` y verificar
  `/api/carreras` y `/api/estado?carrera=c1`.

