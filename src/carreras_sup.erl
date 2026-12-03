-module(carreras_sup).
-behaviour(supervisor).

-export([
    start_link/0,
    iniciar_carrera/1,
    detener_carrera/1,
    listar_carreras/0
]).

-export([init/1]).

-define(TABLE_CARRERAS, neogp_carreras).

start_link() ->
    case ets:info(?TABLE_CARRERAS) of
        undefined ->
            ets:new(?TABLE_CARRERAS, [set, public, named_table, {read_concurrency, true}]);
        _ ->
            ok
    end,
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

iniciar_carrera(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    case supervisor:start_child(?MODULE, [CarreraArgs]) of
        {ok, SupPid} ->
            ets:insert(?TABLE_CARRERAS, {CarreraId, SupPid, CarreraArgs, erlang:system_time(second)}),
            catch neogp_metrics:inc_carreras_activas(),
            %% Monitorizar para actualizar métrica y reembolsar boletos si muere definitivamente (Fase 8)
            spawn(fun() -> monitorear_carrera_sup(CarreraId, SupPid) end),
            {ok, CarreraId, SupPid};
        {error, Reason} ->
            {error, Reason}
    end.

detener_carrera(CarreraId) ->
    case ets:lookup(?TABLE_CARRERAS, CarreraId) of
        [{CarreraId, SupPid, _Args, _Time}] ->
            ets:delete(?TABLE_CARRERAS, CarreraId),
            catch neogp_metrics:dec_carreras_activas(),
            supervisor:terminate_child(?MODULE, SupPid);
        [] ->
            {error, no_encontrada}
    end.

listar_carreras() ->
    Entries = ets:tab2list(?TABLE_CARRERAS),
    lists:map(
        fun({Id, SupPid, Args, Time}) ->
            Estado = case is_process_alive(SupPid) of
                true ->
                    case catch carrera_fsm:get_estado(Id) of
                        #{estado := E} -> E;
                        _ -> <<"desconocido">>
                    end;
                false ->
                    <<"detenida">>
            end,
            #{
                id => Id,
                pista => maps:get(pista, Args, <<"shinjuku-9">>),
                vueltas => maps:get(vueltas, Args, 15),
                estado => Estado,
                creada => Time
            }
        end,
        Entries
    ).

init([]) ->
    SupFlags = #{
        strategy => simple_one_for_one,
        intensity => 20,
        period => 10
    },
    ChildSpec = #{
        id => carrera_sup,
        start => {carrera_sup, start_link, []},
        restart => temporary,
        shutdown => 5000,
        type => supervisor,
        modules => [carrera_sup]
    },
    {ok, {SupFlags, [ChildSpec]}}.

monitorear_carrera_sup(CarreraId, SupPid) ->
    Ref = erlang:monitor(process, SupPid),
    receive
        {'DOWN', Ref, process, SupPid, Reason} ->
            ets:delete(?TABLE_CARRERAS, CarreraId),
            catch neogp_metrics:dec_carreras_activas(),
            %% Si muere definitivamente (no es parada normal ni cierre esperado):
            %% Reembolsar todos los boletos abiertos de esa carrera (Fase 8)
            if
                Reason =/= normal andalso Reason =/= shutdown ->
                    catch boletos_server:reembolsar_carrera_abortada(CarreraId);
                true ->
                    ok
            end
    end.

