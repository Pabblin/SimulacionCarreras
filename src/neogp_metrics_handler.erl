-module(neogp_metrics_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Formatted = prometheus_text_format:format(),
    Req = cowboy_req:reply(200, #{
        <<"content-type">> => <<"text/plain; version=0.0.4">>
    }, Formatted, Req0),
    {ok, Req, State}.

