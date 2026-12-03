-module(neogp_api_carreras_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Method = cowboy_req:method(Req0),
    Path = cowboy_req:path(Req0),
    Id = cowboy_req:binding(id, Req0),
    DorsalBin = cowboy_req:binding(dorsal, Req0),

    Req = handle_request(Method, Path, Id, DorsalBin, Req0),
    {ok, Req, State}.

handle_request(<<"OPTIONS">>, _Path, _Id, _Dorsal, Req) ->
    reply_cors(204, #{}, <<>>, Req);

handle_request(<<"GET">>, <<"/api/catalogo">>, _Id, _Dorsal, Req) ->
    Pistas = pista_server:listar_catalogo(),
    Pilotos = cargar_pilotos_catalogo(),
    reply_json(200, #{
        pistas => Pistas,
        pilotos => Pilotos,
        server_time => erlang:system_time(millisecond)
    }, Req);

handle_request(<<"GET">>, <<"/api/carreras">>, undefined, _Dorsal, Req) ->
    Carreras = carreras_sup:listar_carreras(),
    reply_json(200, #{carreras => Carreras, server_time => erlang:system_time(millisecond)}, Req);

handle_request(<<"POST">>, <<"/api/carreras">>, undefined, _Dorsal, Req) ->
    {ok, Body, Req1} = cowboy_req:read_body(Req),
    case catch json:decode(Body) of
        Decoded when is_map(Decoded) ->
            Pista = maps:get(<<"pista">>, Decoded, <<"shinjuku-9">>),
            Vueltas = maps:get(<<"vueltas">>, Decoded, 15),
            Pilotos = maps:get(<<"pilotos">>, Decoded, 5),
            Escala = maps:get(<<"escala_tiempo">>, Decoded, 7.2),
            LargadaMs = maps:get(<<"largada_en_ms">>, Decoded, 3000),
            %% inicio_automatico=false -> la carrera queda en parrilla (PROGRAMADA)
            %% hasta que el operador/usuario pulse INICIAR (POST /salida).
            AutoStart = case maps:get(<<"inicio_automatico">>, Decoded, maps:get(<<"auto_start">>, Decoded, true)) of
                false -> false;
                <<"false">> -> false;
                0 -> false;
                _ -> true
            end,

            %% Validaciones según el plan
            PistasValidas = [<<"shinjuku-9">>, <<"neo-shibuya">>, <<"minato">>],
            if
                Pilotos < 2 orelse Pilotos > 20 ->
                    reply_error(400, <<"El número de pilotos debe ser entre 2 y 20">>, Req1);
                Vueltas < 1 orelse Vueltas > 100 ->
                    reply_error(400, <<"El número de vueltas debe ser entre 1 y 100">>, Req1);
                true ->
                    case lists:member(Pista, PistasValidas) of
                        false ->
                            reply_error(400, <<"Pista no encontrada en catálogo">>, Req1);
                        true ->
                            %% ID unico y persistente entre reinicios: timestamp(ms) + sufijo.
                            %% erlang:unique_integer renace en 1 tras cada boot del nodo y
                            %% colisionaba con carreras ya liquidadas, haciendo que
                            %% boletos_server:liquidar/2 las omitiera (saldo nunca pagado).
                            IdGen = list_to_binary(io_lib:format("~s~2..0B", [
                                integer_to_list(erlang:system_time(millisecond)),
                                erlang:unique_integer([positive, monotonic]) rem 100
                            ])),
                            CarreraArgs = #{
                                id => IdGen,
                                pista => Pista,
                                vueltas => Vueltas,
                                num_pilotos => Pilotos,
                                escala_tiempo => Escala,
                                largada_en_ms => LargadaMs,
                                inicio_automatico => AutoStart
                            },
                            case carreras_sup:iniciar_carrera(CarreraArgs) of
                                {ok, IdGen, _SupPid} ->
                                    Resp = #{
                                        id => IdGen,
                                        estado => <<"parrilla">>,
                                        pista => Pista,
                                        vueltas => Vueltas,
                                        ws => <<"/ws/carreras/", IdGen/binary>>
                                    },
                                    reply_json(201, Resp, Req1);
                                {error, Reason} ->
                                    reply_error(500, list_to_binary(io_lib:format("~p", [Reason])), Req1)
                            end
                    end
            end;
        _ ->
            reply_error(400, <<"JSON malformado">>, Req1)
    end;

handle_request(<<"POST">>, _Path, Id, undefined, Req) when Id =/= undefined ->
    %% POST /api/carreras/:id/salida
    case catch carrera_fsm:forzar_salida(Id) of
        ok ->
            reply_json(200, #{id => Id, salida => <<"iniciada">>}, Req);
        {error, ya_iniciada} ->
            reply_error(409, <<"La carrera ya ha salido">>, Req);
        _ ->
            reply_error(404, <<"Carrera no encontrada">>, Req)
    end;

handle_request(<<"GET">>, _Path, Id, undefined, Req) when Id =/= undefined ->
    Path = cowboy_req:path(Req),
    case binary:match(Path, <<"/procesos">>) of
        {_, _} ->
            %% GET /api/carreras/:id/procesos
            FsmPid = whereis(binary_to_atom(<<"neogp_fsm_", Id/binary>>)),
            PistaPid = whereis(binary_to_atom(<<"neogp_pista_", Id/binary>>)),
            EventosPid = whereis(binary_to_atom(<<"neogp_eventos_", Id/binary>>)),
            CuotasPid = whereis(binary_to_atom(<<"neogp_cuotas_", Id/binary>>)),
            SupPilotos = whereis(binary_to_atom(<<"neogp_pilotos_sup_", Id/binary>>)),
            PilotoPids = if
                is_pid(SupPilotos) ->
                    [
                        #{
                            pid => list_to_binary(pid_to_list(P)),
                            dorsal => maps:get(dorsal, piloto_server:get_telemetria(P), 0),
                            estado => maps:get(estado, piloto_server:get_telemetria(P), en_pista),
                            reinicios => maps:get(reinicios, piloto_server:get_telemetria(P), 0)
                        }
                        || P <- pilotos_sup:listar_pilotos(SupPilotos)
                    ];
                true -> []
            end,
            Procesos = #{
                carrera_id => Id,
                estrategia => <<"rest_for_one">>,
                max_restarts => <<"3/5s">>,
                pista => format_pid(PistaPid),
                fsm => format_pid(FsmPid),
                eventos => format_pid(EventosPid),
                cuotas => format_pid(CuotasPid),
                pilotos_supervisor => format_pid(SupPilotos),
                pilotos => PilotoPids,
                server_time => erlang:system_time(millisecond)
            },
            reply_json(200, Procesos, Req);
        nomatch ->
            %% GET /api/carreras/:id
            case catch carrera_fsm:get_estado(Id) of
                Info when is_map(Info) ->
                    reply_json(200, Info#{server_time => erlang:system_time(millisecond)}, Req);
                _ ->
                    reply_error(404, <<"Carrera no encontrada">>, Req)
            end
    end;

handle_request(<<"GET">>, _Path, Id, DorsalBin, Req) when Id =/= undefined andalso DorsalBin =/= undefined ->
    %% GET /api/carreras/:id/pilotos/:dorsal
    case catch binary_to_integer(DorsalBin) of
        Dorsal when is_integer(Dorsal) ->
            TabName = binary_to_atom(<<"neogp_tab_", Id/binary>>),
            case catch ets:lookup(TabName, {piloto, Dorsal}) of
                [{_, Telemetria}] ->
                    reply_json(200, Telemetria, Req);
                _ ->
                    reply_error(404, <<"Piloto no encontrado en carrera">>, Req)
            end;
        _ ->
            reply_error(400, <<"Dorsal inválido">>, Req)
    end;

handle_request(_Method, _Path, _Id, _Dorsal, Req) ->
    reply_error(405, <<"Método no permitido">>, Req).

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

sanitizar(List) when is_list(List) ->
    [sanitizar(X) || X <- List];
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

format_pid(Pid) when is_pid(Pid) -> list_to_binary(pid_to_list(Pid));
format_pid(_) -> null.

cargar_pilotos_catalogo() ->
    PrivDir = code:priv_dir(neogp),
    File = filename:join(PrivDir, "pilotos.eterm"),
    case file:consult(File) of
        {ok, [Pilotos]} -> Pilotos;
        {ok, Pilotos} -> Pilotos;
        {error, _} -> []
    end.
