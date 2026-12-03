-module(resultados_store).
-behaviour(gen_server).

-export([
    start_link/0,
    guardar/2,
    obtener/1,
    listar/0
]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(TABLE_ETS, neogp_resultados_ets).
-define(TABLE_DETS, neogp_resultados_dets).

-record(state, {
    dets_file :: string()
}).

start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

guardar(CarreraId, Resultado) ->
    gen_server:call(?MODULE, {guardar, CarreraId, Resultado}).

obtener(CarreraId) ->
    gen_server:call(?MODULE, {obtener, CarreraId}).

listar() ->
    gen_server:call(?MODULE, listar).

init([]) ->
    ets:new(?TABLE_ETS, [set, public, named_table, {read_concurrency, true}]),
    DataDir = case application:get_env(neogp, data_dir) of
        {ok, D} -> D;
        undefined ->
            case code:priv_dir(neogp) of
                {error, _} -> "data";
                P -> filename:join(P, "data")
            end
    end,
    ok = filelib:ensure_dir(filename:join(DataDir, "dummy")),
    DetsPath = filename:join(DataDir, "resultados.dets"),

    case dets:open_file(?TABLE_DETS, [{file, DetsPath}, {type, set}]) of
        {ok, ?TABLE_DETS} ->
            dets:to_ets(?TABLE_DETS, ?TABLE_ETS),
            {ok, #state{dets_file = DetsPath}};
        {error, Reason} ->
            error_logger:warning_msg("No se pudo abrir DETS en ~s: ~p. Usando solo ETS.~n", [DetsPath, Reason]),
            {ok, #state{dets_file = ""}}
    end.

handle_call({guardar, CarreraId, Resultado}, _From, State) ->
    Entry = {CarreraId, Resultado, erlang:system_time(second)},
    ets:insert(?TABLE_ETS, Entry),
    case State#state.dets_file of
        "" -> ok;
        _ ->
            dets:insert(?TABLE_DETS, Entry),
            dets:sync(?TABLE_DETS)
    end,
    {reply, ok, State};

handle_call({obtener, CarreraId}, _From, State) ->
    Res = case ets:lookup(?TABLE_ETS, CarreraId) of
        [{CarreraId, Resultado, _Timestamp}] ->
            {ok, Resultado};
        [] ->
            {error, no_encontrado}
    end,
    {reply, Res, State};

handle_call(listar, _From, State) ->
    Entries = ets:tab2list(?TABLE_ETS),
    List = lists:map(
        fun({Id, Res, Timestamp}) ->
            #{
                id => Id,
                pista => maps:get(pista_id, Res, maps:get(<<"pista_id">>, Res, <<"shinjuku-9">>)),
                fecha => Timestamp,
                ganador => extraer_ganador(Res)
            }
        end,
        Entries
    ),
    {reply, List, State};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_call}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, State) ->
    case State#state.dets_file of
        "" -> ok;
        _ -> dets:close(?TABLE_DETS)
    end,
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

extraer_ganador(Res) ->
    case maps:get(clasificacion, Res, maps:get(<<"clasificacion">>, Res, [])) of
        [P1 | _] ->
            #{
                dorsal => maps:get(dorsal, P1, maps:get(<<"dorsal">>, P1, 0)),
                nombre => maps:get(nombre, P1, maps:get(<<"nombre">>, P1, <<"Desconocido">>))
            };
        _ ->
            null
    end.

