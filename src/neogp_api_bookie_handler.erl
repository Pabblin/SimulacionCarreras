-module(neogp_api_bookie_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Method = cowboy_req:method(Req0),
    Path = cowboy_req:path(Req0),
    Id = cowboy_req:binding(id, Req0),

    Req = handle_route(Method, Path, Id, Req0),
    {ok, Req, State}.

handle_route(<<"OPTIONS">>, _Path, _Id, Req) ->
    reply_cors(204, #{}, <<>>, Req);

handle_route(<<"POST">>, <<"/api/jugadores">>, _Id, Req0) ->
    {ok, Body, Req1} = cowboy_req:read_body(Req0),
    case catch json:decode(Body) of
        Decoded when is_map(Decoded) ->
            Nombre = maps:get(<<"nombre">>, Decoded, <<"Apostador Anónimo">>),
            SaldoInicial = maps:get(<<"saldo_inicial">>, Decoded, 10000),
            case boletos_server:registrar_jugador(Nombre, SaldoInicial) of
                {ok, Jugador} ->
                    reply_json(201, Jugador, Req1);
                {error, Reason} ->
                    reply_error(500, list_to_binary(io_lib:format("~p", [Reason])), Req1)
            end;
        _ ->
            reply_error(400, <<"JSON malformado">>, Req1)
    end;

handle_route(<<"GET">>, <<"/api/jugadores/me">>, _Id, Req) ->
    case extraer_token(Req) of
        {ok, Token} ->
            case boletos_server:get_jugador(Token) of
                {ok, Jugador} ->
                    reply_json(200, Jugador, Req);
                {error, no_encontrado} ->
                    reply_error(401, <<"Token de jugador no válido">>, Req)
            end;
        error ->
            reply_error(401, <<"Falta cabecera Authorization: Bearer <token>">>, Req)
    end;

handle_route(<<"GET">>, _Path, Id, Req) when Id =/= undefined andalso is_binary(Id) ->
    %% GET /api/carreras/:id/mercados o GET /api/boletos/:id
    Path = cowboy_req:path(Req),
    case binary:match(Path, <<"/mercados">>) of
        {_, _} ->
            case catch cuotas_server:get_mercados(Id) of
                Mercados when is_list(Mercados) ->
                    reply_json(200, #{carrera_id => Id, mercados => Mercados}, Req);
                _ ->
                    reply_error(404, <<"Carrera o mercados no encontrados">>, Req)
            end;
        nomatch ->
            %% GET /api/boletos/:id
            case boletos_server:get_boleto(Id) of
                {ok, Boleto} ->
                    reply_json(200, Boleto, Req);
                {error, no_encontrado} ->
                    reply_error(404, <<"Boleto no encontrado">>, Req)
            end
    end;

handle_route(<<"POST">>, <<"/api/boletos">>, _Id, Req0) ->
    case extraer_token(Req0) of
        {ok, Token} ->
            IdempotencyKey = cowboy_req:header(<<"idempotency-key">>, Req0),
            {ok, Body, Req1} = cowboy_req:read_body(Req0),
            case catch json:decode(Body) of
                Decoded when is_map(Decoded) ->
                    case boletos_server:sellar_boleto(Token, Decoded, IdempotencyKey) of
                        {ok, Boleto} ->
                            reply_json(201, Boleto, Req1);
                        {error, saldo_insuficiente} ->
                            reply_error(402, <<"Saldo insuficiente">>, Req1);
                        {error, {cuota_cambiada, CuotaActual}} ->
                            Encoded = iolist_to_binary(json:encode(#{
                                error => <<"Cuota cambiada">>,
                                cuota_actual => CuotaActual
                            })),
                            reply_cors(409, #{<<"content-type">> => <<"application/json">>}, Encoded, Req1);
                        {error, {mercado_no_abierto, MercId}} ->
                            reply_error(422, list_to_binary(io_lib:format("Mercado ~s no está abierto", [MercId])), Req1);
                        {error, {seleccion_invalida, SelId}} ->
                            reply_error(422, list_to_binary(io_lib:format("Selección inválida: ~p", [SelId])), Req1);
                        {error, {importe_minimo, Min}} ->
                            reply_error(400, list_to_binary(io_lib:format("El importe mínimo es de ~p N-yen", [Min])), Req1);
                        {error, Reason} ->
                            reply_error(400, list_to_binary(io_lib:format("~p", [Reason])), Req1)
                    end;
                _ ->
                    reply_error(400, <<"JSON malformado">>, Req1)
            end;
        error ->
            reply_error(401, <<"Autenticación requerida con Bearer token">>, Req0)
    end;

handle_route(<<"GET">>, <<"/api/boletos">>, _Id, Req) ->
    case extraer_token(Req) of
        {ok, Token} ->
            case boletos_server:get_jugador(Token) of
                {ok, Jugador} ->
                    JugadorId = maps:get(id, Jugador),
                    Boletos = boletos_server:listar_boletos_jugador(JugadorId),
                    reply_json(200, Boletos, Req);
                {error, no_encontrado} ->
                    reply_error(401, <<"Token de jugador no válido">>, Req)
            end;
        error ->
            reply_error(401, <<"Autenticación requerida">>, Req)
    end;

handle_route(_Method, _Path, _Id, Req) ->
    reply_error(405, <<"Método no permitido">>, Req).

extraer_token(Req) ->
    case cowboy_req:header(<<"authorization">>, Req) of
        <<"Bearer ", Token/binary>> ->
            {ok, string:trim(Token)};
        _ ->
            error
    end.

reply_json(StatusCode, Data, Req) ->
    Encoded = iolist_to_binary(json:encode(sanitizar(Data))),
    reply_cors(StatusCode, #{<<"content-type">> => <<"application/json">>}, Encoded, Req).

reply_error(StatusCode, Msg, Req) ->
    Safe = utf8_bin(Msg),
    Encoded = iolist_to_binary(json:encode(#{
        error => Safe, codigo => StatusCode, mensaje => Safe, detalle => Safe
    })),
    reply_cors(StatusCode, #{<<"content-type">> => <<"application/json">>}, Encoded, Req).

%% Normaliza mensajes a UTF-8: las literales con acentos pueden llegar como
%% bytes Latin-1 y json:encode (OTP 27) rechaza secuencias UTF-8 inválidas.
utf8_bin(B) when is_binary(B) ->
    case unicode:characters_to_binary(B, utf8, utf8) of
        Valid when is_binary(Valid) -> Valid;
        _ -> unicode:characters_to_binary(B, latin1, utf8)
    end;
utf8_bin(L) when is_list(L) ->
    utf8_bin(list_to_binary(L));
utf8_bin(Other) ->
    utf8_bin(list_to_binary(io_lib:format("~p", [Other]))).

reply_cors(StatusCode, Headers0, Body, Req) ->
    Headers = maps:merge(#{
        <<"access-control-allow-origin">> => <<"*">>,
        <<"access-control-allow-methods">> => <<"GET, POST, OPTIONS">>,
        <<"access-control-allow-headers">> => <<"authorization, content-type, idempotency-key">>
    }, Headers0),
    cowboy_req:reply(StatusCode, Headers, Body, Req).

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

