/* =====================================================================
   tests/reglas_tests.pl — pruebas plunit, al menos una por situación
   Correr con:  swipl -g run_tests -t halt tests/reglas_tests.pl
   ===================================================================== */
:- use_module(library(plunit)).

:- prolog_load_context(directory, Dir),
   atom_concat(Dir, '/../reglas.pl', FReglas),
   ensure_loaded(FReglas).

/* ---------------------------------------------------------------------
   Situación 1 — La apuesta del segundo de la salida
   --------------------------------------------------------------------- */
:- begin_tests(situacion1_apuesta_en_la_salida).

test(mariana_cuenta_recibida_antes_con_relojes_acordes) :-
    once(ventana_apuesta(a1, c1, cuenta, _, _)).

test(frontera_el_mismo_instante_de_la_salida_no_cuenta) :-
    once(ventana_apuesta(a2, c1, no_cuenta, _, _)).

test(claramente_despues_no_cuenta) :-
    once(ventana_apuesta(a4, c1, no_cuenta, _, _)).

test(aparato_sin_hora_da_no_se_sabe) :-
    once(ventana_apuesta(a3, c1, no_se_sabe, sin_hora_de_aparato, _)).

test(relojes_en_desacuerdo_mas_alla_del_umbral_da_no_se_sabe) :-
    once(ventana_apuesta(a11, c1, no_se_sabe, relojes_en_desacuerdo(6000), _)).

test(ambos_relojes_y_la_salida_usada_quedan_en_la_explicacion) :-
    once(ventana_apuesta(a1, c1, _, _, Ev)),
    memberchk(reloj_servidor(a1, 50500), Ev),
    memberchk(reloj_aparato(a1, 49900), Ev),
    memberchk(salida_usada(salida_real, 50800), Ev).

test(la_frontera_dice_en_la_explicacion_que_llego_con_la_salida) :-
    once(ventana_apuesta(a2, c1, no_cuenta, Razon, Ev)),
    Razon == ventana_cerrada_en_la_salida,
    memberchk(condicion(llego_en_el_mismo_instante_o_despues_de_la_salida(50800, 50800)), Ev).

test(la_duda_dice_que_dato_falta) :-
    once(ventana_apuesta(a3, c1, no_se_sabe, _, Ev)),
    memberchk(dato_que_falta(_), Ev).

test(una_apuesta_rechazada_termina_en_reembolso) :-
    % se pregunta con la respuesta LIBRE y se compara; amarrar la respuesta
    % esperada hacía pasar veredictos equivocados (auditoría, punto 1)
    once(destino_apuesta_en(a2, c1, 920000, D, _)),
    D == rechazada_y_reembolsada(30).

test(la_otra_rechazada_tambien_se_reembolsa) :-
    once(destino_apuesta_en(a4, c1, 920000, D, _)),
    D == rechazada_y_reembolsada(40).

test(al_liquidar_la_duda_se_resuelve_con_el_reloj_del_servidor_y_las_rechazadas_quedan_fuera) :-
    findall(Ap, en_el_pozo(Ap, c1), Aceptadas),
    msort(Aceptadas, Ordenadas),
    Ordenadas == [a1,a10,a11,a12,a3,a5,a6,a7,a8,a9].

test(la_apuesta_en_duda_entra_al_pozo_y_su_piloto_declarado_fuera_la_hace_perder) :-
    once(destino_apuesta_en(a3, c1, 920000, D, _)),
    D == pierde(piloto_declarado_fuera(690000)).

:- end_tests(situacion1_apuesta_en_la_salida).

/* ---------------------------------------------------------------------
   Situación 2 — El safety car y las tres paradas
   --------------------------------------------------------------------- */
:- begin_tests(situacion2_safety_car).

test(etapa_en_curso_antes_del_safety_car) :-
    once(etapa_en(c1, 400000, en_curso, _)).

test(etapa_neutralizada_entre_safety_car_y_reanudacion) :-
    once(etapa_en(c1, 480000, neutralizada, _)).

test(etapa_en_curso_tras_la_reanudacion) :-
    once(etapa_en(c1, 600000, en_curso, _)).

test(etapa_terminada_al_final) :-
    once(etapa_en(c1, 920000, terminada, _)).

test(adelantamiento_empatado_con_el_safety_car_es_ambiguo) :-
    once(evento_valido(bitacora, p5, adelantamiento, 460000,
                       ambiguo(depende_del_orden_con([ev(direccion, c1, safety_car, 460000)])), _)).

test(adelantamiento_durante_la_neutralizacion_es_invalido) :-
    once(evento_valido(bitacora, p6, adelantamiento, 490000, no, _)).

test(las_paradas_en_pits_caben_con_carrera_neutralizada, [nondet]) :-
    evento_valido(bitacora, P, entra_pits, _, si, _), member(P, [p2, p5, p6]).

test(el_grupo_empatado_da_solo_el_orden_compatible) :-
    findall(O,
            decide(secuencia(c1, [ev(bitacora, p5, adelantamiento, 460000),
                                  ev(direccion, c1, safety_car, 460000)]),
                   orden_valido(O), _),
            Os),
    Os == [[ev(bitacora, p5, adelantamiento, 460000),
            ev(direccion, c1, safety_car, 460000)]].

test(el_orden_incompatible_se_descarta_senalando_por_que) :-
    once(ordenes_con_descarte(c1,
                              [ev(bitacora, p5, adelantamiento, 460000),
                               ev(direccion, c1, safety_car, 460000)],
                              Validos, Descartados)),
    length(Validos, 1),
    Descartados == [orden_descartado(
                        [ev(direccion, c1, safety_car, 460000),
                         ev(bitacora, p5, adelantamiento, 460000)],
                        ev(bitacora, p5, adelantamiento, 460000),
                        no_cabe_en_la_etapa(neutralizada,
                                            cabe_en_etapas(adelantamiento, [en_curso])))].

test(sin_orden_valido_lo_dice_y_senala_el_evento_que_lo_impide) :-
    once(decide(secuencia(c1, [ev(bitacora, p3, adelantamiento, 900000)]),
                sin_orden_valido(ev(bitacora, p3, adelantamiento, 900000),
                                 no_cabe_en_la_etapa(terminada,
                                                     cabe_en_etapas(adelantamiento, [en_curso]))),
                _)).

test(el_pase_invalido_no_cambia_la_clasificacion_para_pagar) :-
    once(clasificacion_final(c1, 920000, [[p1, p2], [p3], [p5], [p6]], _)).

:- end_tests(situacion2_safety_car).

/* ---------------------------------------------------------------------
   Situación 3 — El piloto que se calla
   --------------------------------------------------------------------- */
:- begin_tests(situacion3_piloto_callado).

test(piloto_sin_reportes_es_no_se_sabe_y_no_abandono) :-
    once(estado_piloto_en(c1, p4, 680000, no_se_sabe(callado(piloto)), _)).

test(si_otro_piloto_tambien_calla_la_explicacion_apunta_al_sistema) :-
    once(estado_piloto_en(c1, p4, 562000, no_se_sabe(callado(sistema([p6]))), Ev)),
    memberchk(otros_que_callan([p6]), Ev).

test(tras_la_declaracion_de_la_direccion_si_es_abandono) :-
    once(estado_piloto_en(c1, p4, 700000, abandono(declarado(690000)), _)).

test(el_piloto_que_vuelve_a_reportar_sigue) :-
    once(estado_piloto_en(c1, p5, 700000, sigue, _)).

test(el_registro_tardio_de_alguien_declarado_fuera_es_contradiccion) :-
    once(contradiccion(p4, ev(direccion, p4, fuera_de_carrera, 690000),
                       lectura(p4, 8, tiempo_vuelta, 82000, 721300), _)).

% se pregunta con la respuesta LIBRE y luego se compara: amarrar la respuesta
% esperada dejaba que Prolog eligiera otra cláusula y ocultaba reembolsos
% prematuros mientras la carrera seguía en curso
test(mientras_no_se_sabe_las_apuestas_se_mantienen_y_no_se_pierden) :-
    once(destino_apuesta_en(a7, c1, 600000, D, _)),
    D == aceptada_pendiente(55).

test(la_apuesta_en_duda_por_relojes_tambien_se_mantiene) :-
    once(destino_apuesta_en(a3, c1, 600000, D, _)),
    D == en_duda(20, sin_hora_de_aparato).

test(sin_resultado_no_hay_reembolso_de_pozo_sin_ganadores) :-
    \+ pozo_sin_ganadores(c1, 600000),
    once(destino_apuesta_en(a7, c1, 562000, D, _)),
    D == aceptada_pendiente(55).

test(la_apuesta_del_declarado_fuera_se_pierde_al_liquidar) :-
    once(destino_apuesta_en(a7, c1, 920000, D, _)),
    D == pierde(piloto_declarado_fuera(690000)).

test(un_piloto_sin_dato_al_liquidar_su_apuesta_se_reembolsa) :-
    % hipótesis: la carrera termina en 600500 con p1 en la meta; p4 sigue sin dato
    once(hipotesis_en(c1, 601000,
                      [ev(cronometraje, p1, llegada_meta, 600000),
                       ev(direccion, c1, bandera_cuadros, 600500)],
                      D, _)),
    once(( member(A, D.apuestas),
           A.apuesta == a7,
           A.destino = reembolsada(55, piloto_sin_dato(_)),
           ! )).
    % con la carrera terminada antes de tiempo, todos los que no llegaron
    % quedan «sin dato»: el silencio apunta al sistema, no solo a p4

:- end_tests(situacion3_piloto_callado).

/* ---------------------------------------------------------------------
   Situación 4 — Dos autos, un mismo tiempo
   --------------------------------------------------------------------- */
:- begin_tests(situacion4_fotofinish).

test(fotofinish_es_empate_explicito_no_ganador_al_azar) :-
    once(grupo_ganador(c1, 920000, [p1, p2], 868000, _)).

test(los_dos_empatados_son_ganadores) :-
    once(ganadores_en(c1, 920000, [p1, p2], por_llegada_a_meta)).

test(cifras_del_escenario_pozo_comision_y_residuo) :-
    once(liquidacion(c1, L, _)),
    L.pozo =:= 335, L.comision =:= 33, L.neto =:= 302, L.residuo =:= 2.

test(pagos_exactos_del_escenario) :-
    once(liquidacion(c1, L, _)),
    L.pagos == [pago(a5, elena, p1, 60, 116),
                pago(a6, hugo,   p2, 45, 87),
                pago(a9, sofia,  p1, 35, 68),
                pago(a10, carlos, p2, 15, 29)].

test(todos_los_pagos_son_enteros) :-
    once(liquidacion(c1, L, _)),
    forall(member(pago(_, _, _, _, X), L.pagos), integer(X)).

test(invariante_lo_repartido_mas_residuo_mas_comision_es_el_pozo) :-
    once(liquidacion(c1, L, _)),
    cuadra_liquidacion(L),
    sum_pagos(L.pagos, 300).

test(carrera_sin_apuestas_ganadoras_el_pozo_se_reembolsa_entero) :-
    once(liquidacion(c3, L, _)),
    L.pozo =:= 100, L.comision =:= 0, L.residuo =:= 0,
    L.destino == reembolso_pozo_sin_ganadores,
    L.ganadores == [r6],
    L.pagos == [pago(a18, elena,   r1, 30, 30),
                pago(a19, mariana, r2, 25, 25),
                pago(a20, carlos,  r3, 45, 45)],
    cuadra_liquidacion(L).

test(destino_de_cada_apuesta_en_la_carrera_sin_ganadores) :-
    once(destino_apuesta_en(a18, c3, 710000, D, _)),
    D == reembolsada(30, pozo_sin_ganadores).

:- end_tests(situacion4_fotofinish).

/* ---------------------------------------------------------------------
   Situación 5 — Suspendida o cancelada
   --------------------------------------------------------------------- */
:- begin_tests(situacion5_suspension).

test(la_cancelacion_solo_anotada_en_bitacora_da_no_se_sabe) :-
    once(destino_apuesta_en(a13, c2, 450000, D, _)),
    D == no_se_sabe(pendiente_confirmacion_de_cancelacion).

test(la_apuesta_que_llega_con_la_carrera_detenida_se_rechaza_y_reembolsa) :-
    once(destino_apuesta_en(a17, c2, 450000, rechazada_y_reembolsada(50), Ev)),
    member(nota('la carrera ya estaba detenida cuando llegó'), Ev).

test(la_regla_que_separa_una_carrera_de_la_otra_es_el_minimo_de_vueltas) :-
    % c2 se detuvo con 4 vueltas (< 5): sin resultado; c3 corrió 8 (>= 5): con resultado
    once(resultado_valido_en(c2, 450000, no, _)),
    once(resultado_valido_en(c3, 710000, si, _)).

test(sin_confirmacion_la_decision_es_resolver_con_la_direccion) :-
    once(decide_en(c2, 450000, D, _)),
    D.accion == resolver_cancelacion_con_direccion(bitacora, 410000).

test(cancelada_confirmada_con_resultado_se_paga_no_se_reembolsa) :-
    once(decide_en(c3, 710000, D, _)),
    D.accion == declarar_resultado_y_liquidar(por_posiciones_al_suspender(690000)).

test(la_explicacion_dice_que_regla_separa_cancelada_de_suspendida) :-
    once(decide_en(c3, 710000, _, Ev)),
    memberchk(regla('R-RESULTADO', _), Ev),
    once(decide_en(c2, 450000, _, Ev2)),
    memberchk(regla('R-FUENTES', _), Ev2).

test(que_falta_para_que_cambie_la_decision_de_c2) :-
    once(decide_en(c2, 450000, D, _)),
    memberchk(falta(confirmacion_de_cancelacion_por_direccion, _), D.que_falta).

test(si_se_reanuda_los_adelantamientos_vuelven_a_caber) :-
    once(eventos_posibles_en_etapa(suspendida, [])),
    once(eventos_posibles_en_etapa(en_curso, Es)),
    memberchk(adelantamiento, Es),
    memberchk(entra_pits, Es).

:- end_tests(situacion5_suspension).

/* ---------------------------------------------------------------------
   Las cinco preguntas — consultas sobre las mismas reglas
   --------------------------------------------------------------------- */
:- begin_tests(las_cinco_preguntas).

test(p1_cuenta_la_apuesta_7) :-
    once(pregunta(cuenta_la_apuesta(a7), V, _)),
    V == cuenta.

test(p2_por_que_no_se_le_pago_a_luis) :-
    once(pregunta(por_que_no_se_le_pago_a(a7), R, _)),
    R == pierde(piloto_declarado_fuera(690000)).

test(p3_todas_las_apuestas_que_ganan_en_c1) :-
    once(pregunta(que_apuestas_ganan_en(c1),
                  [ganadora(a5, elena, p1, 60, 116),
                   ganadora(a6, hugo,   p2, 45, 87),
                   ganadora(a9, sofia,  p1, 35, 68),
                   ganadora(a10, carlos, p2, 15, 29)],
                  _)).

test(p4_que_tendria_que_pasar_para_que_la_apuesta_2_hubiera_entrado) :-
    once(pregunta(que_tendria_que_pasar(a2), Cond, _)),
    Cond == haber_sido_recibida_antes_de(salida_real, 50800).

test(p5_que_pasaria_si_la_carrera_se_suspende_en_la_vuelta_8) :-
    once(pregunta(que_pasaria_si(c1, suspension_en_vuelta(8)), D, _)),
    D.etapa == suspendida,
    D.accion = resolver_suspension(resultado_valido(si), _).

test(la_hipotesis_no_deja_eventos_en_el_modelo) :-
    once(pregunta(que_pasaria_si(c1, suspension_en_vuelta(8)), _, _)),
    \+ evento_hip(_, _, _, _),
    once(etapa_en(c1, 734900, en_curso, _)).

:- end_tests(las_cinco_preguntas).

/* ---------------------------------------------------------------------
   Contrato: decide/3 y situacion/3 en cualquier dirección
   --------------------------------------------------------------------- */
:- begin_tests(contrato).

test(decide_da_la_decision_con_explicacion) :-
    once(decide(c1, D, Ev)),
    D.etapa == terminada,
    D.accion == declarar_resultado_y_liquidar,
    D.pago.pozo =:= 335,
    memberchk(regla('R-DECIDE', _), Ev),
    memberchk(ev(bitacora, p6, adelantamiento, 490000), D.eventos_invalidos),
    % punto 5 de la auditoría: el adelantamiento ambiguo de p5 NO es inválido
    \+ memberchk(ev(bitacora, p5, adelantamiento, 460000), D.eventos_invalidos),
    memberchk(contradiccion(p4, _, _), D.contradicciones).

test(la_explicacion_incluye_las_reglas_de_la_liquidacion) :-
    once(decide(c1, _, Ev)),
    memberchk(regla('R-LIQUIDACION', _), Ev),
    memberchk(regla('R-EMPATE', _), Ev).

test(decide_en_un_instante_intermedio_sin_tocar_el_hecho_ahora) :-
    con_ahora(480000, once(decide(c1, D, _))),
    D.etapa == neutralizada,
    \+ ahora_param(_).

test(situacion_se_consulta_con_la_entidad) :-
    findall(S, situacion(p4, S, _), Ss),
    memberchk(estado(abandono(declarado(690000))), Ss),
    memberchk(contradiccion(_, _), Ss).

test(situacion_se_consulta_con_la_situacion) :-
    findall(E, situacion(E, estado(abandono(declarado(690000))), _), Es),
    Es == [p4].

test(situacion_empate_real) :-
    once(situacion(c1, empate_en_llegada([p1, p2], 868000), _)).

test(situacion_evento_imposible) :-
    once(situacion(ev(bitacora, p6, adelantamiento, 490000), validez(no), _)).

test(situacion_apuesta_fuera_de_ventana) :-
    findall(Ap, situacion(Ap, ventana(no_cuenta), _), Aps),
    msort(Aps, Ordenadas),
    Ordenadas == [a17, a2, a4].

test(la_cancelacion_de_la_bitacora_no_define_la_etapa) :-
    once(evento_valido(bitacora, c2, cancelacion, 410000, no_define_la_etapa(bitacora), _)),
    once(evento_valido(direccion, c3, cancelacion, 700000, define_etapa(cancelacion), _)).

test(una_secuencia_con_una_anotacion_sin_autoridad_lo_dice) :-
    once(decide(secuencia(c2, [ev(bitacora, c2, cancelacion, 410000)]),
                sin_orden_valido(ev(bitacora, c2, cancelacion, 410000),
                                 no_define_la_etapa_por_su_fuente(bitacora, cancelacion)),
                _)).

:- end_tests(contrato).

/* ---------------------------------------------------------------------
   Regresión de la auditoría — los 7 puntos del reporte
   --------------------------------------------------------------------- */
:- begin_tests(regresion_auditoria).

% punto 1 (crítico): las apuestas de pilotos CON dato se pierden, no se
% reembolsan; el reembolso por «sin dato» queda solo para los que de verdad
% no tienen dato (la carrera hipotética lo comprueba)
test(a1_pierde_porque_p3_termino_sin_ganar) :-
    once(destino_apuesta_en(a1, c1, 920000, D, _)),
    D == pierde(termino_sin_ganar(880800)).

test(a8_pierde_porque_p6_termino) :-
    once(destino_apuesta_en(a8, c1, 920000, D, _)),
    D == pierde(termino_sin_ganar(898800)).

test(los_veredictos_y_la_liquidacion_cuadran_sin_fichas_perdidas) :-
    once(decide_en(c1, 920000, D, _)),
    L = D.pago,
    aggregate_all(sum(F), (member(A, D.apuestas), A.ventana = no_cuenta, A.fichas = F), Rechazadas),
    Rechazadas =:= 70,
    aggregate_all(sum(F), (member(A, D.apuestas), A.destino = pierde(_), A.fichas = F), Perdidas),
    Perdidas =:= 180,
    aggregate_all(sum(F), (member(A, D.apuestas), A.destino = gana(_), A.fichas = F), FichasGanadoras),
    FichasGanadoras =:= 155,
    Perdidas + FichasGanadoras =:= L.pozo,
    cuadra_liquidacion(L).

test(el_reembolso_por_sin_dato_solo_alcanza_a_los_reales_sin_dato) :-
    % hipótesis: carrera terminada en 600500 con solo p1 en meta; los demás
    % siguen sin llegada ni declaración -> sí se reembolsan
    once(hipotesis_en(c1, 601000,
                      [ev(cronometraje, p1, llegada_meta, 600000),
                       ev(direccion, c1, bandera_cuadros, 600500)],
                      D, _)),
    member(A, D.apuestas), A.apuesta == a7,
    A.destino = reembolsada(55, piloto_sin_dato(_)).

% puntos 2-3: solo los 7 eventos de etapa definen etapa
test(el_fuera_de_carrera_lo_declara_la_direccion_y_no_cambia_la_etapa) :-
    once(evento_valido(direccion, p4, fuera_de_carrera, 690000, si, _)),
    \+ es_transicion_etapa(ev(direccion, p4, fuera_de_carrera, 690000)).

test(la_lluvia_se_registra_sin_juicio) :-
    once(evento_valido(direccion, c2, lluvia_fuerte, 380000, sin_regla, _)).

test(las_horas_de_las_apuestas_no_se_juzgan_por_etapa) :-
    once(evento_valido(servidor, a1, recibida, 50500, reloj_de_apuesta, _)),
    once(evento_valido(aparato, a1, hora_declarada, 49900, reloj_de_apuesta, _)).

test(las_llegadas_simultaneas_admiten_ambos_ordenes) :-
    % punto 3: antes respondía «ningún orden compatible» porque la
    % anotación fuera_de_carrera entraba en la deducción de etapa
    findall(O,
            decide(secuencia(c1, [ev(cronometraje, p1, llegada_meta, 868000),
                                  ev(cronometraje, p2, llegada_meta, 868000)]),
                   orden_valido(O), _),
            Os),
    length(Os, 2).

% punto 6: las apuestas de referencia del Juez dependen de la carrera
test(la_apuesta_de_luis_depende_de_la_carrera) :-
    once(la_apuesta_de_luis_en(c1, a7)),
    once(la_apuesta_de_luis_en(c2, a14)),
    \+ la_apuesta_de_luis_en(c3, _).

test(la_referencia_de_la_pregunta_1_en_c2_es_una_apuesta_de_c2) :-
    once(la_apuesta_7_en(c2, Ap)),
    apuesta(Ap, _, P, _),
    piloto(P, c2).

test(la_hipotesis_avisa_si_la_carrera_ya_se_suspendio) :-
    once(pregunta(que_pasaria_si(c3, suspension_en_vuelta(8)), _, Ev)),
    member(nota(X), Ev),
    sub_atom(X, _, _, _, 'ya registró').

:- end_tests(regresion_auditoria).
