-module(boletos_server).
-behaviour(gen_server).

-export([
    start_link/0,
    registrar_jugador/2,
    get_jugador/1,
    get_jugador_por_id/1,
    sellar_boleto/3,
    listar_boletos_jugador/1,
    get_boleto/1,
    liquidar/2,
    reembolsar_carrera_abortada/1
]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(TAB_JUGADORES, neogp_jugadores_ets).
-define(TAB_BOLETOS, neogp_boletos_ets).
-define(TAB_IDEMPOTENCIA, neogp_idempotencia_ets).
-define(TAB_LIQUIDADAS, neogp_carreras_liquidadas_ets).

-define(DETS_JUGADORES, neogp_jugadores_dets).
-define(DETS_BOLETOS, neogp_boletos_dets).

-record(state, {
    dets_enabled = false :: boolean(),
    seq_boleto = 1 :: integer()
}).

%% --------------------------------------------------------------------
%% API
%% --------------------------------------------------------------------
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

registrar_jugador(Nombre, SaldoInicial) ->
    gen_server:call(?MODULE, {registrar_jugador, Nombre, SaldoInicial}).

get_jugador(Token) ->
    gen_server:call(?MODULE, {get_jugador, Token}).

get_jugador_por_id(JugadorId) ->
    gen_server:call(?MODULE, {get_jugador_por_id, JugadorId}).

sellar_boleto(Token, BoletoReq, IdempotencyKey) ->
    gen_server:call(?MODULE, {sellar_boleto, Token, BoletoReq, IdempotencyKey}).

listar_boletos_jugador(JugadorId) ->
    gen_server:call(?MODULE, {listar_boletos_jugador, JugadorId}).

get_boleto(BoletoId) ->
    gen_server:call(?MODULE, {get_boleto, BoletoId}).

liquidar(CarreraId, Resultado) ->
    gen_server:call(?MODULE, {liquidar, CarreraId, Resultado}).

reembolsar_carrera_abortada(CarreraId) ->
    gen_server:call(?MODULE, {reembolsar_carrera_abortada, CarreraId}).

%% --------------------------------------------------------------------
%% gen_server callbacks
%% --------------------------------------------------------------------
init([]) ->
    ets:new(?TAB_JUGADORES, [set, public, named_table, {read_concurrency, true}]),
    ets:new(?TAB_BOLETOS, [set, public, named_table, {read_concurrency, true}]),
    ets:new(?TAB_IDEMPOTENCIA, [set, public, named_table, {read_concurrency, true}]),
    ets:new(?TAB_LIQUIDADAS, [set, public, named_table, {read_concurrency, true}]),

    DataDir = case application:get_env(neogp, data_dir) of
        {ok, D} -> D;
        undefined ->
            case code:priv_dir(neogp) of
                {error, _} -> "data";
                P -> filename:join(P, "data")
            end
    end,
    ok = filelib:ensure_dir(filename:join(DataDir, "dummy")),
    DetsJPath = filename:join(DataDir, "jugadores.dets"),
    DetsBPath = filename:join(DataDir, "boletos.dets"),

    DetsOk = case {dets:open_file(?DETS_JUGADORES, [{file, DetsJPath}, {type, set}]),
                   dets:open_file(?DETS_BOLETOS, [{file, DetsBPath}, {type, set}])} of
        {{ok, _}, {ok, _}} ->
            dets:to_ets(?DETS_JUGADORES, ?TAB_JUGADORES),
            dets:to_ets(?DETS_BOLETOS, ?TAB_BOLETOS),
            true;
        _ ->
            false
    end,

    MaxSeq = calcular_max_seq_boletos(),

    %% Reconciliación: revisar si hay carreras finalizadas sin liquidar
    self() ! reconciliar_al_inicio,

    {ok, #state{dets_enabled = DetsOk, seq_boleto = MaxSeq + 1}}.

handle_call({registrar_jugador, Nombre, SaldoInicial0}, _From, State) ->
    SaldoInicial = max(0, SaldoInicial0),
    Token = generate_token(),
    JugadorId = list_to_binary(["JUG-", Token]),
    Jugador = #{
        id => JugadorId,
        nombre => Nombre,
        token => Token,
        saldo => SaldoInicial,
        creado => erlang:system_time(second)
    },
    ets:insert(?TAB_JUGADORES, {Token, Jugador}),
    sync_jugador(State, Token, Jugador),
    {reply, {ok, Jugador}, State};

handle_call({get_jugador, Token}, _From, State) ->
    case ets:lookup(?TAB_JUGADORES, Token) of
        [{Token, Jugador}] ->
            Boletos = buscar_boletos_jugador(maps:get(id, Jugador)),
            Abiertos = [B || B <- Boletos, maps:get(estado, B) =:= <<"abierto">>],
            {reply, {ok, Jugador#{boletos_abiertos => length(Abiertos)}}, State};
        [] ->
            {reply, {error, no_encontrado}, State}
    end;

handle_call({get_jugador_por_id, JugadorId}, _From, State) ->
    case buscar_jugador_por_id(JugadorId) of
        {ok, _Token, Jugador} -> {reply, {ok, Jugador}, State};
        error -> {reply, {error, no_encontrado}, State}
    end;

handle_call({sellar_boleto, Token, BoletoReq, IdempotencyKey}, _From, State) ->
    %% Idempotencia
    case check_idempotencia(IdempotencyKey) of
        {ok, ExistingBoleto} ->
            {reply, {ok, ExistingBoleto}, State};
        none ->
            case do_sellar_boleto(Token, BoletoReq, State) of
                {ok, Boleto, NewState} ->
                    save_idempotencia(IdempotencyKey, Boleto),
                    {reply, {ok, Boleto}, NewState};
                {error, Reason} ->
                    {reply, {error, Reason}, State}
            end
    end;

handle_call({listar_boletos_jugador, JugadorId}, _From, State) ->
    Boletos = buscar_boletos_jugador(JugadorId),
    {reply, Boletos, State};

handle_call({get_boleto, BoletoId}, _From, State) ->
    case ets:lookup(?TAB_BOLETOS, BoletoId) of
        [{BoletoId, Boleto}] -> {reply, {ok, Boleto}, State};
        [] -> {reply, {error, no_encontrado}, State}
    end;

handle_call({liquidar, CarreraId, Resultado}, _From, State) ->
    %% Guarda la fecha_fin del resultado como marca de liquidacion. Si el
    %% resultado que llega es MAS NUEVO que el registrado, se re-liquida:
    %% asi un id de carrera reutilizado tras reinicio del nodo (bug historico
    %% de erlang:unique_integer) nunca deja boletos abiertos sin pagar.
    FechaFin = maps:get(fecha_fin, Resultado,
        maps:get(<<"fecha_fin">>, Resultado, erlang:system_time(second))),
    case ets:lookup(?TAB_LIQUIDADAS, CarreraId) of
        [{CarreraId, TsLiq}] when is_integer(TsLiq), TsLiq >= FechaFin ->
            %% Ya liquidada con un resultado igual o mas reciente: idempotente
            {reply, {ok, ya_liquidada}, State};
        _ ->
            ets:insert(?TAB_LIQUIDADAS, {CarreraId, FechaFin}),
            Boletos = buscar_boletos_carrera(CarreraId),
            lists:foreach(
                fun(Boleto) ->
                    liquidar_boleto_individual(Boleto, Resultado, State)
                end,
                Boletos
            ),
            {reply, ok, State}
    end;

handle_call({reembolsar_carrera_abortada, CarreraId}, _From, State) ->
    Boletos = buscar_boletos_carrera(CarreraId),
    lists:foreach(
        fun(Boleto) ->
            case maps:get(estado, Boleto) of
                <<"abierto">> ->
                    Importe = maps:get(importe, Boleto),
                    JugadorId = maps:get(jugador_id, Boleto),
                    %% Devolver importe al saldo
                    abonar_saldo_jugador(JugadorId, Importe, State),
                    BoletoAnulado = Boleto#{
                        estado => <<"anulado">>,
                        motivo => <<"carrera_abortada">>,
                        liquidado => erlang:system_time(second)
                    },
                    ets:insert(?TAB_BOLETOS, {maps:get(id, Boleto), BoletoAnulado}),
                    sync_boleto(State, maps:get(id, Boleto), BoletoAnulado),
                    catch neogp_metrics:inc_boletos(<<"anulado">>);
                _ ->
                    ok
            end
        end,
        Boletos
    ),
    {reply, ok, State};

handle_call(_Request, _From, State) ->
    {reply, {error, unknown_call}, State}.

handle_cast(_Msg, State) ->
    {noreply, State}.

handle_info(reconciliar_al_inicio, State) ->
    %% Reconciliación: buscar carreras finalizadas en resultados_store
    case catch resultados_store:listar() of
        Lista when is_list(Lista) ->
            lists:foreach(
                fun(#{id := CarreraId}) ->
                    case catch resultados_store:obtener(CarreraId) of
                        {ok, Resultado} ->
                            case ets:lookup(?TAB_LIQUIDADAS, CarreraId) of
                                [] ->
                                    handle_call({liquidar, CarreraId, Resultado}, self(), State);
                                _ ->
                                    ok
                            end;
                        _ -> ok
                    end
                end,
                Lista
            );
        _ -> ok
    end,
    {noreply, State};

handle_info(_Info, State) ->
    {noreply, State}.

terminate(_Reason, State) ->
    case State#state.dets_enabled of
        true ->
            dets:close(?DETS_JUGADORES),
            dets:close(?DETS_BOLETOS);
        false ->
            ok
    end,
    ok.

code_change(_OldVsn, State, _Extra) ->
    {ok, State}.

%% --------------------------------------------------------------------
%% Lógica interna de boletos
%% --------------------------------------------------------------------
do_sellar_boleto(Token, Req, State) ->
    case ets:lookup(?TAB_JUGADORES, Token) of
        [] ->
            {error, jugador_no_encontrado};
        [{Token, Jugador}] ->
            Importe = maps:get(importe, Req, maps:get(<<"importe">>, Req, 0)),
            if
                Importe < 100 ->
                    {error, {importe_minimo, 100}};
                map_get(saldo, Jugador) < Importe ->
                    {error, saldo_insuficiente};
                true ->
                    CarreraId = maps:get(carrera, Req, maps:get(<<"carrera">>, Req, <<>>)),
                    SeleccionesReq = maps:get(selecciones, Req, maps:get(<<"selecciones">>, Req, [])),
                    AutoAceptar = maps:get(auto_aceptar, Req, maps:get(<<"auto_aceptar">>, Req, false)),

                    %% Validar mercado y cuota
                    case validar_selecciones(CarreraId, SeleccionesReq, AutoAceptar) of
                        {ok, SeleccionesValidadas, CuotaTotal} ->
                            %% Descontar saldo
                            NuevoSaldo = maps:get(saldo, Jugador) - Importe,
                            JugadorActualizado = Jugador#{saldo => NuevoSaldo},
                            ets:insert(?TAB_JUGADORES, {Token, JugadorActualizado}),
                            sync_jugador(State, Token, JugadorActualizado),

                            %% Crear boleto
                            Seq = State#state.seq_boleto,
                            BoletoId = iolist_to_binary(io_lib:format("TK-~4..0B", [Seq])),
                            Boleto = #{
                                id => BoletoId,
                                jugador_id => maps:get(id, Jugador),
                                carrera_id => CarreraId,
                                selecciones => SeleccionesValidadas,
                                importe => Importe,
                                cuota_total => CuotaTotal,
                                posible_pago => mercados:calcular_pago(Importe, CuotaTotal),
                                estado => <<"abierto">>,
                                creado => erlang:system_time(second),
                                liquidado => null
                            },
                            ets:insert(?TAB_BOLETOS, {BoletoId, Boleto}),
                            sync_boleto(State, BoletoId, Boleto),

                            catch neogp_metrics:inc_boletos(<<"abierto">>),
                            catch neogp_metrics:inc_apostado(Importe),

                            {ok, Boleto, State#state{seq_boleto = Seq + 1}};
                        {error, Reason} ->
                            {error, Reason}
                    end
            end
    end.

validar_selecciones(CarreraId, SeleccionesReq, AutoAceptar) ->
    case catch cuotas_server:get_mercados(CarreraId) of
        Mercados when is_list(Mercados) ->
            validar_cada_seleccion(SeleccionesReq, Mercados, AutoAceptar, [], []);
        _ ->
            %% Si la carrera no tiene cuotas_server activo
            {error, carrera_invalida}
    end.

validar_cada_seleccion([], _Mercados, _AutoAceptar, AccSel, AccCuotas) ->
    CuotaTotal = mercados:multiplicar_cuotas(AccCuotas),
    {ok, lists:reverse(AccSel), CuotaTotal};
validar_cada_seleccion([S | Resto], Mercados, AutoAceptar, AccSel, AccCuotas) ->
    MercadoId = maps:get(mercado, S, maps:get(<<"mercado">>, S, <<>>)),
    SelId = maps:get(seleccion, S, maps:get(<<"seleccion">>, S, <<>>)),
    CuotaEnviada = maps:get(cuota, S, maps:get(<<"cuota">>, S, 0)),

    case buscar_mercado_y_seleccion(MercadoId, SelId, Mercados) of
        {ok, Mercado, Seleccion} ->
            case maps:get(estado, Mercado) of
                <<"abierto">> ->
                    CuotaActual = maps:get(cuota, Seleccion),
                    %% Comprobar diferencia
                    Diferencia = abs(CuotaActual - CuotaEnviada),
                    if
                        Diferencia > 10 andalso not AutoAceptar ->
                            {error, {cuota_cambiada, CuotaActual}};
                        true ->
                            SelMap = #{
                                mercado_id => MercadoId,
                                tipo_mercado => maps:get(tipo, Mercado),
                                seleccion => maps:get(seleccion, Seleccion),
                                rival => maps:get(rival, Seleccion, undefined),
                                cuota => CuotaActual
                            },
                            validar_cada_seleccion(Resto, Mercados, AutoAceptar, [SelMap | AccSel], [CuotaActual | AccCuotas])
                    end;
                _ ->
                    {error, {mercado_no_abierto, MercadoId}}
            end;
        {error, Reason} ->
            {error, Reason}
    end.

buscar_mercado_y_seleccion(MercadoId, SelId, Mercados) ->
    case lists:filter(fun(M) -> maps:get(id, M) =:= MercadoId end, Mercados) of
        [Mercado | _] ->
            Selecciones = maps:get(selecciones, Mercado, []),
            case lists:filter(fun(S) ->
                maps:get(id, S, <<>>) =:= SelId orelse
                maps:get(seleccion, S, undefined) =:= SelId
            end, Selecciones) of
                [Sel | _] -> {ok, Mercado, Sel};
                [] -> {error, {seleccion_invalida, SelId}}
            end;
        [] ->
            {error, {mercado_invalido, MercadoId}}
    end.

liquidar_boleto_individual(Boleto, Resultado, State) ->
    case maps:get(estado, Boleto) of
        <<"abierto">> ->
            Selecciones = maps:get(selecciones, Boleto),
            ResultadosEvaluados = lists:map(
                fun(Sel) ->
                    %% try/catch defensivo: un resultado mal formado o una
                    %% selección desconocida NUNCA debe tumbar boletos_server
                    %% (único escritor del dinero). Se anula esa selección.
                    try
                        Tipo = maps:get(tipo_mercado, Sel, maps:get(<<"tipo_mercado">>, Sel, undefined)),
                        mercados:evaluar(#{tipo => Tipo}, Sel, Resultado)
                    catch
                        _:_ -> anulada
                    end
                end,
                Selecciones
            ),
            %% Adjuntar el resultado individual a cada selección para que el
            %% frontend pueda pintar la plantilla del boleto en verde (ganada) o
            %% rojo (perdida) y mostrar las cuentas claras por selección.
            SeleccionesFin = [
                Sel#{resultado => Res}
                || {Sel, Res} <- lists:zip(Selecciones, ResultadosEvaluados)
            ],
            BoletoSel = Boleto#{selecciones => SeleccionesFin},

            TienePerdida = lists:member(perdida, ResultadosEvaluados),
            TodasGanadas = lists:all(fun(R) -> R =:= ganada end, ResultadosEvaluados),
            TodasAnuladas = lists:all(fun(R) -> R =:= anulada end, ResultadosEvaluados),

            Importe = maps:get(importe, Boleto),
            JugadorId = maps:get(jugador_id, Boleto),

            BoletoId = maps:get(id, Boleto),
            Now = erlang:system_time(second),

            if
                TienePerdida ->
                    BoletoFin = BoletoSel#{estado => <<"perdido">>, liquidado => Now, pago => 0},
                    ets:insert(?TAB_BOLETOS, {BoletoId, BoletoFin}),
                    sync_boleto(State, BoletoId, BoletoFin),
                    catch neogp_metrics:inc_boletos(<<"perdido">>);
                TodasGanadas ->
                    CuotaTotal = maps:get(cuota_total, Boleto),
                    Pago = mercados:calcular_pago(Importe, CuotaTotal),
                    abonar_saldo_jugador(JugadorId, Pago, State),
                    BoletoFin = BoletoSel#{estado => <<"ganado">>, liquidado => Now, pago => Pago},
                    ets:insert(?TAB_BOLETOS, {BoletoId, BoletoFin}),
                    sync_boleto(State, BoletoId, BoletoFin),
                    catch neogp_metrics:inc_boletos(<<"ganado">>),
                    catch neogp_metrics:inc_pagado(Pago),
                    notificar_pago_ws(maps:get(carrera_id, Boleto), BoletoId, Pago);
                TodasAnuladas ->
                    %% Reembolsar importe íntegro
                    abonar_saldo_jugador(JugadorId, Importe, State),
                    BoletoFin = BoletoSel#{estado => <<"anulado">>, liquidado => Now, pago => Importe},
                    ets:insert(?TAB_BOLETOS, {BoletoId, BoletoFin}),
                    sync_boleto(State, BoletoId, BoletoFin),
                    catch neogp_metrics:inc_boletos(<<"anulado">>);
                true ->
                    %% Caso mixto con anulaciones y aciertos: recalcular cuota con las selecciones ganadas
                    CuotasGanadas = [
                        maps:get(cuota, Sel)
                        || {Sel, Res} <- lists:zip(Selecciones, ResultadosEvaluados), Res =:= ganada
                    ],
                    NuevaCuota = mercados:multiplicar_cuotas(CuotasGanadas),
                    Pago = mercados:calcular_pago(Importe, NuevaCuota),
                    abonar_saldo_jugador(JugadorId, Pago, State),
                    BoletoFin = BoletoSel#{
                        estado => <<"ganado">>,
                        cuota_total => NuevaCuota,
                        liquidado => Now,
                        pago => Pago
                    },
                    ets:insert(?TAB_BOLETOS, {BoletoId, BoletoFin}),
                    sync_boleto(State, BoletoId, BoletoFin),
                    catch neogp_metrics:inc_boletos(<<"ganado">>),
                    catch neogp_metrics:inc_pagado(Pago)
            end;
        _ ->
            ok
    end.

abonar_saldo_jugador(JugadorId, Importe, State) ->
    case buscar_jugador_por_id(JugadorId) of
        {ok, Token, Jugador} ->
            SaldoActual = maps:get(saldo, Jugador, 0),
            JugadorAct = Jugador#{saldo => SaldoActual + Importe},
            ets:insert(?TAB_JUGADORES, {Token, JugadorAct}),
            sync_jugador(State, Token, JugadorAct);
        error ->
            ok
    end.

buscar_jugador_por_id(JugadorId) ->
    List = ets:tab2list(?TAB_JUGADORES),
    case lists:filter(fun({_Token, J}) -> maps:get(id, J, <<>>) =:= JugadorId end, List) of
        [{Token, Jugador} | _] -> {ok, Token, Jugador};
        [] -> error
    end.

notificar_pago_ws(CarreraId, BoletoId, Pago) ->
    neogp_pubsub:broadcast(CarreraId, #{
        tipo => <<"boleto_liquidado">>,
        boleto_id => BoletoId,
        pago => Pago
    }).

buscar_boletos_jugador(JugadorId) ->
    [B || {_Id, B} <- ets:tab2list(?TAB_BOLETOS), maps:get(jugador_id, B, <<>>) =:= JugadorId].

buscar_boletos_carrera(CarreraId) ->
    [B || {_Id, B} <- ets:tab2list(?TAB_BOLETOS), maps:get(carrera_id, B, <<>>) =:= CarreraId].

check_idempotencia(undefined) -> none;
check_idempotencia(<<>>) -> none;
check_idempotencia(Key) ->
    case ets:lookup(?TAB_IDEMPOTENCIA, Key) of
        [{Key, Boleto}] -> {ok, Boleto};
        [] -> none
    end.

save_idempotencia(undefined, _Boleto) -> ok;
save_idempotencia(<<>>, _Boleto) -> ok;
save_idempotencia(Key, Boleto) ->
    ets:insert(?TAB_IDEMPOTENCIA, {Key, Boleto}).

calcular_max_seq_boletos() ->
    Boletos = ets:tab2list(?TAB_BOLETOS),
    lists:foldl(
        fun({_Id, B}, Max) ->
            case maps:get(id, B, <<>>) of
                <<"TK-", Digits/binary>> ->
                    case catch binary_to_integer(Digits) of
                        N when is_integer(N) andalso N > Max -> N;
                        _ -> Max
                    end;
                _ -> Max
            end
        end,
        0,
        Boletos
    ).

generate_token() ->
    Rand = crypto:strong_rand_bytes(16),
    list_to_binary([io_lib:format("~2.16.0b", [B]) || <<B>> <= Rand]).

sync_jugador(#state{dets_enabled = true}, Token, Jugador) ->
    dets:insert(?DETS_JUGADORES, {Token, Jugador}),
    dets:sync(?DETS_JUGADORES);
sync_jugador(_State, _Token, _Jugador) ->
    ok.

sync_boleto(#state{dets_enabled = true}, BoletoId, Boleto) ->
    dets:insert(?DETS_BOLETOS, {BoletoId, Boleto}),
    dets:sync(?DETS_BOLETOS);
sync_boleto(_State, _BoletoId, _Boleto) ->
    ok.
