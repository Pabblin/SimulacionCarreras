-module(carrera_fsm).
-behaviour(gen_statem).

-export([
    start_link/1,
    get_estado/1,
    forzar_salida/1,
    get_clasificacion/1,
    cambiar_bandera/3,
    piloto_reiniciado/3,
    vuelta_completada/4,
    abandono/3
]).

-export([
    init/1,
    callback_mode/0,
    terminate/3,
    code_change/4
]).

%% Estados
-export([
    parrilla/3,
    en_curso/3,
    bandera/3,
    final/3
]).

-record(data, {
    carrera_id :: binary(),
    pista_id :: binary(),
    longitud_m :: integer(),
    vueltas_total :: integer(),
    num_pilotos :: integer() | undefined,
    tablero_tab :: atom(),
    pilotos_sup :: pid() | atom(),
    pilotos = #{} :: #{integer() => {pid(), reference()}},
    monitors = #{} :: #{reference() => integer()},
    clasificacion_previa = [] :: list(),
    mejor_vuelta_carrera :: {integer(), float()} | undefined,
    escala_tiempo = 1.0 :: float(),
    last_tick_time :: integer() | undefined,
    largada_en_ms = 3000 :: integer(),
    bandera_actual = verde :: verde | amarilla,
    tiempo_inicio :: integer() | undefined,
    resultado_final :: map() | undefined
}).

-define(TICK_INTERVAL_MS, 100).
-define(CIERRE_GRACIA_MS, 180000). %% 3 min para consultar resultados antes del cierre

%% --------------------------------------------------------------------
%% API
%% --------------------------------------------------------------------
start_link(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    ServerName = server_name(CarreraId),
    gen_statem:start_link({local, ServerName}, ?MODULE, CarreraArgs, []).

get_estado(CarreraId) ->
    gen_statem:call(server_name(CarreraId), get_estado).

forzar_salida(CarreraId) ->
    gen_statem:call(server_name(CarreraId), forzar_salida).

get_clasificacion(CarreraId) ->
    gen_statem:call(server_name(CarreraId), get_clasificacion).

cambiar_bandera(CarreraId, Bandera, DuracionMs) ->
    gen_statem:cast(server_name(CarreraId), {cambiar_bandera, Bandera, DuracionMs}).

piloto_reiniciado(Server, Dorsal, NewPid) ->
    gen_statem:cast(Server, {piloto_reiniciado, Dorsal, NewPid}).

vuelta_completada(Server, Dorsal, Vuelta, Tiempo) ->
    gen_statem:cast(Server, {vuelta_completada, Dorsal, Vuelta, Tiempo}).

abandono(Server, Dorsal, Causa) ->
    gen_statem:cast(Server, {abandono, Dorsal, Causa}).

%% --------------------------------------------------------------------
%% gen_statem callbacks
%% --------------------------------------------------------------------
callback_mode() ->
    state_functions.

%% ------------------------------------------------------------------------
%% Temporizadores autoreferenciados. Se usan self-messages (erlang:send_after)
%% en lugar de las acciones {timeout/state_timeout} de gen_statem porque en
%% gen_statem CUALQUIER evento gestionado sin devolver la acción correspondiente
%% cancela/reinicia el timer pendiente. Como cuotas_server llama a get_estado
%% cada segundo y los ticks llegan cada 100 ms, un state_timeout se cancelaría
%% o resetearía continuamente. Así el bucle de simulación es robusto (Plan §3).
%% ------------------------------------------------------------------------
arm_tick() ->
    erlang:send_after(?TICK_INTERVAL_MS, self(), tick).

arm_largada(Ms) ->
    erlang:send_after(Ms, self(), cuenta_atras_fin).

arm_bandera(Ms) ->
    erlang:send_after(Ms, self(), fin_bandera_amarilla).

init(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    PistaId = maps:get(pista, CarreraArgs, <<"shinjuku-9">>),
    TabName = binary_to_atom(<<"neogp_tab_", CarreraId/binary>>),
    SupName = binary_to_atom(<<"neogp_pilotos_sup_", CarreraId/binary>>),
    Vueltas = maps:get(vueltas, CarreraArgs, 15),
    LongitudM = maps:get(longitud_m, CarreraArgs, 6840),
    NumPilotos = maps:get(num_pilotos, CarreraArgs, undefined),
    Escala = float(maps:get(escala_tiempo, CarreraArgs, 7.2)),
    LargadaMs = maps:get(largada_en_ms, CarreraArgs, 3000),
    AutoStart = maps:get(inicio_automatico, CarreraArgs, true),

    Data0 = #data{
        carrera_id = CarreraId,
        pista_id = PistaId,
        longitud_m = LongitudM,
        vueltas_total = Vueltas,
        num_pilotos = NumPilotos,
        tablero_tab = TabName,
        pilotos_sup = SupName,
        escala_tiempo = Escala,
        largada_en_ms = LargadaMs,
        bandera_actual = verde
    },

    %% Comprobar si retomamos de snapshot previo
    case ets:lookup(TabName, {fsm_state, CarreraId}) of
        [{_, Snapshot}] ->
            EstadoPrev = maps:get(estado, Snapshot, parrilla),
            Data1 = Data0#data{
                vueltas_total = maps:get(vueltas_total, Snapshot, Vueltas),
                bandera_actual = maps:get(bandera, Snapshot, verde)
            },
            case EstadoPrev of
                en_curso ->
                    arm_tick(),
                    {ok, en_curso, Data1};
                bandera ->
                    arm_tick(),
                    {ok, bandera, Data1};
                final ->
                    {ok, final, Data1};
                _ ->
                    if AutoStart -> arm_largada(LargadaMs); true -> ok end,
                    {ok, parrilla, Data1}
            end;
        [] ->
            ets:insert(TabName, {{fsm_state, CarreraId}, #{
                estado => parrilla,
                vuelta_lider => 1,
                bandera => verde,
                vueltas_total => Vueltas
            }}),
            if AutoStart -> arm_largada(LargadaMs); true -> ok end,
            {ok, parrilla, Data0}
    end.

%% --------------------------------------------------------------------
%% ESTADO: PARRILLA
%% --------------------------------------------------------------------
parrilla({call, From}, get_estado, Data) ->
    {keep_state, Data, [{reply, From, build_info(parrilla, Data)}]};

parrilla({call, From}, get_clasificacion, Data) ->
    Clasif = obtener_clasificacion_actual(Data),
    {keep_state, Data, [{reply, From, Clasif}]};

parrilla({call, From}, forzar_salida, Data) ->
    {next_state, en_curso, Data, [{reply, From, ok}, {next_event, internal, iniciar_carrera}]};

parrilla(info, cuenta_atras_fin, Data) ->
    {next_state, en_curso, Data, [{next_event, internal, iniciar_carrera}]};

parrilla(internal, iniciar_carrera, Data) ->
    Data1 = arrancar_pilotos(Data),
    guardar_snapshot_fsm(en_curso, Data1),
    neogp_pubsub:broadcast(Data1#data.carrera_id, #{
        tipo => <<"estado_cambiado">>,
        estado => <<"en_curso">>
    }),
    Now = erlang:monotonic_time(millisecond),
    arm_tick(),
    {keep_state, Data1#data{last_tick_time = Now, tiempo_inicio = erlang:system_time(second)}};

parrilla(cast, {piloto_reiniciado, Dorsal, NewPid}, Data) ->
    Data1 = registrar_monitoreo_piloto(Dorsal, NewPid, Data),
    {keep_state, Data1};

parrilla(info, {'DOWN', Ref, process, _Pid, _Reason}, Data) ->
    Data1 = manejar_down_piloto(Ref, Data),
    {keep_state, Data1};

parrilla(_EventType, _EventContent, Data) ->
    {keep_state, Data}.

%% --------------------------------------------------------------------
%% ESTADO: EN_CURSO
%% --------------------------------------------------------------------
en_curso(info, tick, Data) ->
    {Data1, Acciones} = ejecutar_tick(en_curso, Data),
    arm_tick(),
    {keep_state, Data1, Acciones};

en_curso(internal, iniciar_carrera, Data) ->
    Data1 = arrancar_pilotos(Data),
    guardar_snapshot_fsm(en_curso, Data1),
    neogp_pubsub:broadcast(Data1#data.carrera_id, #{
        tipo => <<"estado_cambiado">>,
        estado => <<"en_curso">>
    }),
    Now = erlang:monotonic_time(millisecond),
    arm_tick(),
    {keep_state, Data1#data{last_tick_time = Now, tiempo_inicio = erlang:system_time(second)}};

en_curso({call, From}, get_estado, Data) ->
    {keep_state, Data, [{reply, From, build_info(en_curso, Data)}]};

en_curso({call, From}, get_clasificacion, Data) ->
    Clasif = obtener_clasificacion_actual(Data),
    {keep_state, Data, [{reply, From, Clasif}]};

en_curso({call, From}, forzar_salida, Data) ->
    {keep_state, Data, [{reply, From, {error, ya_iniciada}}]};

en_curso(cast, {cambiar_bandera, amarilla, DuracionMs}, Data) ->
    guardar_snapshot_fsm(bandera, Data#data{bandera_actual = amarilla}),
    neogp_pubsub:broadcast(Data#data.carrera_id, #{
        tipo => <<"evento">>,
        evento => #{tipo => <<"bandera_amarilla">>, duracion_ms => DuracionMs}
    }),
    arm_bandera(DuracionMs),
    %% El bucle de tick sigue vivo (send_after propios), no se reinicia aquí.
    {next_state, bandera, Data#data{bandera_actual = amarilla}};

en_curso(cast, {vuelta_completada, Dorsal, Vuelta, Tiempo}, Data) ->
    Data1 = procesar_vuelta(Dorsal, Vuelta, Tiempo, Data),
    verificar_fin_carrera(en_curso, Data1);

en_curso(cast, {abandono, Dorsal, Causa}, Data) ->
    Data1 = procesar_abandono(Dorsal, Causa, Data),
    verificar_fin_carrera(en_curso, Data1);

en_curso(cast, {piloto_reiniciado, Dorsal, NewPid}, Data) ->
    Data1 = registrar_monitoreo_piloto(Dorsal, NewPid, Data),
    {keep_state, Data1};

en_curso(info, {'DOWN', Ref, process, _Pid, _Reason}, Data) ->
    Data1 = manejar_down_piloto(Ref, Data),
    {keep_state, Data1};

en_curso(_EventType, _EventContent, Data) ->
    {keep_state, Data}.

%% --------------------------------------------------------------------
%% ESTADO: BANDERA (Amarilla)
%% --------------------------------------------------------------------
bandera(info, tick, Data) ->
    {Data1, Acciones} = ejecutar_tick(bandera, Data),
    arm_tick(),
    {keep_state, Data1, Acciones};

bandera(info, fin_bandera_amarilla, Data) ->
    guardar_snapshot_fsm(en_curso, Data#data{bandera_actual = verde}),
    neogp_pubsub:broadcast(Data#data.carrera_id, #{
        tipo => <<"evento">>,
        evento => #{tipo => <<"bandera_verde">>}
    }),
    %% El bucle de tick ya está activo; no se rearma para no duplicarlo.
    {next_state, en_curso, Data#data{bandera_actual = verde}};

bandera({call, From}, get_estado, Data) ->
    {keep_state, Data, [{reply, From, build_info(bandera, Data)}]};

bandera({call, From}, get_clasificacion, Data) ->
    Clasif = obtener_clasificacion_actual(Data),
    {keep_state, Data, [{reply, From, Clasif}]};

bandera(cast, {vuelta_completada, Dorsal, Vuelta, Tiempo}, Data) ->
    Data1 = procesar_vuelta(Dorsal, Vuelta, Tiempo, Data),
    verificar_fin_carrera(bandera, Data1);

bandera(cast, {abandono, Dorsal, Causa}, Data) ->
    Data1 = procesar_abandono(Dorsal, Causa, Data),
    verificar_fin_carrera(bandera, Data1);

bandera(cast, {piloto_reiniciado, Dorsal, NewPid}, Data) ->
    Data1 = registrar_monitoreo_piloto(Dorsal, NewPid, Data),
    {keep_state, Data1};

bandera(info, {'DOWN', Ref, process, _Pid, _Reason}, Data) ->
    Data1 = manejar_down_piloto(Ref, Data),
    {keep_state, Data1};

bandera(_EventType, _EventContent, Data) ->
    {keep_state, Data}.

%% --------------------------------------------------------------------
%% ESTADO: FINAL
%% --------------------------------------------------------------------
final({call, From}, get_estado, Data) ->
    {keep_state, Data, [{reply, From, build_info(final, Data)}]};

final({call, From}, get_clasificacion, Data) ->
    Clasif = case Data#data.resultado_final of
        undefined -> obtener_clasificacion_actual(Data);
        Res -> maps:get(clasificacion, Res, [])
    end,
    {keep_state, Data, [{reply, From, Clasif}]};

%% Cierre tras la gracia: desde un proceso no linkeado para no deadlockear
%% al supervisor del que este FSM es hijo.
final(info, {cierre_por_gracia, CarreraId}, Data) ->
    spawn(fun() -> catch carreras_sup:detener_carrera(CarreraId) end),
    {keep_state, Data};

final(_EventType, _EventContent, Data) ->
    {keep_state, Data}.

%% --------------------------------------------------------------------
%% Helpers y lógica de simulación
%% --------------------------------------------------------------------
ejecutar_tick(EstadoNombre, Data) ->
    Now = erlang:monotonic_time(millisecond),
    Last = case Data#data.last_tick_time of
        undefined -> Now - ?TICK_INTERVAL_MS;
        T -> T
    end,
    DtRaw = max(10, Now - Last),

    T0 = erlang:monotonic_time(),
    %% Obtener clima y grip de pista_server
    CarreraId = Data#data.carrera_id,
    Clima = pista_server:get_clima(CarreraId),
    Grip = pista_server:get_grip(CarreraId),

    Contexto = #{
        bandera => Data#data.bandera_actual,
        clima => Clima,
        grip => Grip,
        escala_tiempo => Data#data.escala_tiempo
    },

    %% Ticks a los procesos piloto
    maps:foreach(
        fun(_Dorsal, {Pid, _Ref}) ->
            piloto_server:tick(Pid, DtRaw, Contexto)
        end,
        Data#data.pilotos
    ),

    %% Leer tablero ETS
    ClasifRaw = leer_tablero_completo(Data#data.tablero_tab),
    ClasifOrdenada = clasificacion:ordenar(ClasifRaw),

    %% Detectar adelantamientos solo si bandera es verde
    Prev = Data#data.clasificacion_previa,
    if
        EstadoNombre =:= en_curso andalso Prev =/= [] ->
            Adelantamientos = clasificacion:detectar_adelantamientos(Prev, ClasifOrdenada),
            lists:foreach(
                fun(#{adelantador := A, adelantado := B}) ->
                    catch neogp_metrics:inc_adelantamientos(Data#data.pista_id),
                    neogp_pubsub:broadcast(CarreraId, #{
                        tipo => <<"evento">>,
                        evento => #{
                            tipo => <<"adelantamiento">>,
                            adelantador => A,
                            adelantado => B,
                            tiempo => erlang:system_time(millisecond)
                        }
                    })
                end,
                Adelantamientos
            );
        true ->
            ok
    end,

    ConPosiciones = clasificacion:calcular_posiciones(ClasifOrdenada),

    %% Guardar snapshot del lider
    VueltaLider = case ConPosiciones of
        [Lider | _] -> maps:get(vuelta, Lider, 1);
        [] -> 1
    end,
    guardar_snapshot_fsm(EstadoNombre, Data#data{clasificacion_previa = ConPosiciones}),

    %% Emitir frame posiciones por WS
    Frame = #{
        tipo => <<"posiciones">>,
        carrera_id => CarreraId,
        estado => atom_to_binary(EstadoNombre),
        bandera => atom_to_binary(Data#data.bandera_actual),
        vuelta_lider => VueltaLider,
        vueltas_total => Data#data.vueltas_total,
        pilotos => sanitizar_para_json(ConPosiciones)
    },
    neogp_pubsub:broadcast(CarreraId, Frame),

    %% Registrar duración de tick para métricas
    TickDur = erlang:monotonic_time() - T0,
    catch neogp_metrics:observe_tick_duration(erlang:convert_time_unit(TickDur, native, second)),

    Data1 = Data#data{
        clasificacion_previa = ConPosiciones,
        last_tick_time = Now
    },
    {Data1, []}.

arrancar_pilotos(Data) ->
    CarreraId = Data#data.carrera_id,
    CatalogoCompleto = cargar_pilotos_catalogo(),
    CatalogoPilotos = seleccionar_pilotos(CatalogoCompleto, Data#data.num_pilotos),
    TabName = Data#data.tablero_tab,
    Sup = Data#data.pilotos_sup,
    LongitudM = Data#data.longitud_m,

    PilotoEntries = lists:map(
        fun(PConfig) ->
            Dorsal = maps:get(dorsal, PConfig),
            Args = #{
                carrera_id => CarreraId,
                dorsal => Dorsal,
                config => PConfig,
                fsm => self(),
                pista => pista_server:server_name(CarreraId),
                tablero_tab => TabName,
                longitud_m => LongitudM
            },
            case pilotos_sup:iniciar_piloto(Sup, Args) of
                {ok, Pid} ->
                    Ref = erlang:monitor(process, Pid),
                    {Dorsal, Pid, Ref};
                {error, {already_started, Pid}} ->
                    Ref = erlang:monitor(process, Pid),
                    {Dorsal, Pid, Ref}
            end
        end,
        CatalogoPilotos
    ),

    PilotosMap = maps:from_list([{D, {P, R}} || {D, P, R} <- PilotoEntries]),
    MonitorsMap = maps:from_list([{R, D} || {D, _P, R} <- PilotoEntries]),
    Data#data{pilotos = PilotosMap, monitors = MonitorsMap}.

registrar_monitoreo_piloto(Dorsal, NewPid, Data) ->
    OldMonitors = maps:filter(fun(_R, D) -> D =/= Dorsal end, Data#data.monitors),
    Ref = erlang:monitor(process, NewPid),
    NewPilotos = maps:put(Dorsal, {NewPid, Ref}, Data#data.pilotos),
    NewMonitors = maps:put(Ref, Dorsal, OldMonitors),
    Data#data{pilotos = NewPilotos, monitors = NewMonitors}.

manejar_down_piloto(Ref, Data) ->
    case maps:take(Ref, Data#data.monitors) of
        error ->
            Data;
        {Dorsal, RestMonitors} ->
            PilotosMap = maps:remove(Dorsal, Data#data.pilotos),
            Key = {piloto, Dorsal},
            Tab = Data#data.tablero_tab,
            case ets:lookup(Tab, Key) of
                [{Key, PState}] ->
                    case maps:get(estado, PState) of
                        dnf ->
                            ok;
                        _ ->
                            PState1 = PState#{estado => reiniciando, velocidad => 0.0},
                            ets:insert(Tab, {Key, PState1}),
                            %% Reordenar y emitir clasificacion_reordenada
                            ClasifRaw = leer_tablero_completo(Tab),
                            Clasif = clasificacion:calcular_posiciones(clasificacion:ordenar(ClasifRaw)),
                            neogp_pubsub:broadcast(Data#data.carrera_id, #{
                                tipo => <<"clasificacion_reordenada">>,
                                clasificacion => sanitizar_para_json(Clasif)
                            })
                    end;
                [] ->
                    ok
            end,
            Data#data{pilotos = PilotosMap, monitors = RestMonitors}
    end.

procesar_vuelta(Dorsal, Vuelta, Tiempo, Data) ->
    catch neogp_metrics:inc_vueltas(Data#data.pista_id, Dorsal),
    catch neogp_metrics:observe_tiempo_vuelta(Tiempo),

    Mejor = case Data#data.mejor_vuelta_carrera of
        undefined -> {Dorsal, Tiempo};
        {_PrevD, PrevT} when Tiempo < PrevT -> {Dorsal, Tiempo};
        Other -> Other
    end,

    neogp_pubsub:broadcast(Data#data.carrera_id, #{
        tipo => <<"evento">>,
        evento => #{
            tipo => <<"vuelta_completada">>,
            dorsal => Dorsal,
            vuelta => Vuelta,
            tiempo => round_float(Tiempo, 2)
        }
    }),
    Data#data{mejor_vuelta_carrera = Mejor}.

procesar_abandono(Dorsal, Causa, Data) ->
    catch neogp_metrics:inc_abandonos(atom_to_binary(Causa)),
    neogp_pubsub:broadcast(Data#data.carrera_id, #{
        tipo => <<"evento">>,
        evento => #{
            tipo => <<"abandono">>,
            dorsal => Dorsal,
            causa => atom_to_binary(Causa)
        }
    }),
    Data.

verificar_fin_carrera(_EstadoActual, Data) ->
    Tab = Data#data.tablero_tab,
    Pilotos = leer_tablero_completo(Tab),
    VueltasTotal = Data#data.vueltas_total,

    %% Comprobar si algún piloto completó todas las vueltas
    LiderTermino = lists:any(
        fun(P) ->
            maps:get(vuelta, P, 1) > VueltasTotal
        end,
        Pilotos
    ),

    %% Si el líder terminó o todos son DNF
    Activos = [P || P <- Pilotos, maps:get(estado, P) =:= en_pista orelse maps:get(estado, P) =:= reiniciando],
    if
        LiderTermino orelse (Activos =:= [] andalso Pilotos =/= []) ->
            finalizar_carrera(Data);
        true ->
            {keep_state, Data}
    end.

finalizar_carrera(Data) ->
    Tab = Data#data.tablero_tab,
    ClasifRaw = leer_tablero_completo(Tab),
    ClasifOrdenada = clasificacion:calcular_posiciones(clasificacion:ordenar(ClasifRaw)),

    %% Marcar en_pista como terminados
    ClasifFinal = lists:map(
        fun(P) ->
            case maps:get(estado, P) of
                en_pista -> P#{estado => terminado};
                _ -> P
            end
        end,
        ClasifOrdenada
    ),

    DorsalVR = case Data#data.mejor_vuelta_carrera of
        {DVR, _} -> DVR;
        undefined -> undefined
    end,

    ConPuntos = puntos:asignar_puntos(ClasifFinal, DorsalVR),

    Resultado = #{
        carrera_id => Data#data.carrera_id,
        pista_id => Data#data.pista_id,
        vueltas => Data#data.vueltas_total,
        clasificacion => sanitizar_para_json(ConPuntos),
        mejor_vuelta => case Data#data.mejor_vuelta_carrera of
            {D, T} -> #{dorsal => D, tiempo => round_float(T, 2)};
            undefined -> null
        end,
        fecha_fin => erlang:system_time(second)
    },

    %% Guardar en resultados_store
    catch resultados_store:guardar(Data#data.carrera_id, Resultado),

    %% Avisar a boletos_server (Fase 8)
    catch boletos_server:liquidar(Data#data.carrera_id, Resultado),

    guardar_snapshot_fsm(final, Data#data{resultado_final = Resultado}),

    neogp_pubsub:broadcast(Data#data.carrera_id, #{
        tipo => <<"final">>,
        resultado => Resultado
    }),

    %% Cierre de la carrera tras un periodo de gracia (Plan Backend §3)
    CarreraId = Data#data.carrera_id,
    erlang:send_after(?CIERRE_GRACIA_MS, self(), {cierre_por_gracia, CarreraId}),

    {next_state, final, Data#data{resultado_final = Resultado}}.

guardar_snapshot_fsm(EstadoNombre, Data) ->
    Snapshot = #{
        carrera_id => Data#data.carrera_id,
        estado => EstadoNombre,
        bandera => Data#data.bandera_actual,
        vueltas_total => Data#data.vueltas_total
    },
    ets:insert(Data#data.tablero_tab, {{fsm_state, Data#data.carrera_id}, Snapshot}).

leer_tablero_completo(Tab) ->
    MatchSpec = [{{{piloto, '_'}, '$1'}, [], ['$1']}],
    ets:select(Tab, MatchSpec).

obtener_clasificacion_actual(Data) ->
    Raw = leer_tablero_completo(Data#data.tablero_tab),
    clasificacion:calcular_posiciones(clasificacion:ordenar(Raw)).

build_info(Estado, Data) ->
    #{
        id => Data#data.carrera_id,
        pista => Data#data.pista_id,
        estado => atom_to_binary(Estado),
        bandera => atom_to_binary(Data#data.bandera_actual),
        vueltas_total => Data#data.vueltas_total
    }.

cargar_pilotos_catalogo() ->
    PrivDir = code:priv_dir(neogp),
    File = filename:join(PrivDir, "pilotos.eterm"),
    case file:consult(File) of
        {ok, [Pilotos]} -> Pilotos;
        {ok, Pilotos} -> Pilotos;
        {error, _} -> []
    end.

%% Selecciona los primeros N pilotos del catálogo para esta carrera, de modo que
%% los pilotos arrancados coincidan con num_pilotos y con los mercados generados
%% por cuotas_server (que aplica el mismo recorte). Si N no es un entero
%% positivo, devuelve el catálogo entero.
seleccionar_pilotos(Catalogo, NumPilotos)
        when is_list(Catalogo), is_integer(NumPilotos), NumPilotos > 0 ->
    lists:sublist(Catalogo, NumPilotos);
seleccionar_pilotos(Catalogo, _NumPilotos) ->
    Catalogo.

server_name(CarreraId) ->
    binary_to_atom(<<"neogp_fsm_", CarreraId/binary>>).

sanitizar_para_json(List) when is_list(List) ->
    [sanitizar_para_json(X) || X <- List];
sanitizar_para_json(Map) when is_map(Map) ->
    maps:fold(
        fun(K, V, Acc) ->
            KeyBin = if is_atom(K) -> atom_to_binary(K); true -> K end,
            Acc#{KeyBin => sanitizar_val(V)}
        end,
        #{},
        Map
    );
sanitizar_para_json(Val) ->
    sanitizar_val(Val).

sanitizar_val(undefined) -> null;
sanitizar_val(Atom) when is_atom(Atom) -> atom_to_binary(Atom);
sanitizar_val(Float) when is_float(Float) -> round_float(Float, 2);
sanitizar_val(Pid) when is_pid(Pid) -> list_to_binary(pid_to_list(Pid));
sanitizar_val(Ref) when is_reference(Ref) -> list_to_binary(ref_to_list(Ref));
sanitizar_val(List) when is_list(List) ->
    case io_lib:printable_list(List) of
        true -> list_to_binary(List);
        false -> [sanitizar_val(X) || X <- List]
    end;
sanitizar_val(Map) when is_map(Map) -> sanitizar_para_json(Map);
sanitizar_val(Other) -> Other.

round_float(F, Decimals) ->
    Multiplier = math:pow(10, Decimals),
    round(F * Multiplier) / Multiplier.

terminate(_Reason, _State, _Data) ->
    ok.

code_change(_OldVsn, State, Data, _Extra) ->
    {ok, State, Data}.
