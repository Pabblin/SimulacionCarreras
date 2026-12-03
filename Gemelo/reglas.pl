/* =====================================================================
   reglas.pl — Modelo lógico del gemelo digital (proyecto #75)

   Todo lo que la carrera «decide» se deduce aquí, de los hechos de
   hechos.pl. La interfaz solo consulta y muestra: ninguna regla vive
   fuera de este archivo. Sin get_time, sin random, sin fecha del
   sistema: el «ahora» es el hecho ahora/1.

   Lógica de tres valores: toda condición distingue si / no / no_se_sabe.
   La negación por fallo de Prolog («\+») solo se usa cuando la ausencia
   del hecho ES el dato (p. ej. un aparato sin hora es un evento que no
   existe), nunca para confundir «no» con «no se sabe».

   Reglas escritas (se citan por su Id en toda explicación):
     R-FUENTES        la apertura la registra el servidor; el resto de la
                      etapa y los abandonos, solo la dirección. Lo que
                      anota solo la bitácora no basta.
     R-ETAPA          la etapa es el último evento que define etapa, con
                      instante <= el consultado.
     R-VENTANA        el reloj que manda es el del servidor; el del
                      aparato contrasta; la ventana cierra con la salida
                      real y el instante exacto de la salida cuenta como
                      cerrada.
     R-DUDA           al liquidar, las apuestas «no se sabe» por sus
                      relojes se juzgan solo con el reloj del servidor.
     R-EVENTOS        cada evento cabe solo en ciertas etapas.
     R-ORDENES        eventos empatados: solo cuentan los órdenes donde
                      cada evento cabe en su etapa.
     R-ESTADOS        sin declaración de la dirección, el silencio es
                      «no se sabe», nunca «abandonó».
     R-SILENCIO       el silencio pasa de normal cuando supera una vuelta
                      máxima típica; si otros también callan, apunta al
                      sistema.
     R-CONTRADICCION  un registro posterior a una declaración de fuera es
                      una contradicción señalada; la declaración manda.
     R-CLASIF         la clasificación para pagar sale de las llegadas a
                      meta, o de las posiciones al suspender.
     R-EMPATE         dos pilotos con el mismo tiempo en milésimas son un
                      empate explícito y ganan juntos.
     R-LIQUIDACION    parimutuel en enteros; comisión (S10); el residuo
                      del reparto entero queda para la casa (S11).
     R-SINGANADORES   pozo sin apuestas ganadoras se reembolsa entero y
                      sin comisión (S12).
     R-RESULTADO      una carrera detenida solo tiene resultado válido si
                      los pilotos en carrera completaron el mínimo de
                      vueltas (S13).
     R-RECHAZO        la apuesta recibida tras la salida (o con la
                      carrera detenida) se rechaza y se reembolsa.
     R-DECIDE         la decisión se deduce de la etapa en el «ahora».

   Los supuestos S* están en SUPUESTOS.md.
   ===================================================================== */

:- use_module(library(lists)).
:- use_module(library(apply)).
:- use_module(library(aggregate)).

:- prolog_load_context(directory, Dir),
   atom_concat(Dir, '/hechos.pl', FHechos),
   ensure_loaded(FHechos).

/* ---------------------------------------------------------------------
   El «ahora» y las hipótesis.
   evento_visible/4 es la única puerta por la que las reglas miran los
   eventos: los hechos evento/4 más los evento_hip/4 que añade temporal-
   mente hipotesis_en/5 para contestar «¿qué pasaría si...?». ahora_param/1
   permite a la API consultar estados intermedios sin tocar el hecho ahora/1.
   Ambos son hechos por hilo: dos peticiones simultáneas al servidor no se
   ven la una a la otra.
   --------------------------------------------------------------------- */
:- thread_local(evento_hip/4).
:- thread_local(ahora_param/1).

evento_visible(F, S, E, T) :- evento(F, S, E, T).
evento_visible(F, S, E, T) :- evento_hip(F, S, E, T), !.

el_ahora(A) :- ahora_param(A), !.
el_ahora(A) :- ahora(A).

% consulta en otro instante sin modificar el hecho ahora/1
con_ahora(T, Goal) :-
    ( var(T) -> call(Goal)
    ; setup_call_cleanup(asserta(ahora_param(T)),
                         call(Goal),
                         retractall(ahora_param(_)))
    ).

/* ---------------------------------------------------------------------
   Supuestos del estudiante (S-*, ver SUPUESTOS.md)
   --------------------------------------------------------------------- */
umbral_reloj(5000).           % S2: desacuerdo servidor<->aparato (ms) que vuelve dudosa la hora
comision_pct(10).             % S10: comisión de la casa, en por ciento
minimo_vueltas_resultado(5).  % S13: vueltas completadas para tener resultado válido
% S7: silencio dudoso de un piloto = más de una vuelta máxima típica
umbral_silencio(U) :- rango(tiempo_vuelta, _, U).

/* =====================================================================
   R-VENTANA — ¿cuenta la apuesta? Una sola regla para todas las apuestas.
   Las cláusulas son mutuamente excluyentes: no hacen falta cortes y la
   consulta funciona con la apuesta ligada o libre.
   ===================================================================== */
instante_servidor(Ap, T) :- evento_visible(servidor, Ap, recibida, T).
instante_aparato(Ap, T)  :- evento_visible(aparato, Ap, hora_declarada, T).

% un aparato sin hora es simplemente un evento que no existe
sin_hora_de_aparato(Ap) :-
    apuesta(Ap, _, _, _),
    \+ evento_visible(aparato, Ap, hora_declarada, _).

salida_real(C, T) :- evento_visible(direccion, C, salida_real, T).

% la salida que juzga es la real; si no se registró, se usa la programada y se dice
salida_juzgada(C, T, salida_real) :- salida_real(C, T).
salida_juzgada(C, T, salida_programada) :-
    \+ salida_real(C, _),
    salida_programada(C, T).

ventana_apuesta(Ap, C, cuenta, Razon, Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    instante_servidor(Ap, Ts), instante_aparato(Ap, Ta),
    salida_juzgada(C, Tsal, Fuente),
    umbral_reloj(U), Dif is abs(Ts - Ta), Dif =< U,
    Ts < Tsal,
    Razon = recibida_antes_de_la_salida_con_relojes_acordes,
    Ev = [reloj_servidor(Ap, Ts), reloj_aparato(Ap, Ta), diferencia_relojes(Dif),
          umbral_reloj(U), salida_usada(Fuente, Tsal),
          regla('R-VENTANA', 'cuenta lo que el servidor recibió antes de la salida (S1: manda el reloj del servidor; S5: la salida real), con la hora del aparato contrastada dentro del umbral')], !.

ventana_apuesta(Ap, C, no_cuenta, Razon, Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    instante_servidor(Ap, Ts), instante_aparato(Ap, Ta),
    salida_juzgada(C, Tsal, Fuente),
    umbral_reloj(U), Dif is abs(Ts - Ta), Dif =< U,
    Ts >= Tsal,
    Razon = ventana_cerrada_en_la_salida,
    Ev = [reloj_servidor(Ap, Ts), reloj_aparato(Ap, Ta), diferencia_relojes(Dif),
          umbral_reloj(U), salida_usada(Fuente, Tsal),
          condicion(llego_en_el_mismo_instante_o_despues_de_la_salida(Ts, Tsal)),
          regla('R-VENTANA', 'la ventana cierra con la salida real y el instante exacto de la salida cuenta como cerrada (S4)')], !.

ventana_apuesta(Ap, C, no_se_sabe, sin_hora_de_aparato, Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    instante_servidor(Ap, Ts), sin_hora_de_aparato(Ap),
    !,
    Ev = [reloj_servidor(Ap, Ts),
          dato_que_falta('la hora declarada por el aparato'),
          regla('R-VENTANA', 'sin hora del aparato el veredicto es «no se sabe»: no hay con qué contrastar (S3)')].

ventana_apuesta(Ap, C, no_se_sabe, relojes_en_desacuerdo(Dif), Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    instante_servidor(Ap, Ts), instante_aparato(Ap, Ta),
    umbral_reloj(U), Dif is abs(Ts - Ta), Dif > U,
    !,
    Ev = [reloj_servidor(Ap, Ts), reloj_aparato(Ap, Ta), diferencia_relojes(Dif),
          umbral_reloj(U),
          dato_que_falta('la causa del desacuerdo entre los dos relojes'),
          regla('R-VENTANA', 'con los relojes en desacuerdo más allá del umbral no se puede establecer con claridad si llegó antes o después (S2)')].

ventana_apuesta(Ap, C, no_se_sabe, sin_registro_del_servidor, Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    \+ instante_servidor(Ap, _),
    !,
    Ev = [dato_que_falta('el instante en que el servidor recibió la apuesta'),
          regla('R-VENTANA', 'el reloj que manda es el del servidor; sin ese reloj no se juzga')].

/* =====================================================================
   R-ETAPA — etapa de la carrera en un instante
   ===================================================================== */
% qué etapa deja cada evento que define etapa
etapa_de_evento(apertura_apuestas, apuestas_abiertas).
etapa_de_evento(salida_real, en_curso).
etapa_de_evento(safety_car, neutralizada).
etapa_de_evento(reanudacion, en_curso).
etapa_de_evento(suspension, suspendida).
etapa_de_evento(cancelacion, cancelada).
etapa_de_evento(bandera_cuadros, terminada).

cabeza_definidora(E) :- etapa_de_evento(E, _).

% R-FUENTES: la apertura la registra el servidor; el resto de la etapa,
% solo la dirección. Lo que anota la bitácora no define la etapa.
fuente_de_etapa(servidor, apertura_apuestas).
fuente_de_etapa(direccion, _).

punto_etapa(C, T, Etapa) :-
    evento_visible(F, C, E, T),
    etapa_de_evento(E, Etapa),
    fuente_de_etapa(F, E).

etapa_en(C, T, Etapa, Ev) :-
    carrera(C, _),
    findall(Ti-Et, (punto_etapa(C, Ti, Et), Ti =< T), Puntos),
    ( Puntos == [] ->
        Etapa = pre_apertura,
        Ev = [regla('R-ETAPA', 'la etapa es el último evento que define etapa con instante <= el consultado'),
              nota('sin eventos de etapa registrados al instante dado')]
    ; max_member(Tu-_, Puntos),
      findall(Et2, member(Tu-Et2, Puntos), EnTu),
      sort(EnTu, Unicas),
      ( Unicas = [Etapa] ->
          Ev = [regla('R-ETAPA', 'la etapa es el último evento que define etapa con instante <= el consultado'),
                ultimo_cambio_de_etapa(Tu, Etapa)]
      ; Etapa = no_se_sabe,
        Ev = [regla('R-ETAPA', 'la etapa es el último evento que define etapa con instante <= el consultado'),
              conflicto(dos_cambios_de_etapa_en_el_mismo_instante(Tu, Unicas))]
      )
    ).

% etapa en T según los eventos que definen etapa ya ocurridos (fondo + previos)
etapa_con(_C, Fondo, Previas, T, Etapa) :-
    append(Fondo, Previas, Todas),
    findall(Ti-Ev,
            ( member(ev(_, _, Ev, Ti), Todas), es_transicion_etapa(ev(_, _, Ev, Ti)),
              Ti =< T ),
            Puntos),
    ( Puntos == [] -> Etapa = pre_apertura
    ; max_member(Tmax-_, Puntos),
      findall(Ev, member(Tmax-Ev, Puntos), Evs),
      sort(Evs, Unicos),
      ( Unicos = [Unico] -> etapa_de_evento(Unico, Etapa)
      ; Etapa = no_se_sabe
      )
    ).

/* =====================================================================
   R-EVENTOS — ¿cabe este evento en esta etapa?
   ===================================================================== */
% S6: las paradas en pits sí caben con la carrera neutralizada;
% los adelantamientos no (la neutralización congela la clasificación).
cabe_en(adelantamiento, [en_curso]).
cabe_en(entra_pits, [en_curso, neutralizada]).
cabe_en(llegada_meta, [en_curso, terminada]).
cabe_en(salida_real, [pre_apertura, apuestas_abiertas]).
cabe_en(bandera_cuadros, [en_curso]).

etapa_de_sujeto(C, C) :- carrera(C, _).
etapa_de_sujeto(P, C) :- piloto(P, C).
etapa_de_sujeto(Ap, C) :- apuesta(Ap, _, P, _), piloto(P, C).

% R-FUENTES: una anotación de etapa sin la fuente con autoridad no define la etapa
evento_valido(F, S, E, T, no_define_la_etapa(F), Ev) :-
    evento_visible(F, S, E, T), etapa_de_evento(E, _), \+ fuente_de_etapa(F, E), !,
    Ev = [regla('R-FUENTES', 'solo la dirección cambia la etapa: esta anotación se registra, no define la etapa y deja la decisión en «no se sabe»')].

evento_valido(F, S, E, T, define_etapa(E), Ev) :-
    evento_visible(F, S, E, T), es_transicion_etapa(ev(F, S, E, T)), !,
    Ev = [nota('evento que define la etapa; no se juzga como posible o imposible')].

% R-FUENTES: los abandonos los declara solo la dirección. Su declaración se
% toma como cierta y no cambia la etapa; de otra fuente, no vale.
evento_valido(direccion, S, E, T, si, Ev) :-
    evento_visible(direccion, S, E, T), declaracion(E), !,
    Ev = [regla('R-FUENTES', 'la dirección declara; la declaración se toma como cierta y no cambia la etapa')].

evento_valido(F, S, E, T, no, Ev) :-
    evento_visible(F, S, E, T), declaracion(E), F \= direccion, !,
    Ev = [regla('R-FUENTES', 'solo la dirección puede declarar a un piloto fuera; esta anotación no vale')].

% los relojes de una apuesta no dependen de la etapa: los juzga R-VENTANA
evento_valido(F, S, E, T, reloj_de_apuesta, Ev) :-
    evento_visible(F, S, E, T), apuesta(S, _, _, _), evento_de_reloj(E), !,
    Ev = [nota('registro del reloj de una apuesta; si cuenta se decide con R-VENTANA')].

evento_valido(F, S, E, T, ambiguo(depende_del_orden_con(Tie)), Ev) :-
    evento_visible(F, S, E, T),
    \+ cabeza_definidora(E), cabe_en(E, _),
    etapa_de_sujeto(S, C),
    findall(ev(F2, S2, E2, T),
            ( evento_visible(F2, S2, E2, T), es_transicion_etapa(ev(F2, S2, E2, T)),
              etapa_de_sujeto(S2, C) ),
            Tie),
    Tie \= [], !,
    Ev = [nota('el evento empata con un cambio de etapa; su validez depende del orden'),
          regla('R-ORDENES', 'los eventos con el mismo instante se ordenan de más de una forma; solo cuentan los órdenes compatibles')].

evento_valido(F, S, E, T, si, Ev) :-
    evento_visible(F, S, E, T), \+ cabeza_definidora(E),
    etapa_de_sujeto(S, C), etapa_en(C, T, Etapa, _),
    cabe_en(E, EtapasCabe), member(Etapa, EtapasCabe), !,
    Ev = [etapa_en_el_instante(T, Etapa), cabe_en_etapas(E, EtapasCabe),
          regla('R-EVENTOS', 'el evento cabe en la etapa deducida en su instante')].

evento_valido(F, S, E, T, no, Ev) :-
    evento_visible(F, S, E, T), \+ cabeza_definidora(E),
    etapa_de_sujeto(S, C), etapa_en(C, T, Etapa, _),
    cabe_en(E, EtapasCabe), \+ member(Etapa, EtapasCabe), !,
    Ev = [etapa_en_el_instante(T, Etapa), cabe_en_etapas(E, EtapasCabe),
          regla('R-EVENTOS', 'el evento no cabe en la etapa deducida; se registra pero no tiene efecto')].

% lo que no es etapa, declaración, reloj ni tiene regla escrita se registra
% sin juicio. Las negaciones impiden que se alcance pidiendo la respuesta
% ya escrita (ver estado_piloto_en/5).
evento_valido(F, S, E, T, sin_regla, Ev) :-
    evento_visible(F, S, E, T),
    \+ etapa_de_evento(E, _), \+ declaracion(E), \+ evento_de_reloj(E),
    \+ cabe_en(E, _), !,
    Ev = [nota('no hay regla escrita para este evento; se registra sin juicio')].

% declaraciones sobre un piloto
declaracion(fuera_de_carrera).
declaracion(abandono).

% eventos que solo son el reloj de una apuesta
evento_de_reloj(recibida).
evento_de_reloj(hora_declarada).

eventos_posibles_en_etapa(Etapa, Es) :-
    findall(E, (cabe_en(E, Etapas), member(Etapa, Etapas)), Es).

/* =====================================================================
   R-ORDENES — órdenes compatibles de una secuencia propuesta
   ===================================================================== */
% solo los eventos de ETAPA (los siete de etapa_de_evento/2) procedentes de
% una fuente con autoridad cambian la etapa (R-FUENTES). Los demás eventos
% de la dirección —una declaración de fuera de carrera, un parte de lluvia—
% se registran, pero no cambian la etapa ni entran en los órdenes.
es_transicion_etapa(ev(F, _, E, _)) :-
    etapa_de_evento(E, _),
    fuente_de_etapa(F, E).

% eventos que definen etapa y ya están en el modelo, fuera de los propuestos
fondo_de(C, Eventos, Fondo) :-
    findall(ev(F, S, E, T),
            ( evento_visible(F, S, E, T), es_transicion_etapa(ev(F, S, E, T)),
              etapa_de_sujeto(S, C),
              \+ member(ev(F, S, E, T), Eventos) ),
            Fondo).

secuencia_valida(C, Eventos, Orden, Ev) :-
    carrera(C, _),
    fondo_de(C, Eventos, Fondo),
    permutation(Eventos, Orden),
    validar_orden(C, Fondo, Orden, []),
    Ev = [regla('R-ORDENES', 'cada evento del orden debe caber en la etapa que habría en su instante considerando lo ya ocurrido antes en ese mismo orden')].

validar_orden(_, _, [], _).
validar_orden(C, Fondo, [ev(F, S, E, T)|Resto], Previas) :-
    ( es_transicion_etapa(ev(F, S, E, T)) ->
        true
    ; etapa_de_sujeto(S, C),
      etapa_con(C, Fondo, Previas, T, Etapa),
      cabe_en(E, EtapasCabe), member(Etapa, EtapasCabe)
    ),
    validar_orden(C, Fondo, Resto, [ev(F, S, E, T)|Previas]).

/* secuencia_propuesta/4: contesta sin fallar en silencio. Si algún orden
   es posible, los da todos; si ninguno, señala el evento que lo impide. */
secuencia_propuesta(C, Eventos, ordenes_validos(Ordenes), Ev) :-
    findall(Orden, secuencia_valida(C, Eventos, Orden, _), Ordenes),
    Ordenes \= [], !,
    Ev = [regla('R-ORDENES', 'órdenes compatibles con las etapas')].

secuencia_propuesta(C, Eventos, ningun_orden_valido(ev(F, S, E, T), Razon), Ev) :-
    fondo_de(C, Eventos, Fondo),
    findall(ev(F, S, E, T)-Razon,
            ( member(ev(F, S, E, T), Eventos),
              \+ es_transicion_etapa(ev(F, S, E, T)),
              razon_de_bloqueo(C, Fondo, [], F, S, E, T, Razon) ),
            Malos),
    Malos \= [], !,
    member(ev(F, S, E, T)-Razon, Malos),
    Ev = [regla('R-ORDENES', 'ningún orden es compatible; se señala el evento que lo impide')].

secuencia_propuesta(_, Eventos, ningun_orden_valido(sin_identificar, orden_incompatible_entre_eventos),
                    [regla('R-ORDENES', 'los eventos caben por separado pero ningún orden los hace compatibles entre sí'),
                     eventos(Eventos)]).

% por qué un evento que no cambia la etapa no cabe donde está
razon_de_bloqueo(_, _, _, F, _, E, _, no_define_la_etapa_por_su_fuente(F, E)) :-
    etapa_de_evento(E, _), \+ fuente_de_etapa(F, E), !.
razon_de_bloqueo(_, _, _, _, _, E, _, no_cabe_en_ninguna_etapa(E)) :-
    \+ cabe_en(E, _), !.
razon_de_bloqueo(C, Fondo, Previas, _, _, E, T,
                 no_cabe_en_la_etapa(Etapa, cabe_en_etapas(E, Etapas))) :-
    etapa_con(C, Fondo, Previas, T, Etapa),
    cabe_en(E, Etapas), \+ member(Etapa, Etapas).

/* ordenes_con_descarte/4: los órdenes válidos y los descartados, con el
   evento que descarta a cada uno y la etapa que lo decide. */
ordenes_con_descarte(C, Eventos, Validos, Descartados) :-
    fondo_de(C, Eventos, Fondo),
    findall(Orden, permutation(Eventos, Orden), Permutaciones),
    particion_ordenes(C, Fondo, Permutaciones, Validos, Descartados).

particion_ordenes(_, _, [], [], []).
particion_ordenes(C, Fondo, [Orden|Resto], Validos, Descartados) :-
    ( validar_orden(C, Fondo, Orden, []) ->
        particion_ordenes(C, Fondo, Resto, Validos2, Descartados),
        Validos = [Orden|Validos2]
    ; primer_no_cabe(C, Fondo, [], Orden, Malo, Razon),
      particion_ordenes(C, Fondo, Resto, Validos, Descartados2),
      Descartados = [orden_descartado(Orden, Malo, Razon)|Descartados2]
    ).

% recorre el orden acumulando los eventos ya procesados, como validar_orden,
% y se detiene en el primero que no cabe
primer_no_cabe(C, Fondo, Previas, [ev(F, S, E, T)|_], ev(F, S, E, T), Razon) :-
    \+ es_transicion_etapa(ev(F, S, E, T)),
    razon_de_bloqueo(C, Fondo, Previas, F, S, E, T, Razon), !.
primer_no_cabe(C, Fondo, Previas, [ev(F, S, E, T)|Resto], Malo, Razon) :-
    primer_no_cabe(C, Fondo, [ev(F, S, E, T)|Previas], Resto, Malo, Razon).

/* =====================================================================
   R-ESTADOS / R-SILENCIO — estado de cada piloto
   ===================================================================== */
declarado_fuera(P, T) :- evento_visible(direccion, P, fuera_de_carrera, T).
declarado_fuera(P, T) :- evento_visible(direccion, P, abandono, T).
llegada_meta(P, T)    :- evento_visible(cronometraje, P, llegada_meta, T).

% la primera declaración de la dirección, si la hubo antes del instante
primera_declaracion_fuera(P, Tinst, Td) :-
    findall(T, (declarado_fuera(P, T), T =< Tinst), Ts),
    Ts \= [],
    min_list(Ts, Td).

fuera_en(P, Tinst)    :- primera_declaracion_fuera(P, Tinst, _).
termino_en(P, Tinst)  :- llegada_meta(P, Tm), Tm =< Tinst.

% último reporte de vuelta del piloto hasta el instante; sin vueltas y con
% la carrera ya salida, la salida misma sirve de referencia
ultimo_reporte_antes(P, Tinst, Tult) :-
    piloto(P, C),
    findall(Tl, (lectura(P, _, _, _, Tl), Tl =< Tinst), Ls),
    ( Ls \= [] -> max_member(Tult, Ls)
    ; salida_real(C, Ts), Ts =< Tinst, Tult = Ts
    ).

% silencio dudoso: la carrera corre y el piloto lleva más de una vuelta
% máxima sin reportar, sin declaración de la dirección ni llegada a meta
callando_simple(C, P, Tinst) :-
    piloto(P, C),
    \+ fuera_en(P, Tinst),
    \+ termino_en(P, Tinst),
    etapa_en(C, Tinst, Etapa, _),
    member(Etapa, [en_curso, neutralizada]),
    umbral_silencio(U),
    ultimo_reporte_antes(P, Tinst, Tult),
    Tinst - Tult > U,
    !.
% la carrera terminó y el piloto ni llegó a meta ni fue declarado fuera
callando_simple(C, P, Tinst) :-
    piloto(P, C),
    \+ fuera_en(P, Tinst),
    \+ termino_en(P, Tinst),
    etapa_en(C, Tinst, terminada, _),
    !.

% S8: si otro piloto también calla, el silencio apunta al sistema y no al piloto
callando(C, P, Tinst, Desde, Atribucion, Otros) :-
    callando_simple(C, P, Tinst),
    umbral_silencio(U),
    ultimo_reporte_antes(P, Tinst, Tult),
    Desde is Tult + U,
    findall(Q, (piloto(Q, C), Q \== P, callando_simple(C, Q, Tinst)), Otros),
    ( Otros == [] -> Atribucion = piloto
    ; Atribucion = sistema(Otros)
    ),
    !.

estado_piloto_en(C, _, Tinst, inscrito, Ev) :-
    etapa_en(C, Tinst, Etapa, _),
    member(Etapa, [pre_apertura, apuestas_abiertas]), !,
    Ev = [nota('la carrera aún no sale; solo «inscrito»')].
estado_piloto_en(_, P, Tinst, termino(Tm), Ev) :-
    llegada_meta(P, Tm), Tm =< Tinst, !,
    Ev = [llegada_meta(P, Tm)].
estado_piloto_en(_, P, Tinst, abandono(declarado(Td)), Ev) :-
    primera_declaracion_fuera(P, Tinst, Td), !,
    findall(registro_posterior(lectura(P, V, Var, Val, Tl)),
            ( lectura(P, V, Var, Val, Tl), Tl > Td ),
            Contra),
    Ev = [ev(direccion, P, fuera_de_carrera, Td),
          regla('R-FUENTES', 'solo la dirección declara abandono'),
          regla('R-CONTRADICCION', 'un registro posterior a la declaración se marca como contradicción y no se acepta en silencio')
          | Contra].
estado_piloto_en(C, P, Tinst, no_se_sabe(callado(Atribucion)), Ev) :-
    callando(C, P, Tinst, Desde, Atribucion, Otros), !,
    Ev = [regla('R-ESTADOS', 'sin declaración de la dirección, el silencio es «no se sabe», nunca «abandonó»'),
          regla('R-SILENCIO', 'si otros pilotos también callan, la explicación apunta al sistema y no al piloto'),
          silencio_desde(Desde),
          otros_que_callan(Otros),
          dato_que_falta('un reporte de vuelta suyo, o la declaración de la dirección'),
          nota('sus apuestas no se pierden: se mantienen en espera')].
estado_piloto_en(_, P, Tinst, sigue, Ev) :-
    ultimo_reporte_antes(P, Tinst, Tult), !,
    Ev = [ultimo_reporte(P, Tult), nota('reporta dentro de lo esperado')].
estado_piloto_en(_, _, _, no_se_sabe(sin_datos), Ev) :-
    Ev = [nota('ni reportes ni declaraciones; no se sabe')].

% R-CONTRADICCION: lectura posterior a una declaración de fuera
contradiccion(P, ev(direccion, P, fuera_de_carrera, Td), lectura(P, V, Var, Val, Tl), Ev) :-
    lectura(P, V, Var, Val, Tl),
    primera_declaracion_fuera(P, Tl, Td),
    Ev = [regla('R-CONTRADICCION', 'el registro tardío de alguien declarado fuera se señala como contradicción; la declaración de la dirección sigue mandando hasta que el operador la revise')].

/* =====================================================================
   R-CLASIF / R-EMPATE — clasificación y ganadores
   ===================================================================== */
% llegadas a meta registradas hasta el instante
pares_llegada(C, Tinst, Pares) :-
    findall(T-P, (piloto(P, C), llegada_meta(P, T), T =< Tinst), Pares).

agrupar_mismo_instante([], []).
agrupar_mismo_instante([T-P|Resto], [[P|Ps]|Grupos]) :-
    mismos_t(T, Resto, Ps, Sobra),
    agrupar_mismo_instante(Sobra, Grupos).
mismos_t(_, [], [], []).
mismos_t(T, [T-Q|Resto], [Q|Ps], Sobra) :- !, mismos_t(T, Resto, Ps, Sobra).
mismos_t(_, Sobra, [], Sobra).

clasificacion_final(C, Tinst, Grupos, Ev) :-
    pares_llegada(C, Tinst, Pares),
    Pares \= [],
    msort(Pares, Ordenados),
    agrupar_mismo_instante(Ordenados, Grupos),
    Ev = [regla('R-CLASIF', 'la clasificación para pagar sale de los tiempos de llegada a meta, no de los adelantamientos'),
          llegadas_ordenadas(Ordenados)].

% quienes cruzan la meta con el tiempo mínimo: uno solo o un empate explícito
grupo_ganador(C, Tinst, Pilotos, Tgan, Ev) :-
    pares_llegada(C, Tinst, Pares),
    Pares \= [],
    msort(Pares, [Tgan-_|_]),
    findall(P, member(Tgan-P, Pares), Pilotos),
    Ev = [regla('R-EMPATE', 'quienes cruzan la meta con el mismo tiempo en milésimas son un empate explícito y ganan juntos; no se elige a nadie al azar'),
          tiempo_del_ganador_o_ganadores(Tgan),
          grupo_de_ganadores(Pilotos)].

% posiciones por el último reporte de cada piloto aún en carrera
pares_posicion(C, Tinst, Pares, Fuera) :-
    findall(T-P,
            ( piloto(P, C), \+ fuera_en(P, Tinst),
              ultimo_reporte_antes(P, Tinst, T) ),
            Pares),
    findall(P, (piloto(P, C), fuera_en(P, Tinst)), Fuera).

segundos([], []).
segundos([_-X|Resto], [X|Xs]) :- segundos(Resto, Xs).

clasificacion_provisional_en(C, Tinst, clasificacion_provisional(orden(Ordenados), fuera(Fuera)), Ev) :-
    pares_posicion(C, Tinst, Pares, Fuera),
    msort(Pares, ParesOrden),
    segundos(ParesOrden, Ordenados),
    Ev = [regla('R-CLASIF', 'sin resultado, la clasificación provisional ordena por el último reporte de vuelta')].

% quien va primero al instante dado: uno solo o un empate explícito
lideres_al(C, Tinst, Lideres) :-
    pares_posicion(C, Tinst, Pares, _),
    Pares \= [],
    msort(Pares, [Tmin-_|_]),
    findall(P, member(Tmin-P, Pares), Lideres).

% ganadores según la etapa: por llegada a meta (terminada) o por las
% posiciones al momento de suspender (cancelada/suspendida con resultado)
ganadores_en(C, Tinst, Ganadores, por_llegada_a_meta) :-
    etapa_en(C, Tinst, terminada, _), !,
    grupo_ganador(C, Tinst, Ganadores, _, _).
ganadores_en(C, Tinst, Ganadores, por_posiciones_al_suspender(Tsusp)) :-
    etapa_en(C, Tinst, Etapa, _), member(Etapa, [cancelada, suspendida]),
    resultado_valido_en(C, Tinst, si, _),
    evento_visible(direccion, C, suspension, Tsusp), Tsusp =< Tinst, !,
    lideres_al(C, Tsusp, Ganadores).
ganadores_en(_, _, [], sin_resultado).

/* =====================================================================
   R-RESULTADO — ¿hay resultado válido sobre el que pagar?
   ===================================================================== */
% vueltas completadas por el que menos lleva, entre los pilotos aún en carrera
vueltas_completadas_al(C, Tinst, NV) :-
    findall(MP,
            ( piloto(P, C), \+ fuera_en(P, Tinst),
              findall(V, (lectura(P, V, _, _, Tl), Tl =< Tinst), Vs),
              sort(Vs, VsUnicas), length(VsUnicas, MP) ),
            MPs),
    ( MPs == [] -> NV = 0
    ; min_list(MPs, NV)
    ).

resultado_valido_en(C, Tinst, si, Ev) :-
    etapa_en(C, Tinst, terminada, _), !,
    Ev = [regla('R-RESULTADO', 'carrera terminada: el resultado sale de las llegadas a meta')].
resultado_valido_en(C, Tinst, Validez, Ev) :-
    etapa_en(C, Tinst, Etapa, _), member(Etapa, [suspendida, cancelada]),
    evento_visible(direccion, C, suspension, Tsusp), Tsusp =< Tinst, !,
    vueltas_completadas_al(C, Tsusp, NV),
    minimo_vueltas_resultado(NM),
    ( NV >= NM -> Validez = si
    ; Validez = no
    ),
    Ev = [regla('R-RESULTADO', 'una carrera detenida solo tiene resultado válido si los pilotos en carrera completaron el mínimo de vueltas (S13)'),
          vueltas_completadas_al_suspender(NV),
          minimo_de_vueltas(NM)].
resultado_valido_en(C, Tinst, no, Ev) :-
    etapa_en(C, Tinst, Etapa, _),
    ( member(Etapa, [pre_apertura, apuestas_abiertas, en_curso, neutralizada]) ->
        Ev = [nota('la carrera sigue en juego; todavía no hay resultado')]
    ; Ev = [nota('la etapa es «no se sabe»: mientras dos fuentes discrepen, no hay resultado')]
    ).

/* =====================================================================
   R-LIQUIDACION / R-SINGANADORES — parimutuel en enteros
   ===================================================================== */
% al liquidar, las apuestas «no se sabe» por sus relojes se resuelven con
% el único reloj verificable: el del servidor (R-DUDA)
resuelve_en_liquidacion(Ap, C, cuenta) :-
    ventana_apuesta(Ap, C, cuenta, _, _).
resuelve_en_liquidacion(Ap, C, cuenta) :-
    ventana_apuesta(Ap, C, no_se_sabe, _, _),
    instante_servidor(Ap, Ts), salida_juzgada(C, Tsal, _), Ts < Tsal.
resuelve_en_liquidacion(Ap, C, no_cuenta) :-
    ventana_apuesta(Ap, C, no_se_sabe, _, _),
    instante_servidor(Ap, Ts), salida_juzgada(C, Tsal, _), Ts >= Tsal.

% apuestas que entran al pozo; liga la apuesta antes de juzgarla
en_el_pozo(Ap, C) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    resuelve_en_liquidacion(Ap, C, cuenta).

apuestas_del_pozo(C, Aceptadas) :-
    findall(Ap, en_el_pozo(Ap, C), Aceptadas).

fichas_de([], 0).
fichas_de([Ap|Resto], S) :-
    apuesta(Ap, _, _, F), fichas_de(Resto, S0), S is S0 + F.

fichas_de_ap([], 0).
fichas_de_ap([ap(_, _, _, F)|Resto], S) :- fichas_de_ap(Resto, S0), S is S0 + F.

% ¿alguna apuesta del pozo es a un ganador?
hay_ganadoras(Aceptadas, Ganadores) :-
    member(Ap, Aceptadas), apuesta(Ap, _, P, _), member(P, Ganadores), !.

pozo_sin_ganadores(C, Tinst) :-
    resultado_valido_en(C, Tinst, si, _),
    ganadores_en(C, Tinst, Ganadores, _),
    apuestas_del_pozo(C, Aceptadas),
    Aceptadas \= [],
    \+ hay_ganadoras(Aceptadas, Ganadores).

liquidacion(C, L, Ev) :-
    el_ahora(T),
    liquidacion_en(C, T, L, Ev).

liquidacion_en(C, T, liq{carrera: C, pozo: Pozo, comision: Comision, neto: Neto,
                         pagos: Pagos, repartido: Repartido, residuo: Residuo,
                         destino: Destino, ganadores: Ganadores, fuente: Fuente}, Ev) :-
    carrera(C, _),
    resultado_valido_en(C, T, si, EvR),
    ganadores_en(C, T, Ganadores, Fuente),
    !,
    apuestas_del_pozo(C, Aceptadas),
    fichas_de(Aceptadas, Pozo),
    repartir(Aceptadas, Ganadores, Pozo, Comision, Neto, Pagos, Repartido, Residuo, Destino, EvL),
    cuadra_liquidacion(liq{pozo: Pozo, comision: Comision, pagos: Pagos,
                           repartido: Repartido, residuo: Residuo}),
    append([regla('R-LIQUIDACION', 'pozo = suma de lo aceptado; comisión = pozo * pct // 100; todo en enteros, nunca flotantes, para que no se pierdan fichas')
            | EvL], EvR, Ev).

% reparto proporcional en enteros entre las apuestas acertadas
repartir(Aceptadas, Ganadores, Pozo, Comision, Neto, Pagos, Repartido, Residuo,
         pagado_a_ganadores(Ganadores),
         [comision(Comision, Pct), pozo_neto(Neto), fichas_ganadoras(TotalG),
          repartido(Repartido), residuo(Residuo)]) :-
    hay_ganadoras(Aceptadas, Ganadores), !,
    comision_pct(Pct),
    Comision is (Pozo * Pct) // 100,
    Neto is Pozo - Comision,
    findall(ap(Ap, Apos, P, F),
            ( member(Ap, Aceptadas), apuesta(Ap, Apos, P, F), member(P, Ganadores) ),
            Ganadoras),
    fichas_de_ap(Ganadoras, TotalG),
    maplist(pago_apuesta(TotalG, Neto), Ganadoras, Pagos),
    sum_pagos(Pagos, Repartido),
    Residuo is Neto - Repartido.
% nadie apostó al ganador: el pozo se reembolsa entero, sin comisión
repartir(Aceptadas, _, Pozo, 0, Pozo, Pagos, Pozo, 0, reembolso_pozo_sin_ganadores,
         [regla('R-SINGANADORES', 'si nadie apostó al ganador, el pozo se reembolsa entero y la comisión no se cobra (S12)')]) :-
    findall(pago(Ap, Apos, P, F, F),
            ( member(Ap, Aceptadas), apuesta(Ap, Apos, P, F) ),
            Pagos).

% pago por apuesta = pozo_neto * fichas // fichas_ganadoras (S11: el residuo queda para la casa)
pago_apuesta(TotalG, Neto, ap(Ap, Apos, P, F), pago(Ap, Apos, P, F, Pago)) :-
    Pago is (Neto * F) // TotalG.

sum_pagos([], 0).
sum_pagos([pago(_, _, _, _, X)|Resto], S) :- sum_pagos(Resto, S0), S is S0 + X.

% invariante: lo repartido + residuo + comisión = pozo (sin fichas perdidas)
cuadra_liquidacion(L) :-
    sum_pagos(L.pagos, Repartido),
    Repartido =:= L.repartido,
    Repartido + L.residuo + L.comision =:= L.pozo.

pago_de(Ap, C, Tinst, Pago) :-
    liquidacion_en(C, Tinst, L, _),
    member(pago(Ap, _, _, _, Pago), L.pagos).

/* =====================================================================
   Destino de cada apuesta (recibida -> aceptada -> liquidada o
   reembolsada; rechazada -> reembolsada; en duda -> mantenida).
   destino_regla/7 ordena las reglas por prioridad con cortes: la
   apuesta ya viene ligada por el despachador destino_apuesta_en/5.
   ===================================================================== */
destino_apuesta_en(Ap, C, Tinst, D, Ev) :-
    apuesta(Ap, _, P, F), piloto(P, C),
    destino_regla(Ap, C, Tinst, P, F, D, Ev).

destino_regla(Ap, C, _, _, F, rechazada_y_reembolsada(F), Ev) :-
    ventana_apuesta(Ap, C, no_cuenta, Razon, EvV), !,
    instante_servidor(Ap, Ts),
    ( detenida_en(C, Ts) ->
        Extra = [nota('la carrera ya estaba detenida cuando llegó')]
    ; Extra = []
    ),
    append([regla('R-RECHAZO', 'la apuesta recibida tras la salida (o con la carrera detenida) se rechaza y se reembolsa'),
            recibida_en(Ts), razon(Razon) | EvV], Extra, Ev).

destino_regla(_, C, Tinst, _, F, reembolsada(F, cancelada_sin_resultado), Ev) :-
    etapa_en(C, Tinst, cancelada, _),
    resultado_valido_en(C, Tinst, no, _), !,
    Ev = [regla('R-FUENTES', 'cancelación confirmada por la dirección sin resultado válido: reembolso')].

destino_regla(_, C, Tinst, _, _, no_se_sabe(pendiente_confirmacion_de_cancelacion), Ev) :-
    etapa_en(C, Tinst, suspendida, _),
    cancelacion_anotada_sin_confirmar(C, _, _), !,
    Ev = [regla('R-FUENTES', 'la cancelación solo anotada en la bitácora da «no se sabe» hasta que la dirección confirme (S14)')].

destino_regla(Ap, C, Tinst, _, F, reembolsada(F, pozo_sin_ganadores), Ev) :-
    en_el_pozo(Ap, C),
    pozo_sin_ganadores(C, Tinst), !,
    Ev = [regla('R-SINGANADORES', 'nadie apostó al ganador: el pozo se reembolsa entero')].

destino_regla(Ap, C, Tinst, P, _, gana(Pago), Ev) :-
    en_el_pozo(Ap, C),
    ganadores_en(C, Tinst, Ganadores, Fuente), Fuente \= sin_resultado,
    member(P, Ganadores),
    !,
    pago_de(Ap, C, Tinst, Pago),
    Ev = [ganadores(Ganadores), fuente_de_ganadores(Fuente),
          regla('R-LIQUIDACION', 'apuesta acertada: se reparte el pozo neto en proporción a las fichas')].

destino_regla(Ap, C, Tinst, P, F, reembolsada(F, piloto_sin_dato(Motivo)), Ev) :-
    en_el_pozo(Ap, C),
    resultado_valido_en(C, Tinst, si, _),
    % se deduce el estado con la variable libre y DESPUÉS se compara: así la
    % cláusula de respaldo «no_se_sabe(sin_datos)» de estado_piloto_en/5 solo
    % alcanza a los pilotos de verdad sin dato, no a los terminados ni a los
    % declarados fuera (error corregido tras la auditoría)
    estado_piloto_en(C, P, Tinst, Estado, _),
    Estado = no_se_sabe(Motivo), !,
    Ev = [regla('R-ESTADOS', 'piloto sin dato al liquidar: la casa no puede probar el abandono, así que reembolsa (S15)')].

destino_regla(Ap, C, Tinst, P, _, pierde(Razon), Ev) :-
    en_el_pozo(Ap, C),
    ganadores_en(C, Tinst, Ganadores, Fuente), Fuente \= sin_resultado,
    \+ member(P, Ganadores),
    !,
    razon_de_perdida(P, Tinst, Fuente, Razon),
    Ev = [ganadores(Ganadores), fuente_de_ganadores(Fuente), razon_de_la_perdida(Razon)].

destino_regla(Ap, _, _, _, F, en_duda(F, Motivo), Ev) :-
    ventana_apuesta(Ap, _, no_se_sabe, Motivo, EvV), !,
    Ev = [nota('la apuesta queda en duda: ni aceptada ni rechazada hasta que se resuelva al liquidar (R-DUDA)') | EvV].

destino_regla(Ap, _, _, _, F, aceptada_pendiente(F), Ev) :-
    ventana_apuesta(Ap, _, cuenta, _, EvV), !,
    Ev = [nota('se mantiene: la carrera sigue y aún no hay resultado') | EvV].

destino_regla(_, _, _, _, _, no_se_sabe(sin_datos_para_decidir),
              [nota('sin registro del servidor ni regla aplicable; no se sabe')]).

razon_de_perdida(_, _, por_posiciones_al_suspender(Tsusp), no_lider_al_suspender(Tsusp)) :- !.
razon_de_perdida(P, Tinst, _, Razon) :-
    ( primera_declaracion_fuera(P, Tinst, Td) -> Razon = piloto_declarado_fuera(Td)
    ; termino_en(P, Tinst), llegada_meta(P, Tm) -> Razon = termino_sin_ganar(Tm)
    ; Razon = sin_resultado_del_piloto
    ).

% la carrera estaba detenida en ese instante (suspendida, y ni reanudada ni salida después)
detenida_en(C, T) :-
    evento_visible(direccion, C, suspension, Ts), Ts =< T,
    \+ ( evento_visible(direccion, C, reanudacion, Tr), Ts < Tr, Tr =< T ),
    \+ ( evento_visible(direccion, C, salida_real, Tsl), Ts < Tsl, Tsl =< T ).

cancelacion_anotada_sin_confirmar(C, Fuente, T) :-
    evento_visible(Fuente, C, cancelacion, T), Fuente \= direccion,
    \+ evento_visible(direccion, C, cancelacion, _).

/* =====================================================================
   R-DECIDE — decide/3: lo que procede con la carrera en el «ahora»
   ===================================================================== */
decide(Carrera, Decision, Explicacion) :-
    atomic(Carrera), !,
    el_ahora(A),
    decide_en(Carrera, A, Decision, Explicacion).

% con una secuencia de eventos propuesta (u desordenada): devuelve una
% secuencia válida; más soluciones dan los demás órdenes válidos; si no
% existe ninguno, lo dice señalando el evento que lo impide.
decide(secuencia(C, Eventos), orden_valido(Orden), Ev) :-
    secuencia_propuesta(C, Eventos, ordenes_validos(Ordenes), Ev),
    member(Orden, Ordenes).
decide(secuencia(C, Eventos), sin_orden_valido(Bloquea, Razon), Ev) :-
    secuencia_propuesta(C, Eventos, ningun_orden_valido(Bloquea, Razon), Ev).

decide_en(C, T, decision{carrera: C, ahora: T, etapa: Etapa, accion: Accion,
                         detalle_accion: Detalle, clasificacion: Clas,
                         apuestas: Apuestas, pilotos: Pilotos, pago: Pago,
                         que_falta: Faltas, contradicciones: Contr,
                         eventos_invalidos: Invalidos}, Explicacion) :-
    etapa_en(C, T, Etapa, EvEt),
    accion_en(C, T, Etapa, Accion, Detalle, EvAc),
    clasificacion_para(C, T, Etapa, Clas, EvCl),
    findall(ap{apuesta: Ap, apostador: Apos, piloto: P, fichas: F,
               ventana: V, destino: D, razones: EvAp},
            ( apuesta(Ap, Apos, P, F), piloto(P, C),
              ventana_apuesta(Ap, C, V, _, _),
              destino_apuesta_en(Ap, C, T, D, EvAp) ),
            Apuestas),
    findall(pi{piloto: P, estado: E, evidencia: EvP},
            ( piloto(P, C), estado_piloto_en(C, P, T, E, EvP) ),
            Pilotos),
    ( resultado_valido_en(C, T, si, _), liquidacion_en(C, T, Liq, EvLq) ->
        Pago = Liq
    ; Pago = sin_resultado, EvLq = []
    ),
    findall(falta(Que, ParaQue), falta_para(C, T, Que, ParaQue), Faltas),
    findall(contradiccion(P, D, L),
            ( piloto(P, C), contradiccion(P, D, L, _) ),
            Contr),
    % punto 5 de la auditoría: la validez se deduce CON la respuesta libre y
    % solo cuentan los «no»; así un evento ambiguo (empatado con un cambio de
    % etapa) no se lista como inválido, igual que lo muestra la Bitácora
    findall(ev(F, S, E, Te),
            ( evento_visible(F, S, E, Te), etapa_de_sujeto(S, C),
              once(evento_valido(F, S, E, Te, V, _)), V == no ),
            Invalidos),
    ( Invalidos == [] -> EvInv = []
    ; EvInv = [nota('eventos que no caben en su etapa: se registran pero no tienen efecto')]
    ),
    ( Contr == [] -> EvCon = []
    ; EvCon = [nota('contradicciones señaladas: no se aceptan en silencio')]
    ),
    ( Faltas == [] -> EvFal = []
    ; EvFal = [nota('qué falta para que cambie la decisión')]
    ),
    append([regla('R-DECIDE', 'la decisión se deduce de la etapa en el «ahora» y de las reglas escritas') | EvEt],
           EvAc, E1),
    append(E1, EvCl, E2),
    append(E2, EvLq, E3),
    append(E3, EvInv, E4),
    append(E4, EvCon, E5),
    append(E5, EvFal, Explicacion).

clasificacion_para(C, T, terminada, Grupos, Ev) :-
    !, clasificacion_final(C, T, Grupos, Ev).
clasificacion_para(C, T, cancelada, Grupos, Ev) :-
    resultado_valido_en(C, T, si, _), !,
    evento_visible(direccion, C, suspension, Tsusp),
    clasificacion_provisional_en(C, Tsusp, Grupos, Ev).
clasificacion_para(C, T, _, Grupos, Ev) :-
    clasificacion_provisional_en(C, T, Grupos, Ev).

accion_en(_, _, pre_apertura, abrir_apuestas, sin_salidas, []).

accion_en(C, T, apuestas_abiertas, Accion, Detalle, Ev) :-
    salida_programada(C, Tsp),
    ( T < Tsp ->
        Accion = esperar_salida,
        Detalle = apuestas_abiertas_hasta_la_salida(Tsp),
        Ev = []
    ; salida_real(C, _) ->
        Accion = seguir, Detalle = la_salida_ya_fue_dada, Ev = []
    ; Accion = dar_salida_y_cerrar_apuestas,
      Detalle = salida_programada_al(Tsp),
      Ev = [regla('R-VENTANA', 'al dar la salida cierra la ventana de apuestas')]
    ).

accion_en(C, T, en_curso, seguir, Detalle, Ev) :-
    findall(P, (piloto(P, C), callando(C, P, T, _, _, _)), Callados),
    findall(Ap, (apuesta(Ap, _, P, _), piloto(P, C),
                 ventana_apuesta(Ap, C, no_se_sabe, _, _)),
            Dudas),
    Detalle = con_dudas(callados(Callados), apuestas_en_duda(Dudas)),
    ( Callados == [] -> Ev = []
    ; Ev = [nota('pilotos callando: sus apuestas se mantienen, no se pierden')]
    ).

accion_en(C, _, neutralizada, mantener_neutralizada, desde(safety_car, Ts), Ev) :-
    evento_visible(direccion, C, safety_car, Ts), !,
    Ev = [regla('R-EVENTOS', 'con la carrera neutralizada no caben adelantamientos; las paradas en pits sí (S6)'),
          nota('puede reanudar cuando la pista esté libre (la reanudación la da la dirección)')].

accion_en(C, T, suspendida, Accion, Detalle, Ev) :-
    ( cancelacion_anotada_sin_confirmar(C, Fuente, Tbit) ->
        Accion = resolver_cancelacion_con_direccion(Fuente, Tbit),
        resultado_valido_en(C, T, Validez, _),
        ( Validez == si -> Consecuencia = si_confirma_se_paga_por_posiciones_al_suspender
        ; Consecuencia = si_confirma_se_reembolsa
        ),
        Detalle = consecuencias(Consecuencia, si_reanuda_la_carrera_sigue),
        Ev = [regla('R-FUENTES', 'quién confirma una cancelación: la dirección de carrera (S14); lo que anota solo la bitácora da «no se sabe»')]
    ; resultado_valido_en(C, T, Validez, _),
      ( Validez == si -> Opciones = [declarar_resultado_al_suspender, reanudar]
      ; Opciones = [cancelar_y_reembolsar, reanudar]
      ),
      Accion = resolver_suspension(resultado_valido(Validez), opciones(Opciones)),
      Detalle = la_suspension_es_reversible,
      Ev = [regla('R-RESULTADO', 'con resultado válido se puede pagar por las posiciones al suspender; sin él, reembolso')]
    ).

accion_en(C, T, terminada, declarar_resultado_y_liquidar, Detalle, Ev) :-
    ( grupo_ganador(C, T, Ganadores, Tgan, EvG) ->
        ( Ganadores == [_] -> Detalle = ganador_unico(Ganadores, Tgan)
        ; Detalle = empate_explicito(Ganadores, Tgan)
        ),
        Ev = EvG
    ; Detalle = sin_llegadas_a_meta_registradas, Ev = []
    ), !.

accion_en(C, T, cancelada, Accion, Detalle, Ev) :-
    resultado_valido_en(C, T, si, _), !,
    evento_visible(direccion, C, suspension, Tsusp),
    Accion = declarar_resultado_y_liquidar(por_posiciones_al_suspender(Tsusp)),
    ganadores_en(C, T, Ganadores, _),
    Detalle = ganadores_al_suspender(Ganadores),
    Ev = [regla('R-RESULTADO', 'carrera corrida a más de la mitad: hay resultado aunque la cancelación esté confirmada')].

accion_en(_, _, cancelada, cancelar_y_reembolsar, sin_resultado_valido_se_reembolsa_todo,
          [regla('R-FUENTES', 'cancelación confirmada por la dirección; sin resultado válido, reembolso')]) :- !.

accion_en(_, _, no_se_sabe, resolver_conflicto_de_fuentes, dos_fuentes_discrepan, []).

% «qué falta para que cambie» la decisión
falta_para(C, T, confirmacion_de_cancelacion_por_direccion, ParaQue) :-
    etapa_en(C, T, suspendida, _),
    cancelacion_anotada_sin_confirmar(C, _, _),
    resultado_valido_en(C, T, si, _), !,
    ParaQue = 'si la dirección confirma, se paga por las posiciones al suspender; si se reanuda, la carrera sigue'.
falta_para(C, T, confirmacion_de_cancelacion_por_direccion, ParaQue) :-
    etapa_en(C, T, suspendida, _),
    cancelacion_anotada_sin_confirmar(C, _, Tbit),
    vueltas_completadas_al(C, Tbit, NV),
    minimo_vueltas_resultado(NM),
    format(atom(ParaQue), 'si la dirección confirma: ~w vueltas completadas < mínimo ~w, reembolso; si se reanuda, la carrera sigue', [NV, NM]).
falta_para(C, T, decision_de_la_direccion(reanudar_o_cancelar), ParaQue) :-
    etapa_en(C, T, suspendida, _),
    \+ cancelacion_anotada_sin_confirmar(C, _, _),
    ( resultado_valido_en(C, T, si, _) ->
        ParaQue = 'reanudar (la carrera sigue) o declarar el resultado por las posiciones al suspender'
    ; ParaQue = 'reanudar (la carrera sigue) o cancelar y reembolsar'
    ).
falta_para(C, _, resolver_la_contradicion_de(P), ParaQue) :-
    piloto(P, C), contradiccion(P, _, _, _),
    ParaQue = 'la dirección declaró a este piloto fuera y después llegó un registro suyo; la declaración manda hasta que el operador revise'.
falta_para(C, T, reportes_de(P), ParaQue) :-
    piloto(P, C), callando(C, P, T, _, _, _),
    ParaQue = 'para salir de «no se sabe»: sus apuestas se mantienen en espera'.
falta_para(C, T, hora_del_aparato_de(Ap), ParaQue) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    ventana_apuesta(Ap, C, no_se_sabe, sin_hora_de_aparato, _),
    \+ resultado_valido_en(C, T, si, _),
    ParaQue = 'para salir de la duda antes de liquidar; sin ella se juzga solo con el reloj del servidor (R-DUDA)'.
falta_para(C, T, reanudacion, ParaQue) :-
    etapa_en(C, T, neutralizada, _),
    ParaQue = 'para volver a carrera en curso y que vuelvan a caber los adelantamientos'.

/* =====================================================================
   Las cinco preguntas — todas sobre las mismas reglas, sin duplicados
   ===================================================================== */
pregunta(cuenta_la_apuesta(Ap), V, Ev) :-
    ventana_apuesta(Ap, _, V, _, Ev).

pregunta(por_que_no_se_le_pago_a(Ap), Respuesta, Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C), el_ahora(T),
    destino_apuesta_en(Ap, C, T, Respuesta, Ev).

pregunta(que_apuestas_ganan_en(C), Ganadoras, Ev) :-
    el_ahora(T),
    findall(ganadora(Ap, Apos, P, F, Pago),
            ( apuesta(Ap, Apos, P, F), piloto(P, C),
              destino_apuesta_en(Ap, C, T, gana(Pago), _) ),
            Ganadoras),
    Ev = [regla('R-LIQUIDACION', 'ganadoras = apuestas aceptadas sobre los ganadores')].

pregunta(que_tendria_que_pasar(Ap), Cond, Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    ( ventana_apuesta(Ap, C, no_cuenta, _, _) ->
        salida_juzgada(C, Tsal, Fuente),
        Cond = haber_sido_recibida_antes_de(Fuente, Tsal),
        Ev = [regla('R-VENTANA', 'la pregunta al revés: con el reloj del servidor habría bastado un registro de recepción anterior a la salida')]
    ; ventana_apuesta(Ap, C, no_se_sabe, Motivo, _) ->
        Cond = resolver_la_duda(Motivo),
        Ev = [regla('R-VENTANA', 'la duda se resuelve al liquidar solo con el reloj del servidor')]
    ; Cond = nada_la_apuesta_ya_cuenta,
      Ev = [nota('la apuesta ya entró; no falta nada')]
    ).

pregunta(que_pasaria_si(C, suspension_en_vuelta(N)), D, Ev) :-
    instante_de_vuelta(C, N, T),
    hipotesis_en(C, T, [ev(direccion, C, suspension, T)], D, Ev0),
    ( evento_visible(direccion, C, suspension, Treal) ->
        % punto 6 de la auditoría: si la carrera ya se suspendió, la
        % hipótesis lo dice y aclara qué prueba
        format(atom(Aviso),
               'ojo: la carrera ya registró una suspensión real a las ~w ms; esta hipótesis prueba adelantarla a la vuelta ~w (~w ms)',
               [Treal, N, T]),
        Ev = [nota(Aviso) | Ev0]
    ; Ev = Ev0
    ).

instante_de_vuelta(C, N, T) :-
    findall(Tl, (piloto(P, C), lectura(P, N, _, _, Tl)), Ls),
    Ls \= [],
    max_member(T, Ls).

/* ---------------------------------------------------------------------
   Apuestas de referencia del Juez en cada carrera (punto 6 de la
   auditoría: las cinco preguntas respondían sobre a7 y a2 —de c1— aun
   consultando c2 o c3). La «apuesta 7» del enunciado es la referencia en
   c1; en las demás carreras se toma la primera apuesta del pozo.
   --------------------------------------------------------------------- */
la_apuesta_7_en(C, a7) :- apuesta(a7, _, P, _), piloto(P, C), !.
la_apuesta_7_en(C, Ap) :- apuesta(Ap, _, P, _), piloto(P, C).

la_apuesta_de_luis_en(C, Ap) :-
    apuesta(Ap, luis, P, _), piloto(P, C).

la_apuesta_rechazada_en(C, Ap) :-
    apuesta(Ap, _, P, _), piloto(P, C),
    ventana_apuesta(Ap, C, no_cuenta, _, _).

% hipotesis_en/5: añade eventos temporalmente (solo en este hilo) y decide
% en el instante dado
hipotesis_en(C, T, Eventos, D, Ev) :-
    maplist(convertir_hip, Eventos, Hips),
    setup_call_cleanup(
        maplist(asserta, Hips),
        con_ahora(T, decide_en(C, T, D, Ev0)),
        retractall(evento_hip(_, _, _, _))),
    Ev = [nota('hipótesis: los siguientes eventos se añadieron temporalmente al modelo'),
          eventos_hipoteticos(Eventos) | Ev0].

convertir_hip(ev(F, S, E, T), evento_hip(F, S, E, T)).

/* =====================================================================
   situacion/3 — situaciones deducidas, consultables en cualquier dirección
   ===================================================================== */
situacion(C, etapa(Etapa), Ev) :-
    carrera(C, _), el_ahora(T), etapa_en(C, T, Etapa, Ev).
situacion(C, accion(A), Ev) :-
    carrera(C, _), el_ahora(T), decide_en(C, T, D, Ev), A = D.accion.
situacion(P, estado(E), Ev) :-
    piloto(P, C), el_ahora(T), estado_piloto_en(C, P, T, E, Ev).
situacion(Ap, ventana(V), Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C), ventana_apuesta(Ap, C, V, _, Ev).
situacion(Ap, destino(D), Ev) :-
    apuesta(Ap, _, P, _), piloto(P, C), el_ahora(T),
    destino_apuesta_en(Ap, C, T, D, Ev).
situacion(C, empate_en_llegada(Ps, T), Ev) :-
    carrera(C, _),
    findall(Ti-P, (piloto(P, C), llegada_meta(P, Ti)), Pares),
    msort(Pares, Ordenados),
    agrupar_mismo_instante(Ordenados, Grupos),
    member(Ps, Grupos), length(Ps, N), N > 1,
    member(P0, Ps), llegada_meta(P0, T),
    Ev = [regla('R-EMPATE', 'mismo instante de llegada: empate explícito')].
situacion(C, ganadores(Ps), Ev) :-
    carrera(C, _), el_ahora(T),
    ganadores_en(C, T, Ps, Fuente), Ps \= [],
    Ev = [fuente_de_ganadores(Fuente)].
situacion(ev(F, S, E, T), validez(V), Ev) :-
    evento_visible(F, S, E, T), evento_valido(F, S, E, T, V, Ev).
situacion(P, contradiccion(D, L), Ev) :-
    piloto(P, _), contradiccion(P, D, L, Ev).
situacion(C, cancelacion_sin_confirmar(F, Tbit), Ev) :-
    carrera(C, _), cancelacion_anotada_sin_confirmar(C, F, Tbit),
    Ev = [regla('R-FUENTES', 'la cancelación solo vale si la dirección la confirma; la bitácora sola da «no se sabe»')].
situacion(C, pozo_sin_ganadores, Ev) :-
    carrera(C, _), el_ahora(T), pozo_sin_ganadores(C, T),
    Ev = [regla('R-SINGANADORES', 'nadie apostó al ganador: el pozo se reembolsa entero')].
situacion(C, resultado_valido(V), Ev) :-
    carrera(C, _), el_ahora(T), resultado_valido_en(C, T, V, Ev).
situacion(C, piloto_callado(P, Atribucion), Ev) :-
    carrera(C, _), el_ahora(T),
    callando(C, P, T, _, Atribucion, _),
    Ev = [regla('R-SILENCIO', 'si otros pilotos también callan, apunta al sistema y no al piloto')].
situacion(C, eventos_posibles_en_la_etapa_actual(Es), Ev) :-
    carrera(C, _), el_ahora(T),
    etapa_en(C, T, Etapa, _), eventos_posibles_en_etapa(Etapa, Es),
    Ev = [etapa(Etapa),
          regla('R-EVENTOS', 'eventos que caben en la etapa actual; si se reanuda, vuelven a caber los de en_curso')].
