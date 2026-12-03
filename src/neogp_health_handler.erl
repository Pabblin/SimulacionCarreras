-module(neogp_health_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Resp = #{
        status => <<"ok">>,
        service => <<"neogp">>,
        uptime_s => element(1, erlang:statistics(wall_clock)) div 1000
    },
    Body = json:encode(Resp),
    Req = cowboy_req:reply(200, #{
        <<"content-type">> => <<"application/json">>
    }, Body, Req0),
    {ok, Req, State}.

