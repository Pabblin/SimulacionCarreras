-module(neogp_api_caos_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Method = cowboy_req:method(Req0),
    Path = cowboy_req:path(Req0),
    Id = cowboy_req:binding(id, Req0),

    Req = case Method of
        <<"OPTIONS">> ->
            reply_cors(204, #{}, <<>>, Req0);
        <<"POST">> ->
            case chaos_deshabilitado() of
                true ->
                    reply_error(403, <<"Modo caos deshabilitado en este entorno">>, Req0);
                false ->
                    case verificar_token_admin(Req0) of
                        ok ->
                            ejecutar_caos(Path, Id, Req0);
                        {error, no_autorizado} ->
                            reply_error(401, <<"Token de admin inválido o ausente">>, Req0)
                    end
            end;
        _ ->
            reply_error(405, <<"Método no permitido">>, Req0)
    end,
    {ok, Req, State}.

%% El modo caos se desactiva en producción con CHAOS_ENABLED=false (§14 despliegue)
chaos_deshabilitado() ->
    case application:get_env(neogp, chaos_enabled) of
        {ok, false} -> true;
        {ok, "false"} -> true;
        {ok, _} -> false;
        undefined -> os:getenv("CHAOS_ENABLED") =:= "false"
    end.

verificar_token_admin(Req) ->
    AdminToken = case application:get_env(neogp, admin_token) of
        {ok, T} when is_binary(T) -> T;
        {ok, T} when is_list(T) -> list_to_binary(T);
        _ -> <<"cyberpunk2026">>
    end,
    case cowboy_req:header(<<"authorization">>, Req) of
        <<"Bearer ", Token/binary>> ->
            if Token =:= AdminToken -> ok; true -> {error, no_autorizado} end;
        _ ->
            {error, no_autorizado}
    end.

ejecutar_caos(Path, Id, Req0) ->
    {ok, Body, Req1} = cowboy_req:read_body(Req0),
    case catch json:decode(Body) of
        Decoded when is_map(Decoded) ->
            case binary:match(Path, <<"/eventos">>) of
                nomatch ->
                    %% Inyector de procesos (caos)
                    ejecutar_kill(Id, Decoded, Req1);
                _ ->
                    %% Inyector de eventos de pista
                    eventos_server:inyectar_evento(Id, Decoded),
                    reply_json(200, #{status => <<"evento_inyectado">>, evento => Decoded}, Req1)
            end;
        _ ->
            reply_error(400, <<"JSON malformado">>, Req1)
    end.

ejecutar_kill(Id, Body, Req) ->
    Accion = maps:get(<<"accion">>, Body, <<"">>),
    case Accion of
        <<"kill_piloto">> ->
            Dorsal = maps:get(<<"dorsal">>, Body, 0),
            SupName = binary_to_atom(<<"neogp_pilotos_sup_", Id/binary>>),
            case whereis(SupName) of
                SupPid when is_pid(SupPid) ->
                    Pilotos = pilotos_sup:listar_pilotos(SupPid),
                    TargetPid = buscar_pid_piloto(Pilotos, Dorsal),
                    case TargetPid of
                        Pid when is_pid(Pid) ->
                            exit(Pid, kill),
                            reply_json(200, #{accion => Accion, dorsal => Dorsal, killed_pid => list_to_binary(pid_to_list(Pid))}, Req);
                        undefined ->
                            reply_error(404, <<"Proceso de piloto no encontrado">>, Req)
                    end;
                _ ->
                    reply_error(404, <<"Supervisor de pilotos no encontrado">>, Req)
            end;

        <<"kill_fsm">> ->
            FsmName = binary_to_atom(<<"neogp_fsm_", Id/binary>>),
            matar_proceso_registrado(FsmName, Accion, Req);

        <<"kill_pista">> ->
            PistaName = binary_to_atom(<<"neogp_pista_", Id/binary>>),
            matar_proceso_registrado(PistaName, Accion, Req);

        <<"kill_eventos">> ->
            EvtName = binary_to_atom(<<"neogp_eventos_", Id/binary>>),
            matar_proceso_registrado(EvtName, Accion, Req);

        <<"kill_cuotas">> ->
            CuotasName = binary_to_atom(<<"neogp_cuotas_", Id/binary>>),
            matar_proceso_registrado(CuotasName, Accion, Req);

        _ ->
            reply_error(400, <<"Acción de caos desconocida">>, Req)
    end.

matar_proceso_registrado(Name, Accion, Req) ->
    case whereis(Name) of
        Pid when is_pid(Pid) ->
            exit(Pid, kill),
            reply_json(200, #{accion => Accion, killed_pid => list_to_binary(pid_to_list(Pid))}, Req);
        _ ->
            reply_error(404, <<"Proceso no encontrado">>, Req)
    end.

buscar_pid_piloto([], _Dorsal) -> undefined;
buscar_pid_piloto([Pid | Resto], Dorsal) ->
    case catch piloto_server:get_telemetria(Pid) of
        #{dorsal := Dorsal} -> Pid;
        _ -> buscar_pid_piloto(Resto, Dorsal)
    end.

reply_json(StatusCode, Data, Req) ->
    Encoded = iolist_to_binary(json:encode(Data)),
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
        <<"access-control-allow-methods">> => <<"POST, OPTIONS">>,
        <<"access-control-allow-headers">> => <<"authorization, content-type">>
    }, Headers0),
    cowboy_req:reply(StatusCode, Headers, Body, Req).

