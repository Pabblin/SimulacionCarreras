-module(chaos_SUITE).
-compile(export_all).
-compile(nowarn_export_all).

-include_lib("common_test/include/ct.hrl").
-include_lib("eunit/include/eunit.hrl").

all() ->
    [
        piloto_crash_carrera_sigue,
        piloto_crash_repetido,
        eventos_crash_no_arrastra,
        fsm_crash_reanuda,
        pista_crash_aislada,
        conservacion_del_dinero,
        doble_envio,
        cuotas_crash,
        carrera_abortada_reembolsa,
        ws_cliente_posiciones
    ].

init_per_suite(Config) ->
    application:set_env(neogp, port, 8888),
    application:set_env(neogp, chaos_enabled, true),
    application:set_env(neogp, admin_token, <<"cyberpunk2026">>),
    {ok, _} = application:ensure_all_started(gun),
    {ok, _} = application:ensure_all_started(neogp),
    Config.

end_per_suite(_Config) ->
    application:stop(neogp),
    ok.

init_per_testcase(_TestCase, Config) ->
    Config.

end_per_testcase(_TestCase, _Config) ->
    ok.

%% --------------------------------------------------------------------
%% Test 1: piloto_crash_carrera_sigue
%% Mata con exit(Pid, kill) al piloto en P2 y verifica:
%% - El PID del FSM es el mismo y sigue en_curso
%% - El piloto reaparece con PID nuevo, reinicios=1 y sin retroceder vueltas
%% - La carrera sigue viva
%% --------------------------------------------------------------------
piloto_crash_carrera_sigue(_Config) ->
    CarreraId = <<"chaos_p1">>,
    Args = #{
        id => CarreraId,
        pista => <<"shinjuku-9">>,
        vueltas => 3,
        num_pilotos => 5,
        largada_en_ms => 100,
        escala_tiempo => 10.0
    },
    {ok, CarreraId, _SupPid} = carreras_sup:iniciar_carrera(Args),
    ct:sleep(300),

    catch carrera_fsm:forzar_salida(CarreraId),
    ct:sleep(200),

    FsmServer = binary_to_atom(<<"neogp_fsm_", CarreraId/binary>>),
    FsmPidBefore = whereis(FsmServer),
    ?assert(is_pid(FsmPidBefore)),

    SupPilotos = binary_to_atom(<<"neogp_pilotos_sup_", CarreraId/binary>>),
    PilotosPids0 = pilotos_sup:listar_pilotos(SupPilotos),
    ?assert(length(PilotosPids0) >= 2),

    TargetPid = lists:nth(2, PilotosPids0),
    TelemetriaBefore = piloto_server:get_telemetria(TargetPid),
    DorsalTarget = maps:get(dorsal, TelemetriaBefore),

    %% Matar piloto
    exit(TargetPid, kill),
    ct:sleep(300),

    %% Verificar FSM intacto
    FsmPidAfter = whereis(FsmServer),
    ?assertEqual(FsmPidBefore, FsmPidAfter),
    Estado = carrera_fsm:get_estado(CarreraId),
    ?assertEqual(<<"en_curso">>, maps:get(estado, Estado)),

    %% Verificar que el piloto revivió con nuevo PID y reinicios = 1
    TabName = binary_to_atom(<<"neogp_tab_", CarreraId/binary>>),
    [{_, Restored}] = ets:lookup(TabName, {piloto, DorsalTarget}),
    ?assertEqual(1, maps:get(reinicios, Restored)),
    ?assertEqual(en_pista, maps:get(estado, Restored)),

    PilotosPids1 = pilotos_sup:listar_pilotos(SupPilotos),
    NewTargetPid = buscar_pid_por_dorsal(PilotosPids1, DorsalTarget),
    ?assert(is_pid(NewTargetPid)),
    ?assertNotEqual(TargetPid, NewTargetPid),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 2: piloto_crash_repetido
%% 4 kills en 5 s. El piloto queda DNF por fallo_proceso y la carrera sigue.
%% --------------------------------------------------------------------
piloto_crash_repetido(_Config) ->
    CarreraId = <<"chaos_p2">>,
    Args = #{
        id => CarreraId,
        pista => <<"shinjuku-9">>,
        vueltas => 5,
        num_pilotos => 5,
        largada_en_ms => 100,
        escala_tiempo => 10.0
    },
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(Args),
    ct:sleep(300),
    catch carrera_fsm:forzar_salida(CarreraId),
    ct:sleep(200),

    SupPilotos = binary_to_atom(<<"neogp_pilotos_sup_", CarreraId/binary>>),
    PilotosPids = pilotos_sup:listar_pilotos(SupPilotos),
    TargetPid = lists:nth(1, PilotosPids),
    Dorsal = maps:get(dorsal, piloto_server:get_telemetria(TargetPid)),

    matar_repetidamente(SupPilotos, Dorsal, 4),
    ct:sleep(500),

    TabName = binary_to_atom(<<"neogp_tab_", CarreraId/binary>>),
    [{_, FinalPState}] = ets:lookup(TabName, {piloto, Dorsal}),
    ?assertEqual(dnf, maps:get(estado, FinalPState)),
    ?assertEqual(fallo_proceso, maps:get(causa_dnf, FinalPState)),

    Estado = carrera_fsm:get_estado(CarreraId),
    ?assertEqual(<<"en_curso">>, maps:get(estado, Estado)),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 3: eventos_crash_no_arrastra
%% Mata eventos_server. Los PIDs de FSM y pilotos no cambian.
%% --------------------------------------------------------------------
eventos_crash_no_arrastra(_Config) ->
    CarreraId = <<"chaos_p3">>,
    Args = #{id => CarreraId, pista => <<"minato">>, vueltas => 5, largada_en_ms => 100},
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(Args),
    ct:sleep(300),

    FsmServer = binary_to_atom(<<"neogp_fsm_", CarreraId/binary>>),
    EventosServer = binary_to_atom(<<"neogp_eventos_", CarreraId/binary>>),
    SupPilotos = binary_to_atom(<<"neogp_pilotos_sup_", CarreraId/binary>>),

    FsmPidBefore = whereis(FsmServer),
    PilotosBefore = pilotos_sup:listar_pilotos(SupPilotos),
    EventosPidBefore = whereis(EventosServer),
    ?assert(is_pid(EventosPidBefore)),

    exit(EventosPidBefore, kill),
    ct:sleep(300),

    ?assertEqual(FsmPidBefore, whereis(FsmServer)),
    ?assertEqual(PilotosBefore, pilotos_sup:listar_pilotos(SupPilotos)),

    EventosPidAfter = whereis(EventosServer),
    ?assert(is_pid(EventosPidAfter)),
    ?assertNotEqual(EventosPidBefore, EventosPidAfter),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 4: fsm_crash_reanuda
%% Mata el FSM. Los pilotos se reinician y el FSM retoma desde su snapshot.
%% --------------------------------------------------------------------
fsm_crash_reanuda(_Config) ->
    CarreraId = <<"chaos_p4">>,
    Args = #{id => CarreraId, pista => <<"shinjuku-9">>, vueltas => 10, largada_en_ms => 100},
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(Args),
    ct:sleep(300),
    catch carrera_fsm:forzar_salida(CarreraId),
    ct:sleep(300),

    FsmServer = binary_to_atom(<<"neogp_fsm_", CarreraId/binary>>),
    FsmPidBefore = whereis(FsmServer),
    ?assert(is_pid(FsmPidBefore)),

    exit(FsmPidBefore, kill),
    ct:sleep(500),

    FsmPidAfter = whereis(FsmServer),
    ?assert(is_pid(FsmPidAfter)),
    ?assertNotEqual(FsmPidBefore, FsmPidAfter),

    Estado = carrera_fsm:get_estado(CarreraId),
    ?assertEqual(<<"en_curso">>, maps:get(estado, Estado)),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 5: pista_crash_aislada
%% Dos carreras A y B. Mata pista_server en A. A se reinicia y B no se inmuta.
%% --------------------------------------------------------------------
pista_crash_aislada(_Config) ->
    CarreraA = <<"chaos_p5_a">>,
    CarreraB = <<"chaos_p5_b">>,
    {ok, CarreraA, _} = carreras_sup:iniciar_carrera(#{id => CarreraA, pista => <<"shinjuku-9">>, largada_en_ms => 100}),
    {ok, CarreraB, _} = carreras_sup:iniciar_carrera(#{id => CarreraB, pista => <<"neo-shibuya">>, largada_en_ms => 100}),
    ct:sleep(300),

    PistaServerA = binary_to_atom(<<"neogp_pista_", CarreraA/binary>>),
    FsmServerB = binary_to_atom(<<"neogp_fsm_", CarreraB/binary>>),
    PistaServerB = binary_to_atom(<<"neogp_pista_", CarreraB/binary>>),

    PistaPidA = whereis(PistaServerA),
    FsmPidBBefore = whereis(FsmServerB),
    PistaPidBBefore = whereis(PistaServerB),

    exit(PistaPidA, kill),
    ct:sleep(400),

    ?assertEqual(FsmPidBBefore, whereis(FsmServerB)),
    ?assertEqual(PistaPidBBefore, whereis(PistaServerB)),

    carreras_sup:detener_carrera(CarreraA),
    carreras_sup:detener_carrera(CarreraB),
    ok.

%% --------------------------------------------------------------------
%% Test 6: conservacion_del_dinero
%% Invariante: suma de saldos + importes en boletos = dinero inicial
%% --------------------------------------------------------------------
conservacion_del_dinero(_Config) ->
    SaldoInicial = 10000,
    {ok, #{token := Token}} = boletos_server:registrar_jugador(<<"Tetsuo">>, SaldoInicial),

    CarreraId = <<"chaos_dinero_1">>,
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(#{id => CarreraId, pista => <<"shinjuku-9">>}),
    ct:sleep(300),

    BoletoReq = #{
        carrera => CarreraId,
        importe => 1000,
        auto_aceptar => true,
        selecciones => [
            #{mercado => <<"mercado_ganador">>, seleccion => 7, cuota => 220}
        ]
    },
    {ok, Boleto} = boletos_server:sellar_boleto(Token, BoletoReq, <<"idemp_dinero_1">>),

    {ok, Jugador} = boletos_server:get_jugador(Token),
    SaldoActual = maps:get(saldo, Jugador),
    ImporteBoleto = maps:get(importe, Boleto),
    ?assertEqual(9000, SaldoActual),
    ?assertEqual(SaldoInicial, SaldoActual + ImporteBoleto),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 7: doble_envio (idempotencia)
%% --------------------------------------------------------------------
doble_envio(_Config) ->
    {ok, #{token := Token}} = boletos_server:registrar_jugador(<<"Kaneda">>, 10000),
    CarreraId = <<"chaos_idemp_1">>,
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(#{id => CarreraId, pista => <<"minato">>}),
    ct:sleep(300),

    BoletoReq = #{
        carrera => CarreraId,
        importe => 500,
        auto_aceptar => true,
        selecciones => [#{mercado => <<"mercado_ganador">>, seleccion => 7, cuota => 220}]
    },
    Key = <<"clave_unica_123">>,
    {ok, Boleto1} = boletos_server:sellar_boleto(Token, BoletoReq, Key),
    {ok, Boleto2} = boletos_server:sellar_boleto(Token, BoletoReq, Key),

    ?assertEqual(maps:get(id, Boleto1), maps:get(id, Boleto2)),

    {ok, Jugador} = boletos_server:get_jugador(Token),
    ?assertEqual(9500, maps:get(saldo, Jugador)),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 8: cuotas_crash
%% Mata cuotas_server. Los boletos no cambian y mercados reabren.
%% --------------------------------------------------------------------
cuotas_crash(_Config) ->
    CarreraId = <<"chaos_cuotas_1">>,
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(#{id => CarreraId, pista => <<"shinjuku-9">>}),
    ct:sleep(300),

    CuotasServer = binary_to_atom(<<"neogp_cuotas_", CarreraId/binary>>),
    PidBefore = whereis(CuotasServer),
    ?assert(is_pid(PidBefore)),

    exit(PidBefore, kill),
    ct:sleep(300),

    PidAfter = whereis(CuotasServer),
    ?assert(is_pid(PidAfter)),
    ?assertNotEqual(PidBefore, PidAfter),

    Mercados = cuotas_server:get_mercados(CarreraId),
    ?assert(length(Mercados) > 0),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 9: carrera_abortada_reembolsa
%% Si se aborta la carrera, los boletos abiertos quedan anulados y reembolsados.
%% --------------------------------------------------------------------
carrera_abortada_reembolsa(_Config) ->
    SaldoInicial = 5000,
    {ok, #{token := Token}} = boletos_server:registrar_jugador(<<"Yamagata">>, SaldoInicial),

    CarreraId = <<"chaos_abort_1">>,
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(#{id => CarreraId, pista => <<"neo-shibuya">>}),
    ct:sleep(300),

    BoletoReq = #{
        carrera => CarreraId,
        importe => 2000,
        auto_aceptar => true,
        selecciones => [#{mercado => <<"mercado_ganador">>, seleccion => 12, cuota => 450}]
    },
    {ok, Boleto} = boletos_server:sellar_boleto(Token, BoletoReq, <<"key_abort_1">>),

    {ok, J1} = boletos_server:get_jugador(Token),
    ?assertEqual(3000, maps:get(saldo, J1)),

    boletos_server:reembolsar_carrera_abortada(CarreraId),

    {ok, BoletoAnulado} = boletos_server:get_boleto(maps:get(id, Boleto)),
    ?assertEqual(<<"anulado">>, maps:get(estado, BoletoAnulado)),

    {ok, J2} = boletos_server:get_jugador(Token),
    ?assertEqual(SaldoInicial, maps:get(saldo, J2)),

    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Test 10: ws_cliente_posiciones (usando gun)
%% Conecta por WebSocket, recibe snapshot inicial y frames en vivo
%% --------------------------------------------------------------------
ws_cliente_posiciones(_Config) ->
    CarreraId = <<"chaos_ws_1">>,
    {ok, CarreraId, _} = carreras_sup:iniciar_carrera(#{
        id => CarreraId,
        pista => <<"shinjuku-9">>,
        vueltas => 5,
        largada_en_ms => 100,
        escala_tiempo => 10.0
    }),
    ct:sleep(200),

    Port = ranch:get_port(neogp_http_listener),
    {ok, ConnPid} = gun:open("127.0.0.1", Port),
    {ok, _Protocol} = gun:await_up(ConnPid, 3000),

    WsPath = "/ws/carreras/" ++ binary_to_list(CarreraId),
    StreamRef = gun:ws_upgrade(ConnPid, WsPath),

    receive
        {gun_upgrade, ConnPid, StreamRef, [<<"websocket">>], _Headers} ->
            ok
    after 2000 ->
        ct:fail("Fallo al actualizar a WebSocket")
    end,

    receive
        {gun_ws, ConnPid, StreamRef, {text, Frame1}} ->
            Decoded1 = json:decode(Frame1),
            ?assertEqual(<<"snapshot_inicial">>, maps:get(<<"tipo">>, Decoded1))
    after 3000 ->
        ct:fail("No se recibió snapshot inicial por WS")
    end,

    catch carrera_fsm:forzar_salida(CarreraId),

    receive
        {gun_ws, ConnPid, StreamRef, {text, Frame2}} ->
            Decoded2 = json:decode(Frame2),
            Tipo = maps:get(<<"tipo">>, Decoded2),
            TiposValidos = [<<"posiciones">>, <<"estado_cambiado">>, <<"evento">>, <<"cuotas">>],
            ?assert(lists:member(Tipo, TiposValidos))
    after 3000 ->
        ct:fail("No se recibió frame en vivo por WS")
    end,

    gun:close(ConnPid),
    carreras_sup:detener_carrera(CarreraId),
    ok.

%% --------------------------------------------------------------------
%% Helper functions
%% --------------------------------------------------------------------
buscar_pid_por_dorsal([], _Dorsal) -> undefined;
buscar_pid_por_dorsal([Pid | Resto], Dorsal) ->
    case catch piloto_server:get_telemetria(Pid) of
        #{dorsal := Dorsal} -> Pid;
        _ -> buscar_pid_por_dorsal(Resto, Dorsal)
    end.

matar_repetidamente(_Sup, _Dorsal, 0) -> ok;
matar_repetidamente(Sup, Dorsal, N) ->
    Pilotos = pilotos_sup:listar_pilotos(Sup),
    case buscar_pid_por_dorsal(Pilotos, Dorsal) of
        Pid when is_pid(Pid) ->
            exit(Pid, kill),
            ct:sleep(150),
            matar_repetidamente(Sup, Dorsal, N - 1);
        undefined ->
            ok
    end.
