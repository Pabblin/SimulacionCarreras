-module(carrera_sup).
-behaviour(supervisor).

-export([
    start_link/1
]).

-export([init/1]).

start_link(CarreraArgs) ->
    supervisor:start_link(?MODULE, CarreraArgs).

init(CarreraArgs) ->
    Flags = #{
        strategy => rest_for_one,
        intensity => 3,
        period => 5
    },
    Hijos = [
        #{
            id => pista,
            start => {pista_server, start_link, [CarreraArgs]},
            restart => permanent,
            shutdown => 2000,
            type => worker,
            modules => [pista_server]
        },
        #{
            id => fsm,
            start => {carrera_fsm, start_link, [CarreraArgs]},
            restart => permanent,
            shutdown => 2000,
            type => worker,
            modules => [carrera_fsm]
        },
        #{
            id => pilotos,
            start => {pilotos_sup, start_link, [CarreraArgs]},
            restart => permanent,
            shutdown => infinity,
            type => supervisor,
            modules => [pilotos_sup]
        },
        #{
            id => eventos,
            start => {eventos_server, start_link, [CarreraArgs]},
            restart => permanent,
            shutdown => 2000,
            type => worker,
            modules => [eventos_server]
        },
        #{
            id => cuotas,
            start => {cuotas_server, start_link, [CarreraArgs]},
            restart => permanent,
            shutdown => 2000,
            type => worker,
            modules => [cuotas_server]
        }
    ],
    {ok, {Flags, Hijos}}.

