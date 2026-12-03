-module(neogp_diag_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Qs = cowboy_req:parse_qs(Req0),
    ByType = case lists:keyfind(<<"by">>, 1, Qs) of
        {_, <<"reductions">>} -> reductions;
        _ -> memory
    end,
    TopProcs = recon:proc_count(ByType, 10),
    Formatted = lists:map(
        fun({Pid, Val, [Name | _]}) ->
            #{
                pid => list_to_binary(pid_to_list(Pid)),
                valor => Val,
                nombre => format_name(Name)
            };
           ({Pid, Val, []}) ->
            #{
                pid => list_to_binary(pid_to_list(Pid)),
                valor => Val,
                nombre => <<"unregistered">>
            }
        end,
        TopProcs
    ),
    Body = json:encode(#{criterio => atom_to_binary(ByType), procs => Formatted}),
    Req = cowboy_req:reply(200, #{
        <<"content-type">> => <<"application/json">>
    }, Body, Req0),
    {ok, Req, State}.

format_name(Atom) when is_atom(Atom) -> atom_to_binary(Atom);
format_name({M, F, A}) ->
    list_to_binary(io_lib:format("~p:~p/~p", [M, F, A]));
format_name(Other) ->
    list_to_binary(io_lib:format("~p", [Other])).

