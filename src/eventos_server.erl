-module(eventos_server).
-behaviour(gen_server).

-export([
    start_link/1,
    inyectar_evento/2
]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-record(state, {
    carrera_id :: binary(),
    fsm_pid :: atom() | pid(),
    pista_pid :: atom() | pid(),
    intervalo_evento_ms = 15000 :: integer(),
    seed :: term()
}).

%% --------------------------------------------------------------------
%% API
%% --------------------------------------------------------------------
start_link(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    ServerName = server_name(CarreraId),
    gen_server:start_link({local, ServerName}, ?MODULE, CarreraArgs, []).

inyectar_evento(CarreraId, Evento) ->
    gen_server:cast(server_name(CarreraId), {inyectar_evento, Evento}).

%% --------------------------------------------------------------------
%% gen_server callbacks
%% --------------------------------------------------------------------
init(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    Seed = case maps:get(seed, CarreraArgs, undefined) of
        undefined -> rand:seed(exsss);
        S -> rand:seed(exsss, S)
    end,

    FsmServer = binary_to_atom(<<"neogp_fsm_", CarreraId/binary>>),
    PistaServer = binary_to_atom(<<"neogp_pista_", CarreraId/binary>>),
    Intervalo = maps:get(intervalo_evento_ms, CarreraArgs, 15000),

    erlang:send_after(Intervalo, self(), evento_programado),

    State = #state{
        carrera_id = CarreraId,
        fsm_pid = FsmServer,
        pista_pid = PistaServer,
        intervalo_evento_ms = Intervalo,
        seed = Seed
    },
    {ok, State}.

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_call}, State}.

handle_cast({inyectar_evento, Evento}, State) ->
    aplicar_evento(normalizar_claves(Evento), State),
    {noreply, State};

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(evento_programado, State) ->
    %% Generar un evento aleatorio si la carrera está activa
    CarreraId = State#state.carrera_id,
    case catch carrera_fsm:get_estado(CarreraId) of
        #{estado := <<"en_curso">>} ->
            EventoAleatorio = elegir_evento_aleatorio(),
            aplicar_evento(EventoAleatorio, State);
        _ ->
            ok
    end,
    erlang:send_after(State#state.intervalo_evento_ms, self(), evento_programado),
    {noreply, State};

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% --------------------------------------------------------------------
%% Helpers
%% --------------------------------------------------------------------
server_name(CarreraId) ->
    binary_to_atom(<<"neogp_eventos_", CarreraId/binary>>).

%% Los eventos inyectados por HTTP llegan con claves binarias (json:decode);
%% aplicar_evento trabaja con claves átomo. Normalizar sin romper los internos.
normalizar_claves(M) when is_map(M) ->
    maps:fold(
        fun(K, V, Acc) -> Acc#{clave_atomo(K) => V} end,
        #{},
        M
    );
normalizar_claves(Otro) ->
    Otro.

clave_atomo(K) when is_atom(K) -> K;
clave_atomo(K) when is_binary(K) ->
    try binary_to_existing_atom(K, utf8) of
        A -> A
    catch
        error:badarg -> K
    end;
clave_atomo(K) -> K.

elegir_evento_aleatorio() ->
    Tipos = [
        #{tipo => <<"aceite">>, duracion_ms => 8000},
        #{tipo => <<"lluvia">>, duracion_ms => 15000},
        #{tipo => <<"bandera_amarilla">>, duracion_ms => 6000}
    ],
    lists:nth(rand:uniform(length(Tipos)), Tipos).

aplicar_evento(Evento, State) ->
    CarreraId = State#state.carrera_id,
    Tipo = maps:get(tipo, Evento, <<"desconocido">>),
    case Tipo of
        <<"aceite">> ->
            pista_server:set_grip(CarreraId, 70),
            carrera_fsm:cambiar_bandera(CarreraId, amarilla, 5000),
            neogp_pubsub:broadcast(CarreraId, #{
                tipo => <<"evento">>,
                evento => #{tipo => <<"aceite_en_pista">>, mensaje => <<"Aceite detectado en sector 2!">>}
            }),
            %% Restaurar grip tras un tiempo
            erlang:send_after(8000, State#state.pista_pid, {set_grip, 100});

        <<"lluvia">> ->
            pista_server:set_clima(CarreraId, <<"lluvia">>),
            pista_server:set_grip(CarreraId, 80),
            neogp_pubsub:broadcast(CarreraId, #{
                tipo => <<"evento">>,
                evento => #{tipo => <<"cambio_clima">>, clima => <<"lluvia">>}
            });

        <<"lluvia_acida">> ->
            pista_server:set_clima(CarreraId, <<"lluvia_acida">>),
            pista_server:set_grip(CarreraId, 75),
            neogp_pubsub:broadcast(CarreraId, #{
                tipo => <<"evento">>,
                evento => #{tipo => <<"cambio_clima">>, clima => <<"lluvia_acida">>}
            });

        <<"bandera_amarilla">> ->
            Duracion = maps:get(duracion_ms, Evento, 6000),
            carrera_fsm:cambiar_bandera(CarreraId, amarilla, Duracion);

        <<"colision">> ->
            %% Forzar colisión / DNF en un piloto si se indica dorsal
            case maps:get(dorsal, Evento, undefined) of
                undefined ->
                    carrera_fsm:cambiar_bandera(CarreraId, amarilla, 6000);
                Dorsal ->
                    TabName = binary_to_atom(<<"neogp_tab_", CarreraId/binary>>),
                    case ets:lookup(TabName, {piloto, Dorsal}) of
                        [{_, _PState}] ->
                            %% Buscar proceso del piloto si existe
                            SupName = binary_to_atom(<<"neogp_pilotos_sup_", CarreraId/binary>>),
                            PilotoPids = pilotos_sup:listar_pilotos(SupName),
                            lists:foreach(
                                fun(P) ->
                                    case catch piloto_server:get_telemetria(P) of
                                        #{dorsal := Dorsal} -> piloto_server:forzar_dnf(P, colision);
                                        _ -> ok
                                    end
                                end,
                                PilotoPids
                            );
                        [] ->
                            ok
                    end
            end;

        _ ->
            neogp_pubsub:broadcast(CarreraId, #{
                tipo => <<"evento">>,
                evento => Evento
            })
    end.

