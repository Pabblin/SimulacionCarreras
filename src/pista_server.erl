-module(pista_server).
-behaviour(gen_server).

-export([
    start_link/1,
    get_info/1,
    get_tablero/1,
    get_clima/1,
    set_clima/2,
    get_grip/1,
    set_grip/2,
    listar_catalogo/0,
    server_name/1,
    tablero_name/1
]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-record(state, {
    carrera_id :: binary(),
    pista_id :: binary(),
    nombre :: binary(),
    longitud_m :: non_neg_integer(),
    vueltas_default :: non_neg_integer(),
    sectores :: list(),
    grip :: integer(),
    clima :: binary(),
    tablero_tab :: atom()
}).

%% --------------------------------------------------------------------
%% API
%% --------------------------------------------------------------------
start_link(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    ServerName = server_name(CarreraId),
    gen_server:start_link({local, ServerName}, ?MODULE, CarreraArgs, []).

get_info(CarreraId) ->
    gen_server:call(server_name(CarreraId), get_info).

get_tablero(CarreraId) ->
    gen_server:call(server_name(CarreraId), get_tablero).

get_clima(CarreraId) ->
    gen_server:call(server_name(CarreraId), get_clima).

set_clima(CarreraId, Clima) ->
    gen_server:call(server_name(CarreraId), {set_clima, Clima}).

get_grip(CarreraId) ->
    gen_server:call(server_name(CarreraId), get_grip).

set_grip(CarreraId, Grip) ->
    gen_server:call(server_name(CarreraId), {set_grip, Grip}).

listar_catalogo() ->
    PrivDir = code:priv_dir(neogp),
    File = filename:join(PrivDir, "pistas.eterm"),
    case file:consult(File) of
        {ok, [Pistas]} -> Pistas;
        {ok, Pistas} -> Pistas;
        {error, Reason} ->
            error_logger:error_msg("Error al cargar pistas.eterm: ~p~n", [Reason]),
            []
    end.

%% --------------------------------------------------------------------
%% gen_server callbacks
%% --------------------------------------------------------------------
init(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    PistaId = maps:get(pista, CarreraArgs, <<"shinjuku-9">>),
    Catalogo = listar_catalogo(),
    PistaConfig = buscar_pista(PistaId, Catalogo),

    TabName = tablero_name(CarreraId),
    %% Si la tabla ya existe (por ejemplo si hubo un reinicio rápido), no fallar
    case ets:info(TabName) of
        undefined ->
            ets:new(TabName, [set, public, named_table, {write_concurrency, true}, {read_concurrency, true}]);
        _ ->
            ok
    end,

    State = #state{
        carrera_id = CarreraId,
        pista_id = maps:get(id, PistaConfig, PistaId),
        nombre = maps:get(nombre, PistaConfig, <<"Neo Circuit">>),
        longitud_m = maps:get(longitud_m, PistaConfig, 6840),
        vueltas_default = maps:get(vueltas_default, PistaConfig, 15),
        sectores = maps:get(sectores, PistaConfig, []),
        grip = maps:get(grip_base, PistaConfig, 100),
        clima = maps:get(clima_default, PistaConfig, <<"seco">>),
        tablero_tab = TabName
    },
    {ok, State}.

handle_call(get_info, _From, State) ->
    Info = #{
        carrera_id => State#state.carrera_id,
        pista_id => State#state.pista_id,
        nombre => State#state.nombre,
        longitud_m => State#state.longitud_m,
        vueltas_default => State#state.vueltas_default,
        sectores => State#state.sectores,
        grip => State#state.grip,
        clima => State#state.clima,
        tablero_tab => State#state.tablero_tab
    },
    {reply, Info, State};

handle_call(get_tablero, _From, State) ->
    {reply, State#state.tablero_tab, State};

handle_call(get_clima, _From, State) ->
    {reply, State#state.clima, State};

handle_call({set_clima, Clima}, _From, State) ->
    {reply, ok, State#state{clima = Clima}};

handle_call(get_grip, _From, State) ->
    {reply, State#state.grip, State};

handle_call({set_grip, Grip}, _From, State) ->
    {reply, ok, State#state{grip = Grip}};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_call}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, State) ->
    catch ets:delete(State#state.tablero_tab),
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% --------------------------------------------------------------------
%% Internal
%% --------------------------------------------------------------------
server_name(CarreraId) ->
    binary_to_atom(<<"neogp_pista_", CarreraId/binary>>).

tablero_name(CarreraId) ->
    binary_to_atom(<<"neogp_tab_", CarreraId/binary>>).

buscar_pista(PistaId, [P | _]) when is_map(P) andalso is_map_key(id, P) andalso map_get(id, P) =:= PistaId ->
    P;
buscar_pista(PistaId, [_ | Resto]) ->
    buscar_pista(PistaId, Resto);
buscar_pista(_PistaId, []) ->
    #{id => <<"shinjuku-9">>, nombre => <<"Shinjuku-9">>, longitud_m => 6840, vueltas_default => 15, grip_base => 100, clima_default => <<"seco">>, sectores => []}.
