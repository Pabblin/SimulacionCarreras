-module(neogp_ws_handler).
-behaviour(cowboy_websocket).

-export([
    init/2,
    websocket_init/1,
    websocket_handle/2,
    websocket_info/2,
    terminate/3
]).

-record(state, {
    carrera_id :: binary(),
    token_jugador = undefined :: binary() | undefined
}).

init(Req, _Opts) ->
    CarreraId = cowboy_req:binding(id, Req),
    {cowboy_websocket, Req, #state{carrera_id = CarreraId}, #{
        idle_timeout => 60000
    }}.

websocket_init(State) ->
    CarreraId = State#state.carrera_id,
    catch neogp_metrics:inc_ws_conexiones(),
    neogp_pubsub:unirse(CarreraId, self()),

    %% Enviar snapshot inicial completo
    Snapshot = obtener_snapshot(CarreraId),
    Frame = iolist_to_binary(json:encode(#{
        tipo => <<"snapshot_inicial">>,
        carrera_id => CarreraId,
        datos => Snapshot
    })),
    {[{text, Frame}], State}.

websocket_handle({text, Msg}, State) ->
    case catch json:decode(Msg) of
        #{<<"tipo">> := <<"auth">>, <<"token">> := Token} ->
            %% Autenticación por WS del jugador para recibir eventos personales
            {[], State#state{token_jugador = Token}};
        #{<<"tipo">> := <<"ping">>} ->
            {[{text, iolist_to_binary(json:encode(#{tipo => <<"pong">>}))}], State};
        _ ->
            {[], State}
    end;
websocket_handle(_Frame, State) ->
    {[], State}.

websocket_info({ws_broadcast, EncodedJson}, State) ->
    {[{text, EncodedJson}], State};
websocket_info(_Info, State) ->
    {[], State}.

terminate(_Reason, _PartialReq, State) ->
    catch neogp_metrics:dec_ws_conexiones(),
    neogp_pubsub:salir(State#state.carrera_id, self()),
    ok.

obtener_snapshot(CarreraId) ->
    Estado = case catch carrera_fsm:get_estado(CarreraId) of
        E when is_map(E) -> E;
        _ -> #{id => CarreraId, estado => <<"desconocido">>}
    end,
    Pista = case catch pista_server:get_info(CarreraId) of
        P when is_map(P) -> P;
        _ -> #{}
    end,
    Clasif = case catch carrera_fsm:get_clasificacion(CarreraId) of
        C when is_list(C) -> sanitizar(C);
        _ -> []
    end,
    Mercados = case catch cuotas_server:get_mercados(CarreraId) of
        M when is_list(M) -> M;
        _ -> []
    end,
    #{
        estado => Estado,
        pista => sanitizar(Pista),
        clasificacion => Clasif,
        mercados => Mercados,
        server_time => erlang:system_time(millisecond)
    }.

sanitizar(List) when is_list(List) -> [sanitizar(X) || X <- List];
sanitizar(Map) when is_map(Map) ->
    maps:fold(
        fun(K, V, Acc) ->
            KeyBin = if is_atom(K) -> atom_to_binary(K); true -> K end,
            Acc#{KeyBin => sanitizar_val(V)}
        end,
        #{},
        Map
    );
sanitizar(Val) -> sanitizar_val(Val).

sanitizar_val(undefined) -> null;
sanitizar_val(Atom) when is_atom(Atom) -> atom_to_binary(Atom);
sanitizar_val(Float) when is_float(Float) ->
    Mult = math:pow(10, 2),
    round(Float * Mult) / Mult;
sanitizar_val(Pid) when is_pid(Pid) -> list_to_binary(pid_to_list(Pid));
sanitizar_val(Ref) when is_reference(Ref) -> list_to_binary(ref_to_list(Ref));
sanitizar_val(List) when is_list(List) ->
    case io_lib:printable_list(List) of
        true -> list_to_binary(List);
        false -> [sanitizar_val(X) || X <- List]
    end;
sanitizar_val(Map) when is_map(Map) -> sanitizar(Map);
sanitizar_val(Other) -> Other.
