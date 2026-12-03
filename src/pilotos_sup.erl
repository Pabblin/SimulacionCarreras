-module(pilotos_sup).
-behaviour(supervisor).

-export([
    start_link/1,
    iniciar_piloto/2,
    listar_pilotos/1
]).

-export([init/1]).

start_link(CarreraArgs) ->
    CarreraId = maps:get(id, CarreraArgs),
    ServerName = server_name(CarreraId),
    supervisor:start_link({local, ServerName}, ?MODULE, CarreraArgs).

iniciar_piloto(Sup, PilotoArgs) ->
    supervisor:start_child(Sup, [PilotoArgs]).

listar_pilotos(Sup) ->
    [Pid || {_Id, Pid, _Type, _Modules} <- supervisor:which_children(Sup), is_pid(Pid)].

init(_CarreraArgs) ->
    SupFlags = #{
        strategy => simple_one_for_one,
        intensity => 10,
        period => 5
    },
    ChildSpec = #{
        id => piloto_server,
        start => {piloto_server, start_link, []},
        restart => transient,
        shutdown => 2000,
        type => worker,
        modules => [piloto_server]
    },
    {ok, {SupFlags, [ChildSpec]}}.

server_name(CarreraId) ->
    binary_to_atom(<<"neogp_pilotos_sup_", CarreraId/binary>>).

