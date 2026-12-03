-module(neogp_pubsub).

-export([
    start_link/0,
    unirse/2,
    salir/2,
    broadcast/2,
    broadcast_encoded/2
]).

-define(PG_SCOPE, neogp_pg).

start_link() ->
    pg:start_link(?PG_SCOPE).

unirse(CarreraId, Pid) ->
    pg:join(?PG_SCOPE, group_name(CarreraId), Pid).

salir(CarreraId, Pid) ->
    pg:leave(?PG_SCOPE, group_name(CarreraId), Pid).

broadcast(CarreraId, DataMap) ->
    Bin = iolist_to_binary(json:encode(DataMap)),
    broadcast_encoded(CarreraId, Bin).

broadcast_encoded(CarreraId, EncodedJson) ->
    Group = group_name(CarreraId),
    Members = pg:get_members(?PG_SCOPE, Group),
    lists:foreach(
        fun(Pid) ->
            case process_info(Pid, message_queue_len) of
                {message_queue_len, QLen} when QLen > 100 ->
                    %% Descartar frame para evitar acumulación de memoria en clientes lentos
                    catch neogp_metrics:inc_ws_descartados();
                _ ->
                    Pid ! {ws_broadcast, EncodedJson}
            end
        end,
        Members
    ).

group_name(CarreraId) ->
    <<"carrera:", CarreraId/binary>>.

