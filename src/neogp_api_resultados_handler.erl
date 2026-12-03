-module(neogp_api_resultados_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Method = cowboy_req:method(Req0),
    Id = cowboy_req:binding(id, Req0),

    Req = case Method of
        <<"OPTIONS">> ->
            reply_cors(204, #{}, <<>>, Req0);
        <<"GET">> when Id =:= undefined ->
            Resultados = resultados_store:listar(),
            reply_json(200, Resultados, Req0);
        <<"GET">> ->
            case resultados_store:obtener(Id) of
                {ok, Res} ->
                    reply_json(200, Res, Req0);
                {error, no_encontrado} ->
                    reply_error(404, <<"Resultado no encontrado">>, Req0)
            end;
        _ ->
            reply_error(405, <<"Método no permitido">>, Req0)
    end,
    {ok, Req, State}.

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
        <<"access-control-allow-methods">> => <<"GET, OPTIONS">>,
        <<"access-control-allow-headers">> => <<"authorization, content-type">>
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

