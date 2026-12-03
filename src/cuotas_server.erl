-module(cuotas_server).
-behaviour(gen_server).

-export([
    start_link/1,
    get_mercados/1,
    suspender_mercados/1,
    reabrir_mercados/1,
    cerrar_mercados/1
]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-record(state, {
    carrera_id :: binary(),
    mercados = [] :: list(),
    fsm_pid :: atom() | pid(),
    intervalo_ms = 1000 :: integer()
}).

%% --------------------------------------------------------------------
%% API
%% --------------------------------------------------------------------
start_link(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    ServerName = server_name(CarreraId),
    gen_server:start_link({local, ServerName}, ?MODULE, CarreraArgs, []).

get_mercados(CarreraId) ->
    gen_server:call(server_name(CarreraId), get_mercados).

suspender_mercados(CarreraId) ->
    gen_server:cast(server_name(CarreraId), suspender_mercados).

reabrir_mercados(CarreraId) ->
    gen_server:cast(server_name(CarreraId), reabrir_mercados).

cerrar_mercados(CarreraId) ->
    gen_server:cast(server_name(CarreraId), cerrar_mercados).

%% --------------------------------------------------------------------
%% gen_server callbacks
%% --------------------------------------------------------------------
init(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    CatalogoCompleto = cargar_pilotos_catalogo(),
    NumPilotos = maps:get(num_pilotos, CarreraArgs, length(CatalogoCompleto)),
    PilotosCarrera = seleccionar_pilotos(CatalogoCompleto, NumPilotos),
    MercadosIniciales = mercados:cuotas_iniciales(PilotosCarrera, #{}),

    catch neogp_metrics:set_mercados_abiertos(length(MercadosIniciales)),

    erlang:send_after(1000, self(), recalcular_timer),

    State = #state{
        carrera_id = CarreraId,
        mercados = MercadosIniciales,
        fsm_pid = binary_to_atom(<<"neogp_fsm_", CarreraId/binary>>),
        intervalo_ms = 1000
    },
    {ok, State}.

handle_call(get_mercados, _From, State) ->
    {reply, State#state.mercados, State};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_call}, State}.

handle_cast(suspender_mercados, State) ->
    Nuevos = lists:map(
        fun(M) -> M#{estado => <<"suspendido">>} end,
        State#state.mercados
    ),
    publicar_cuotas(State#state.carrera_id, Nuevos),
    {noreply, State#state{mercados = Nuevos}};

handle_cast(reabrir_mercados, State) ->
    Nuevos = lists:map(
        fun(M) -> M#{estado => <<"abierto">>} end,
        State#state.mercados
    ),
    publicar_cuotas(State#state.carrera_id, Nuevos),
    {noreply, State#state{mercados = Nuevos}};

handle_cast(cerrar_mercados, State) ->
    Nuevos = lists:map(
        fun(M) -> M#{estado => <<"cerrado">>} end,
        State#state.mercados
    ),
    catch neogp_metrics:set_mercados_abiertos(0),
    publicar_cuotas(State#state.carrera_id, Nuevos),
    {noreply, State#state{mercados = Nuevos}};

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(recalcular_timer, State) ->
    CarreraId = State#state.carrera_id,
    T0 = erlang:monotonic_time(),
    case catch carrera_fsm:get_estado(CarreraId) of
        #{estado := Estado} when Estado =:= <<"en_curso">> orelse Estado =:= <<"bandera">> ->
            Clasif = catch carrera_fsm:get_clasificacion(CarreraId),
            if
                is_list(Clasif) ->
                    NuevosMercados = mercados:recalcular(State#state.mercados, Clasif, #{}),
                    publicar_cuotas(CarreraId, NuevosMercados),
                    Elapsed = erlang:monotonic_time() - T0,
                    catch neogp_metrics:observe_cuotas_recalculo(erlang:convert_time_unit(Elapsed, native, second)),
                    erlang:send_after(State#state.intervalo_ms, self(), recalcular_timer),
                    {noreply, State#state{mercados = NuevosMercados}};
                true ->
                    erlang:send_after(State#state.intervalo_ms, self(), recalcular_timer),
                    {noreply, State}
            end;
        #{estado := <<"final">>} ->
            %% Carrera terminada, cerrar mercados
            Nuevos = lists:map(fun(M) -> M#{estado => <<"cerrado">>} end, State#state.mercados),
            catch neogp_metrics:set_mercados_abiertos(0),
            publicar_cuotas(CarreraId, Nuevos),
            {noreply, State#state{mercados = Nuevos}};
        _ ->
            erlang:send_after(State#state.intervalo_ms, self(), recalcular_timer),
            {noreply, State}
    end;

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
    binary_to_atom(<<"neogp_cuotas_", CarreraId/binary>>).

publicar_cuotas(CarreraId, Mercados) ->
    neogp_pubsub:broadcast(CarreraId, #{
        tipo => <<"cuotas">>,
        carrera_id => CarreraId,
        mercados => Mercados
    }).

cargar_pilotos_catalogo() ->
    PrivDir = code:priv_dir(neogp),
    File = filename:join(PrivDir, "pilotos.eterm"),
    case file:consult(File) of
        {ok, [Pilotos]} -> Pilotos;
        {ok, Pilotos} -> Pilotos;
        {error, _} -> []
    end.

%% Selecciona los primeros N pilotos del catálogo para esta carrera, de modo que
%% los mercados reflejen exactamente los pilotos inscritos (num_pilotos) y no el
%% catálogo completo. Si N no es un entero positivo, devuelve el catálogo entero.
seleccionar_pilotos(Catalogo, NumPilotos)
        when is_list(Catalogo), is_integer(NumPilotos), NumPilotos > 0 ->
    lists:sublist(Catalogo, NumPilotos);
seleccionar_pilotos(Catalogo, _NumPilotos) ->
    Catalogo.

