-module(piloto_server).
-behaviour(gen_server).

-export([
    start_link/1,
    tick/3,
    get_telemetria/1,
    forzar_dnf/2
]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-record(state, {
    carrera_id :: binary(),
    dorsal :: integer(),
    fsm_pid :: pid() | atom(),
    tablero_tab :: atom(),
    longitud_m :: integer(),
    piloto_data :: map()
}).

%% --------------------------------------------------------------------
%% API
%% --------------------------------------------------------------------
start_link(Args) ->
    gen_server:start_link(?MODULE, Args, []).

tick(Pid, DtRaw, Contexto) ->
    gen_server:cast(Pid, {tick, DtRaw, Contexto}).

get_telemetria(Pid) ->
    gen_server:call(Pid, get_telemetria).

forzar_dnf(Pid, Causa) ->
    gen_server:cast(Pid, {forzar_dnf, Causa}).

%% --------------------------------------------------------------------
%% gen_server callbacks
%% --------------------------------------------------------------------
init(Args) ->
    CarreraId = maps:get(carrera_id, Args),
    Dorsal = maps:get(dorsal, Args),
    TableroTab = maps:get(tablero_tab, Args),
    FsmPid = maps:get(fsm, Args),
    LongitudM = maps:get(longitud_m, Args, 6840),
    Config = maps:get(config, Args, #{}),

    Key = {piloto, Dorsal},
    case ets:lookup(TableroTab, Key) of
        [{Key, PrevState}] ->
            %% Recuperación tras crash
            Reinicios = maps:get(reinicios, PrevState, 0) + 1,
            catch neogp_metrics:inc_reinicios(<<"piloto">>),
            if
                Reinicios >= 3 ->
                    %% Exceso de fallos: DNF por fallo_proceso
                    DnfState = PrevState#{
                        estado => dnf,
                        causa_dnf => fallo_proceso,
                        reinicios => Reinicios,
                        velocidad => 0.0
                    },
                    ets:insert(TableroTab, {Key, DnfState}),
                    notificar_fsm(FsmPid, {abandono, Dorsal, fallo_proceso}),
                    {stop, normal};
                true ->
                    %% Retoma con velocidad 0 y snapshot previo
                    Restored = PrevState#{
                        velocidad => 0.0,
                        estado => en_pista,
                        reinicios => Reinicios
                    },
                    ets:insert(TableroTab, {Key, Restored}),
                    notificar_fsm(FsmPid, {piloto_reiniciado, Dorsal, self()}),
                    State = #state{
                        carrera_id = CarreraId,
                        dorsal = Dorsal,
                        fsm_pid = FsmPid,
                        tablero_tab = TableroTab,
                        longitud_m = LongitudM,
                        piloto_data = Restored
                    },
                    {ok, State}
            end;
        [] ->
            %% Inicio nuevo
            Initial = fisica:init_piloto(Dorsal, Config),
            ets:insert(TableroTab, {Key, Initial}),
            State = #state{
                carrera_id = CarreraId,
                dorsal = Dorsal,
                fsm_pid = FsmPid,
                tablero_tab = TableroTab,
                longitud_m = LongitudM,
                piloto_data = Initial
            },
            {ok, State}
    end.

handle_call(get_telemetria, _From, State) ->
    {reply, State#state.piloto_data, State};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_call}, State}.

handle_cast({tick, DtRaw, Contexto}, State) ->
    P0 = State#state.piloto_data,
    case maps:get(estado, P0) of
        en_pista ->
            P1 = fisica:actualizar(P0, DtRaw, Contexto),
            TableroTab = State#state.tablero_tab,
            Dorsal = State#state.dorsal,
            FsmPid = State#state.fsm_pid,
            LongitudM = float(State#state.longitud_m),

            %% Comprobar si completó vuelta
            Dist = maps:get(distancia, P1),
            P2 = if
                Dist >= LongitudM ->
                    VueltaActual = maps:get(vuelta, P1),
                    TiempoVuelta = maps:get(tiempo_vuelta_actual, P1),
                    notificar_fsm(FsmPid, {vuelta_completada, Dorsal, VueltaActual, TiempoVuelta}),

                    Mejor = case maps:get(mejor_vuelta, P1) of
                        undefined -> TiempoVuelta;
                        M when TiempoVuelta < M -> TiempoVuelta;
                        M -> M
                    end,
                    VueltasList = [TiempoVuelta | maps:get(tiempos_vueltas, P1, [])],
                    P1#{
                        distancia => Dist - LongitudM,
                        vuelta => VueltaActual + 1,
                        tiempo_vuelta_actual => 0.0,
                        mejor_vuelta => Mejor,
                        tiempos_vueltas => VueltasList
                    };
                true ->
                    P1
            end,

            %% Comprobar DNF
            case maps:get(estado, P2) of
                dnf ->
                    Causa = maps:get(causa_dnf, P2, mecanico),
                    ets:insert(TableroTab, {{piloto, Dorsal}, P2}),
                    notificar_fsm(FsmPid, {abandono, Dorsal, Causa}),
                    {stop, normal, State#state{piloto_data = P2}};
                _ ->
                    ets:insert(TableroTab, {{piloto, Dorsal}, P2}),
                    {noreply, State#state{piloto_data = P2}}
            end;
        _ ->
            {noreply, State}
    end;

handle_cast({forzar_dnf, Causa}, State) ->
    Dorsal = State#state.dorsal,
    P0 = State#state.piloto_data,
    P1 = P0#{estado => dnf, causa_dnf => Causa, velocidad => 0.0},
    ets:insert(State#state.tablero_tab, {{piloto, Dorsal}, P1}),
    notificar_fsm(State#state.fsm_pid, {abandono, Dorsal, Causa}),
    {stop, normal, State#state{piloto_data = P1}};

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, _State) ->
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% El FSM gestiona vuelta_completada/abandono/piloto_reiniciado como eventos
%% `cast' de gen_statem. Un envío crudo (`!') llegaría como evento `info' y el
%% catch-all del FSM lo descartaría, impidiendo que la carrera avance y termine.
notificar_fsm(Fsm, Msg) when is_pid(Fsm) ->
    gen_statem:cast(Fsm, Msg);
notificar_fsm(Fsm, Msg) when is_atom(Fsm) ->
    case whereis(Fsm) of
        Pid when is_pid(Pid) -> gen_statem:cast(Pid, Msg);
        undefined -> ok
    end.

