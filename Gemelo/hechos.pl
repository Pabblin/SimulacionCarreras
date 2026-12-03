/* =====================================================================
   hechos.pl — Escenario del gemelo digital (proyecto #75, carreras simuladas)

   Toda la suerte de las carreras entra aquí como hechos: eventos, tiempos
   y lecturas. Nada se sortea ni se mide con el reloj del sistema: el
   «ahora» es el hecho ahora/1, en milésimas de segundo desde la apertura
   de apuestas.

   Escala reducida del problema: 6 pilotos, 10 vueltas, 8 apostadores y
   12 apuestas por carrera. Se cargan tres carreras:

     c1 — carrera completa: ejercita las situaciones 1 a 4
          (apuesta en la salida, safety car con tres paradas, piloto
          callado y fotofinish con liquidación parimutuel).
     c2 — carrera suspendida por lluvia con cancelación anotada solo en
          la bitácora (situación 5, «no se sabe»).
     c3 — carrera cancelada con la dirección confirmada, corrida a más de
          la mitad, con resultado y pozo sin ganadores (situaciones 4-5).

   Los apodos de apostadores, números de piloto y apuesta, las 50 fichas
   y los instantes son del ejercicio (ver SUPUESTOS.md).
   ===================================================================== */

/* El «ahora» es un hecho del modelo, no una llamada al reloj del sistema.
   Cada carrera carga su estado más reciente; la API puede consultar
   estados intermedios con el parámetro ?ahora=... sin tocar este hecho. */
:- dynamic(ahora/1).
ahora(920000).            % c1 terminada y lista para liquidar

% los hechos de cada carrera se agrupan por carrera, no por predicado
:- discontiguous evento/4.
:- discontiguous lectura/5.

/* ---------------------------------------------------------------------
   Carreras y pilotos
   --------------------------------------------------------------------- */
carrera(c1, 10).
carrera(c2, 10).
carrera(c3, 10).

piloto(p1, c1). piloto(p2, c1). piloto(p3, c1).
piloto(p4, c1). piloto(p5, c1). piloto(p6, c1).

piloto(q1, c2). piloto(q2, c2). piloto(q3, c2).
piloto(q4, c2). piloto(q5, c2). piloto(q6, c2).

piloto(r1, c3). piloto(r2, c3). piloto(r3, c3).
piloto(r4, c3). piloto(r5, c3). piloto(r6, c3).

salida_programada(c1, 50000).
salida_programada(c2, 50000).
salida_programada(c3, 50000).

/* ---------------------------------------------------------------------
   Apuestas (a ganador, parimutuel). apuesta/4 no trae hora: los relojes
   de cada apuesta entran como eventos (recibida por el servidor,
   hora_declarada por el aparato). Un aparato sin hora es simplemente un
   evento que no existe (a3).
   --------------------------------------------------------------------- */
apuesta(a1,  mariana, p3, 50).
apuesta(a2,  sofia,   p1, 30).
apuesta(a3,  carlos,  p4, 20).
apuesta(a4,  diego,   p5, 40).
apuesta(a5,  elena,   p1, 60).
apuesta(a6,  hugo,    p2, 45).
apuesta(a7,  luis,    p4, 55).
apuesta(a8,  rosa,    p6, 25).
apuesta(a9,  sofia,   p1, 35).
apuesta(a10, carlos,  p2, 15).
apuesta(a11, elena,   p5, 10).
apuesta(a12, diego,   p3, 20).

apuesta(a13, sofia,   q1, 25).
apuesta(a14, luis,    q2, 30).
apuesta(a15, rosa,    q3, 20).
apuesta(a16, hugo,    q1, 15).
apuesta(a17, diego,   q2, 50).

apuesta(a18, elena,   r1, 30).
apuesta(a19, mariana, r2, 25).
apuesta(a20, carlos,  r3, 45).

/* ---------------------------------------------------------------------
   Rangos de valores posibles (no los típicos).
   --------------------------------------------------------------------- */
rango(tiempo_vuelta, 70000, 100000).
rango(fichas_apuesta, 1, 100).
rango(vueltas_carrera, 5, 50).
rango(comision_casa, 0, 20).

/* =====================================================================
   EVENTOS c1
   La bitácora llega desordenada: el orden de los hechos no importa.
   Fuente: servidor | aparato | cronometraje | direccion | bitacora
   ===================================================================== */
evento(servidor, c1, apertura_apuestas, 0).
evento(direccion, c1, salida_real, 50800).        % salió 800 ms tarde de lo programado

% apuestas: instante de recepción del servidor y hora declarada por el aparato
evento(servidor, a1,  recibida, 50500).           % Mariana: casi con la salida
evento(aparato,  a1,  hora_declarada, 49900).
evento(servidor, a2,  recibida, 50800).           % exactamente con la salida real
evento(aparato,  a2,  hora_declarada, 50300).
evento(servidor, a3,  recibida, 48000).           % Carlos: aparato sin hora (no hay evento)
evento(servidor, a4,  recibida, 55000).           % claramente después de la salida
evento(aparato,  a4,  hora_declarada, 54800).
evento(servidor, a5,  recibida, 20000).
evento(aparato,  a5,  hora_declarada, 19800).
evento(servidor, a6,  recibida, 30000).
evento(aparato,  a6,  hora_declarada, 30100).
evento(servidor, a7,  recibida, 44000).
evento(aparato,  a7,  hora_declarada, 43800).
evento(servidor, a8,  recibida, 15000).
evento(aparato,  a8,  hora_declarada, 14900).
evento(servidor, a9,  recibida, 25000).
evento(aparato,  a9,  hora_declarada, 24900).
evento(servidor, a10, recibida, 35000).
evento(aparato,  a10, hora_declarada, 35200).
evento(servidor, a11, recibida, 42000).           % relojes en desacuerdo: 6000 ms
evento(aparato,  a11, hora_declarada, 36000).
evento(servidor, a12, recibida, 46000).
evento(aparato,  a12, hora_declarada, 45900).

% safety car y las tres paradas (situación 2)
evento(direccion, c1, safety_car, 460000).        % el safety car sale a pista
evento(bitacora, p5,  adelantamiento, 460000).    % empata con la salida del safety car
evento(bitacora, p6,  entra_pits, 462500).
evento(bitacora, p2,  entra_pits, 464000).
evento(bitacora, p5,  entra_pits, 466000).
evento(bitacora, p6,  adelantamiento, 490000).    % con la carrera neutralizada: no cabe
evento(direccion, c1, reanudacion, 520000).

% piloto callado (situación 3)
evento(direccion, p4, fuera_de_carrera, 690000).  % la dirección declara a p4 fuera

% llegadas a meta y fin (situación 4: fotofinish p1-p2 en 868000)
evento(cronometraje, p1, llegada_meta, 868000).
evento(cronometraje, p2, llegada_meta, 868000).
evento(cronometraje, p3, llegada_meta, 880800).
evento(cronometraje, p5, llegada_meta, 887800).
evento(cronometraje, p6, llegada_meta, 898800).
evento(direccion, c1, bandera_cuadros, 868500).

/* Lecturas de vuelta (cronometraje). p4 deja de reportar tras la vuelta 5;
   p5 pierde el reporte de la vuelta 7; p4 tiene un registro tardío de la
   vuelta 8, posterior a su declaración de fuera. */
lectura(p1,  1, tiempo_vuelta, 78000, 128800).
lectura(p1,  2, tiempo_vuelta, 79500, 208300).
lectura(p1,  3, tiempo_vuelta, 78200, 286500).
lectura(p1,  4, tiempo_vuelta, 80000, 366500).
lectura(p1,  5, tiempo_vuelta, 78800, 445300).
lectura(p1,  6, tiempo_vuelta, 102000, 547300).
lectura(p1,  7, tiempo_vuelta, 85000, 632300).
lectura(p1,  8, tiempo_vuelta, 79000, 711300).
lectura(p1,  9, tiempo_vuelta, 78400, 789700).
lectura(p1, 10, tiempo_vuelta, 78300, 868000).

lectura(p2,  1, tiempo_vuelta, 79000, 129800).
lectura(p2,  2, tiempo_vuelta, 78600, 208400).
lectura(p2,  3, tiempo_vuelta, 79200, 287600).
lectura(p2,  4, tiempo_vuelta, 78300, 365900).
lectura(p2,  5, tiempo_vuelta, 78800, 444700).
lectura(p2,  6, tiempo_vuelta, 103000, 547700).
lectura(p2,  7, tiempo_vuelta, 84000, 631700).
lectura(p2,  8, tiempo_vuelta, 78900, 710600).
lectura(p2,  9, tiempo_vuelta, 78400, 789000).
lectura(p2, 10, tiempo_vuelta, 79000, 868000).

lectura(p3,  1, tiempo_vuelta, 80200, 131000).
lectura(p3,  2, tiempo_vuelta, 79800, 210800).
lectura(p3,  3, tiempo_vuelta, 80500, 291300).
lectura(p3,  4, tiempo_vuelta, 79900, 371200).
lectura(p3,  5, tiempo_vuelta, 80100, 451300).
lectura(p3,  6, tiempo_vuelta, 104000, 555300).
lectura(p3,  7, tiempo_vuelta, 86000, 641300).
lectura(p3,  8, tiempo_vuelta, 80000, 721300).
lectura(p3,  9, tiempo_vuelta, 79600, 800900).
lectura(p3, 10, tiempo_vuelta, 79900, 880800).

lectura(p4,  1, tiempo_vuelta, 81500, 132300).
lectura(p4,  2, tiempo_vuelta, 81200, 213500).
lectura(p4,  3, tiempo_vuelta, 81800, 295300).
lectura(p4,  4, tiempo_vuelta, 81000, 376300).
lectura(p4,  5, tiempo_vuelta, 81400, 457700).
lectura(p4,  8, tiempo_vuelta, 82000, 721300).    % registro tardío: contradice la declaración

lectura(p5,  1, tiempo_vuelta, 80900, 131700).
lectura(p5,  2, tiempo_vuelta, 80700, 212400).
lectura(p5,  3, tiempo_vuelta, 81100, 293500).
lectura(p5,  4, tiempo_vuelta, 80600, 374100).
lectura(p5,  5, tiempo_vuelta, 80800, 454900).
lectura(p5,  6, tiempo_vuelta, 105000, 559900).
lectura(p5,  8, tiempo_vuelta, 81200, 675300).    % la vuelta 7 se perdió en el cronometraje
lectura(p5,  9, tiempo_vuelta, 80700, 756000).
lectura(p5, 10, tiempo_vuelta, 81000, 837000).

lectura(p6,  1, tiempo_vuelta, 82100, 132900).
lectura(p6,  2, tiempo_vuelta, 81900, 214800).
lectura(p6,  3, tiempo_vuelta, 82500, 297300).
lectura(p6,  4, tiempo_vuelta, 81800, 379100).
lectura(p6,  5, tiempo_vuelta, 82000, 461100).
lectura(p6,  6, tiempo_vuelta, 106000, 567100).
lectura(p6,  7, tiempo_vuelta, 85500, 652600).
lectura(p6,  8, tiempo_vuelta, 82300, 734900).
lectura(p6,  9, tiempo_vuelta, 81700, 816600).
lectura(p6, 10, tiempo_vuelta, 82200, 898800).

/* =====================================================================
   EVENTOS c2 — suspendida por lluvia; cancelación anotada solo en la
   bitácora (situación 5, «no se sabe» hasta que la dirección confirme).
   ===================================================================== */
evento(servidor, c2, apertura_apuestas, 0).
evento(direccion, c2, salida_real, 50000).
evento(servidor, a13, recibida, 20000).
evento(aparato,  a13, hora_declarada, 19900).
evento(servidor, a14, recibida, 25000).
evento(aparato,  a14, hora_declarada, 25100).
evento(servidor, a15, recibida, 30000).
evento(aparato,  a15, hora_declarada, 29900).
evento(servidor, a16, recibida, 35000).
evento(aparato,  a16, hora_declarada, 34900).
evento(servidor, a17, recibida, 420000).          % llega con la carrera ya detenida
evento(aparato,  a17, hora_declarada, 419500).
evento(direccion, c2, lluvia_fuerte, 380000).
evento(direccion, c2, suspension, 400000).
evento(bitacora, c2, cancelacion, 410000).        % solo la bitácora; la dirección no confirma

lectura(q1, 1, tiempo_vuelta, 82000, 132000).
lectura(q1, 2, tiempo_vuelta, 82000, 214000).
lectura(q1, 3, tiempo_vuelta, 82000, 296000).
lectura(q1, 4, tiempo_vuelta, 82000, 378000).
lectura(q2, 1, tiempo_vuelta, 82000, 135000).
lectura(q2, 2, tiempo_vuelta, 82000, 217000).
lectura(q2, 3, tiempo_vuelta, 82000, 299000).
lectura(q2, 4, tiempo_vuelta, 82000, 381000).
lectura(q3, 1, tiempo_vuelta, 82000, 138000).
lectura(q3, 2, tiempo_vuelta, 82000, 220000).
lectura(q3, 3, tiempo_vuelta, 82000, 302000).
lectura(q3, 4, tiempo_vuelta, 82000, 384000).
lectura(q4, 1, tiempo_vuelta, 82000, 141000).
lectura(q4, 2, tiempo_vuelta, 82000, 223000).
lectura(q4, 3, tiempo_vuelta, 82000, 305000).
lectura(q4, 4, tiempo_vuelta, 82000, 387000).
lectura(q5, 1, tiempo_vuelta, 82000, 144000).
lectura(q5, 2, tiempo_vuelta, 82000, 226000).
lectura(q5, 3, tiempo_vuelta, 82000, 308000).
lectura(q5, 4, tiempo_vuelta, 82000, 390000).
lectura(q6, 1, tiempo_vuelta, 82000, 147000).
lectura(q6, 2, tiempo_vuelta, 82000, 229000).
lectura(q6, 3, tiempo_vuelta, 82000, 311000).
lectura(q6, 4, tiempo_vuelta, 82000, 393000).

/* =====================================================================
   EVENTOS c3 — lluvia tras correrse 8 vueltas; la dirección sí confirma
   la cancelación. Con 8 vueltas ≥ mínimo hay resultado válido y se paga
   por las posiciones al momento de suspender. Nadie apostó por el líder
   r6: pozo sin ganadores (situación 4).
   ===================================================================== */
evento(servidor, c3, apertura_apuestas, 0).
evento(direccion, c3, salida_real, 50000).
evento(servidor, a18, recibida, 20000).
evento(aparato,  a18, hora_declarada, 19900).
evento(servidor, a19, recibida, 25000).
evento(aparato,  a19, hora_declarada, 24900).
evento(servidor, a20, recibida, 30000).
evento(aparato,  a20, hora_declarada, 29900).
evento(direccion, c3, lluvia_fuerte, 660000).
evento(direccion, c3, suspension, 690000).
evento(direccion, c3, cancelacion, 700000).       % confirmada por la dirección

lectura(r1, 1, tiempo_vuelta, 78000, 132000).
lectura(r1, 2, tiempo_vuelta, 78000, 210000).
lectura(r1, 3, tiempo_vuelta, 78000, 288000).
lectura(r1, 4, tiempo_vuelta, 78000, 366000).
lectura(r1, 5, tiempo_vuelta, 78000, 444000).
lectura(r1, 6, tiempo_vuelta, 78000, 522000).
lectura(r1, 7, tiempo_vuelta, 78000, 600000).
lectura(r1, 8, tiempo_vuelta, 78000, 678000).
lectura(r2, 1, tiempo_vuelta, 78000, 134000).
lectura(r2, 2, tiempo_vuelta, 78000, 212000).
lectura(r2, 3, tiempo_vuelta, 78000, 290000).
lectura(r2, 4, tiempo_vuelta, 78000, 368000).
lectura(r2, 5, tiempo_vuelta, 78000, 446000).
lectura(r2, 6, tiempo_vuelta, 78000, 524000).
lectura(r2, 7, tiempo_vuelta, 78000, 602000).
lectura(r2, 8, tiempo_vuelta, 78000, 680000).
lectura(r3, 1, tiempo_vuelta, 78000, 130000).
lectura(r3, 2, tiempo_vuelta, 78000, 208000).
lectura(r3, 3, tiempo_vuelta, 78000, 286000).
lectura(r3, 4, tiempo_vuelta, 78000, 364000).
lectura(r3, 5, tiempo_vuelta, 78000, 442000).
lectura(r3, 6, tiempo_vuelta, 78000, 520000).
lectura(r3, 7, tiempo_vuelta, 78000, 598000).
lectura(r3, 8, tiempo_vuelta, 78000, 676000).
lectura(r4, 1, tiempo_vuelta, 78000, 136000).
lectura(r4, 2, tiempo_vuelta, 78000, 214000).
lectura(r4, 3, tiempo_vuelta, 78000, 292000).
lectura(r4, 4, tiempo_vuelta, 78000, 370000).
lectura(r4, 5, tiempo_vuelta, 78000, 448000).
lectura(r4, 6, tiempo_vuelta, 78000, 526000).
lectura(r4, 7, tiempo_vuelta, 78000, 604000).
lectura(r4, 8, tiempo_vuelta, 78000, 684000).
lectura(r5, 1, tiempo_vuelta, 78000, 138000).
lectura(r5, 2, tiempo_vuelta, 78000, 216000).
lectura(r5, 3, tiempo_vuelta, 78000, 294000).
lectura(r5, 4, tiempo_vuelta, 78000, 372000).
lectura(r5, 5, tiempo_vuelta, 78000, 450000).
lectura(r5, 6, tiempo_vuelta, 78000, 528000).
lectura(r5, 7, tiempo_vuelta, 78000, 606000).
lectura(r5, 8, tiempo_vuelta, 78000, 686000).
lectura(r6, 1, tiempo_vuelta, 78000, 128000).
lectura(r6, 2, tiempo_vuelta, 78000, 206000).
lectura(r6, 3, tiempo_vuelta, 78000, 284000).
lectura(r6, 4, tiempo_vuelta, 78000, 362000).
lectura(r6, 5, tiempo_vuelta, 78000, 440000).
lectura(r6, 6, tiempo_vuelta, 78000, 518000).
lectura(r6, 7, tiempo_vuelta, 78000, 596000).
lectura(r6, 8, tiempo_vuelta, 78000, 674000).
