/* =====================================================================
   servidor.pl — levanta el gemelo y su interfaz.

   Uso:   swipl servidor.pl
   Puerto: variable de entorno GEMELO_PUERTO, por defecto 8081 (en la
          instancia el 8080 ya lo ocupa el proceso Erlang existente).

   API JSON bajo /api/; archivos estáticos de la interfaz en / (web/).
   Aquí no hay ninguna regla del dominio: este archivo solo recibe
   peticiones, llama a decide/3, situacion/3 y compañía, y convierte el
   resultado a JSON. La interfaz solo consulta y muestra.
   ===================================================================== */
:- use_module(library(http/thread_httpd)).
:- use_module(library(http/http_dispatch)).
:- use_module(library(http/http_json)).
:- use_module(library(http/http_files)).
:- use_module(library(http/http_parameters)).

:- prolog_load_context(directory, Dir),
   atom_concat(Dir, '/reglas.pl', FReglas),
   ensure_loaded(FReglas),
   atom_concat(Dir, '/web', DirWeb),
   % not_found(404): un archivo estático inexistente responde 404, no 500
   % (punto 7 de la auditoría)
   http_handler(root(.), http_reply_from_files(DirWeb, [not_found(404)]), [prefix]),
   % SWI registra sus propios manejadores para /css/ y /js/ (sirven desde
   % library http/web) con prioridad -100 y tapan web/css y web/js. Los
   % sustituimos por los del proyecto con mayor prioridad.
   atom_concat(DirWeb, '/css', DirCss),
   atom_concat(DirWeb, '/js', DirJs),
   http_handler('/css/', http_reply_from_files(DirCss, [not_found(404)]),
                [prefix, priority(100)]),
   http_handler('/js/', http_reply_from_files(DirJs, [not_found(404)]),
                [prefix, priority(100)]).

/* ---------------------------------------------------------------------
   Puerto: variable de entorno GEMELO_PUERTO con valor por defecto. Es la
   única utilería del sistema que usa el servidor; las reglas no.
   --------------------------------------------------------------------- */
gemelo_puerto(P) :-
    getenv('GEMELO_PUERTO', S),
    catch(atom_number(S, P), _, fail),
    integer(P), P > 0, !.
gemelo_puerto(8081).

/* ---------------------------------------------------------------------
   Registro en la salida de error, para que journald lo recoja
   --------------------------------------------------------------------- */
log_req(Req, Que) :-
    memberchk(path(Path), Req),
    ( memberchk(search(Search), Req) -> true ; Search = [] ),
    format(user_error, '[gemelo] ~w ~w ~q~n', [Que, Path, Search]),
    flush_output(user_error).

log_error(Error) :-
    format(user_error, '[gemelo] ERROR: ~q~n', [Error]),
    flush_output(user_error).

% toda petición pasa por aquí: un error se reporta, no se traga. Los
% gemelo_error(Código, Mensaje) se responden con su código (p. ej. 400 por
% un parámetro inválido); cualquier otro error es 500 con el detalle.
protege(_Request, Goal) :-
    catch(catch(Goal,
                gemelo_error(Status, Msg),
                ( log_error(gemelo_error(Status, Msg)),
                  reply_json_dict(json{error: Msg}, [status(Status)]) )),
          Error,
          ( log_error(Error),
            format(atom(Msg), '~q', [Error]),
            reply_json_dict(json{error: Msg}, [status(500)]) )).

% lee el parámetro ahora; si vino y no es un entero responde 400 con mensaje
% claro y aborta la petición (punto 7 de la auditoría: antes era un 500 con
% el error crudo de Prolog)
ahora_de(RQ, T) :-
    http_parameters(RQ, [ahora(S, [optional(true), atom])]),
    ( var(S) -> true
    ; catch(atom_number(S, T), _, fail), integer(T) -> true
    ; format(atom(Msg), 'el parámetro ahora debe ser un entero (ms desde la apertura de apuestas); recibí ~w', [S]),
      throw(gemelo_error(400, Msg))
    ).

/* ---------------------------------------------------------------------
   Conversión de términos Prolog a JSON: los dicts pasan tal cual; los
   demás términos compuestos se vuelven {tipo, args}.
   --------------------------------------------------------------------- */
a_json(D, D2) :-
    is_dict(D), !,
    dict_pairs(D, Tag, Pares),
    maplist(a_par, Pares, Pares2),
    dict_create(D2, Tag, Pares2).
a_json(L, L2) :-
    is_list(L), !,
    maplist(a_json, L, L2).
a_json(X, X) :-
    ( atom(X) ; integer(X) ), !.
a_json(X, t{tipo: F, args: Args2}) :-
    compound(X), !,
    X =.. [F|Args],
    maplist(a_json, Args, Args2).

a_par(K-V, K-V2) :- a_json(V, V2).

/* ---------------------------------------------------------------------
   Utilerías de consulta
   --------------------------------------------------------------------- */
% entidades de una carrera: la carrera, sus pilotos, sus apuestas y sus eventos
entidad_de(C, C) :- !.
entidad_de(P, C) :- piloto(P, C), !.
entidad_de(Ap, C) :- apuesta(Ap, _, P, _), piloto(P, C), !.
entidad_de(ev(_, S, _, _), C) :- etapa_de_sujeto(S, C).

% TODOS los eventos de la carrera (punto 4 de la auditoría: antes se
% filtraban los «sin regla» y la línea de tiempo perdía justo los eventos
% en duda — los relojes de las apuestas y la cancelación que solo anotó la
% bitácora). Cada uno lleva su validez deducida en evento_valido/6.
eventos_de_carrera(C, T-(F, S, E)) :-
    evento_visible(F, S, E, T),
    etapa_de_sujeto(S, C).

% agrupa por instante los eventos ya ordenados
grupos_de_instante([], []).
grupos_de_instante([T-X|Resto], [T-[X|Mas]|Grupos]) :-
    mismos_instante(T, Resto, Mas, Sobra),
    grupos_de_instante(Sobra, Grupos).

mismos_instante(_, [], [], []).
mismos_instante(T, [T-Y|Resto], [Y|Mas], Sobra) :- !,
    mismos_instante(T, Resto, Mas, Sobra).
mismos_instante(_, Sobra, [], Sobra).

a_ev(T, (F, S, E), ev(F, S, E, T)).

% lee el parámetro carrera (por defecto c1) y llama a Continuation con la
% carrera; si no existe en hechos.pl responde 404 en vez de fallar en silencio
para_carrera(RQ, Continuation) :-
    http_parameters(RQ, [carrera(C, [default(c1), atom])]),
    ( carrera(C, _) ->
        call(Continuation, C)
    ; format(atom(Msg), 'la carrera ~w no existe en hechos.pl', [C]),
      reply_json_dict(json{error: Msg}, [status(404)])
    ).

% las cinco preguntas de «por qué no basta un script», sobre las mismas
% reglas; las apuestas de referencia son de la carrera seleccionada (punto 6
% de la auditoría: antes respondían sobre a7 y a2, de c1, en todas)
pregunta_modelo(C, P1, cuenta_la_apuesta(Ap)) :-
    once(la_apuesta_7_en(C, Ap)),
    format(atom(P1), '¿Cuenta la apuesta ~w?', [Ap]).
pregunta_modelo(C, P2, por_que_no_se_le_pago_a(Ap)) :-
    ( la_apuesta_de_luis_en(C, ApLuis) -> Ap = ApLuis
    ; once(la_apuesta_7_en(C, Ap))
    ),
    apuesta(Ap, Apos, _, _),
    format(atom(P2), '¿Por qué no se le pagó a ~w (apuesta ~w)?', [Apos, Ap]).
pregunta_modelo(C, '¿Qué apuestas ganan en esta carrera?', que_apuestas_ganan_en(C)).
pregunta_modelo(C, P4, que_tendria_que_pasar(Ap)) :-
    once(( la_apuesta_rechazada_en(C, Ap) -> true ; la_apuesta_7_en(C, Ap) )),
    format(atom(P4), '¿Qué tendría que pasar para que la apuesta ~w hubiera entrado?', [Ap]).
pregunta_modelo(C, '¿Qué pasaría si la carrera se suspende en la vuelta 8?', que_pasaria_si(C, suspension_en_vuelta(8))).

/* ---------------------------------------------------------------------
   Endpoints
   --------------------------------------------------------------------- */
:- http_handler(root(api/carreras), api_carreras, []).
:- http_handler(root(api/estado), api_estado, []).
:- http_handler(root(api/decide), api_decide, []).
:- http_handler(root(api/situaciones), api_situaciones, []).
:- http_handler(root(api/preguntas), api_preguntas, []).
:- http_handler(root(api/eventos), api_eventos, []).
:- http_handler(root(api/secuencias), api_secuencias, []).

api_carreras(RQ) :-
    log_req(RQ, carreras),
    findall(json{id: C, vueltas: V}, carrera(C, V), Cs),
    reply_json_dict(json{carreras: Cs}).

% sin carrera: la decisión de todas; con carrera: esa carrera completa
api_estado(RQ) :-
    log_req(RQ, estado),
    protege(RQ,
        ( http_parameters(RQ, [carrera(C, [optional(true), atom])]),
          ahora_de(RQ, T),
          ( var(C) ->
              con_ahora(T, estado_todas(Resp)),
              reply_json_dict(Resp)
          ; para_carrera(RQ, estado_de(T))
          ) )).

api_decide(RQ) :-
    log_req(RQ, decide),
    protege(RQ,
        ( ahora_de(RQ, T),
          para_carrera(RQ, estado_de(T)) )).

% la decisión de la carrera C en el instante T, con su explicación y las
% situaciones deducidas sobre sus propias entidades
estado_de(T, C) :-
    con_ahora(T,
        ( el_ahora(A),
          decide(C, D, Ev),
          findall(s(Ent, Sit, EvS),
                  ( situacion(Ent, Sit, EvS), entidad_de(Ent, C) ),
                  Situs) )),
    a_json(D, DJ), a_json(Ev, EvJ), a_json(Situs, SitusJ),
    reply_json_dict(json{ahora: A, decision: DJ, explicacion: EvJ, situaciones: SitusJ}).

estado_todas(json{ahora: A, carreras: DsJ}) :-
    el_ahora(A),
    findall(D, (carrera(Cx, _), decide(Cx, D, _)), Ds),
    maplist(a_json, Ds, DsJ).

api_situaciones(RQ) :-
    log_req(RQ, situaciones),
    protege(RQ,
        ( http_parameters(RQ, [carrera(C, [optional(true), atom])]),
          ahora_de(RQ, T),
          con_ahora(T,
              findall(s(Ent, Sit, EvS),
                      ( situacion(Ent, Sit, EvS),
                        ( var(C) -> true ; entidad_de(Ent, C) ) ),
                      Situs)),
          a_json(Situs, SitusJ),
          reply_json_dict(json{situaciones: SitusJ}) )).

api_preguntas(RQ) :-
    log_req(RQ, preguntas),
    protege(RQ, para_carrera(RQ, preguntas_de_h)).

preguntas_de_h(C) :- preguntas_de(C, _).

preguntas_de(C, Respuestas) :-
    findall(json{pregunta: P, respuesta: RJ, evidencia: EvJ},
            ( pregunta_modelo(C, P, Q),
              ( once(pregunta(Q, R, E)) -> true
              ; R = no_se_sabe(sin_datos_para_esta_carrera), E = []
              ),
              a_json(R, RJ), a_json(E, EvJ) ),
            Respuestas),
    reply_json_dict(json{carrera: C, preguntas: Respuestas}).

api_eventos(RQ) :-
    log_req(RQ, eventos),
    protege(RQ, para_carrera(RQ, eventos_de_h)).

eventos_de_h(C) :- eventos_de(C, _).

% línea de tiempo: cada evento con la etapa en que ocurre y su validez
eventos_de(C, Eventos) :-
    findall(Par, eventos_de_carrera(C, Par), Pares),
    msort(Pares, ParesOrden),
    findall(json{instante: T, fuente: F, sujeto: S, evento: E,
                 etapa: EtJ, validez: VJ},
            ( member(T-(F, S, E), ParesOrden),
              ( etapa_en(C, T, Et, _) -> true ; Et = pre_apertura ),
              once(evento_valido(F, S, E, T, V, _)),
              a_json(Et, EtJ), a_json(V, VJ) ),
            Eventos),
    reply_json_dict(json{carrera: C, eventos: Eventos}).

api_secuencias(RQ) :-
    log_req(RQ, secuencias),
    protege(RQ, para_carrera(RQ, secuencias_de_h)).

secuencias_de_h(C) :- secuencias_de(C, _).

% los relojes de una apuesta no se ordenan por etapa: los juzga R-VENTANA
reloj_de_apuesta_en_par(_T-(_F, S, E)) :-
    apuesta(S, _, _, _), evento_de_reloj(E).

% instantes con varios eventos: los órdenes compatibles, o el evento que lo impide
secuencias_de(C, Secs) :-
    findall(Par, ( eventos_de_carrera(C, Par),
                   \+ reloj_de_apuesta_en_par(Par) ), Pares),
    msort(Pares, ParesOrden),
    grupos_de_instante(ParesOrden, Grupos),
    findall(json{instante: T, eventos: EvsJ, resultado: RJ, evidencia: EvJ},
            ( member(T-Grupo, Grupos), length(Grupo, N), N > 1,
              once(resultado_de_grupo(C, T, Grupo, R, Ev)),
              maplist(a_ev(T), Grupo, Evs), a_json(Evs, EvsJ),
              a_json(R, RJ), a_json(Ev, EvJ) ),
            Secs),
    reply_json_dict(json{carrera: C, secuencias: Secs}).

% con muchos eventos empatados no se exploran todos los órdenes (n! crece rápido)
resultado_de_grupo(_, _, Grupo, demasiados_eventos_empatados,
                   [nota('más de 6 eventos en el mismo instante: no se exploran los órdenes')]) :-
    length(Grupo, N), N > 6, !.
resultado_de_grupo(C, T, Grupo, R, Ev) :-
    maplist(a_ev(T), Grupo, Evs),
    once(secuencia_propuesta(C, Evs, R, Ev)).

/* ---------------------------------------------------------------------
   Arranque
   --------------------------------------------------------------------- */
% Levanta el servidor HTTP en el puerto de GEMELO_PUERTO y deja al proceso
% principal esperando un mensaje que nunca llega, para que systemd
% (Type=simple) lo mantenga vivo; las peticiones las atienden los hilos del
% servidor HTTP. Si el puerto está ocupado, el objetivo lanza un error y el
% proceso termina con estado distinto de cero.
arrancar :-
    gemelo_puerto(P),
    http_server(http_dispatch, [port(P), bind(ip(0,0,0,0))]),
    format(user_error, '[gemelo] escuchando en el puerto ~w (todas las interfaces)~n', [P]),
    flush_output(user_error),
    thread_get_message(gemelo_nunca_envia_este_mensaje).

% Solo arranca cuando servidor.pl es el archivo principal (swipl servidor.pl).
% Cargarlo desde otro archivo o desde las pruebas no tiene efectos secundarios.
:- initialization(arrancar, main).
