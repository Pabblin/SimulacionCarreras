-module(neogp_spa_handler).
-behaviour(cowboy_handler).

-export([init/2]).

init(Req0, State) ->
    Path = cowboy_req:path(Req0),
    PrivDir = case code:priv_dir(neogp) of
        {error, _} -> "priv/static";
        P -> filename:join(P, "static")
    end,

    %% Quitar prefijo "/" para buscar archivo relativo
    RelativePath = case Path of
        <<"/", Rest/binary>> -> binary_to_list(Rest);
        _ -> binary_to_list(Path)
    end,

    FilePath = filename:join(PrivDir, RelativePath),
    TargetFile = case filelib:is_regular(FilePath) of
        true -> FilePath;
        false -> filename:join(PrivDir, "index.html")
    end,

    Req = case filelib:is_regular(TargetFile) of
        true ->
            FileName = filename:basename(TargetFile),
            Mime = cow_mimetypes:all(iolist_to_binary(FileName)),
            Base = case Mime of
                {Type, SubType, _} -> <<Type/binary, "/", SubType/binary>>;
                _ -> <<"application/octet-stream">>
            end,
            ContentType = case needs_charset(Base) of
                true -> <<Base/binary, "; charset=utf-8">>;
                false -> Base
            end,
            {ok, Content} = file:read_file(TargetFile),
            cowboy_req:reply(200, #{
                <<"content-type">> => ContentType
            }, Content, Req0);
        false ->
            cowboy_req:reply(404, #{
                <<"content-type">> => <<"text/plain">>
            }, <<"Not found">>, Req0)
    end,
    {ok, Req, State}.

needs_charset(<<"text/", _/binary>>) -> true;
needs_charset(<<"application/javascript">>) -> true;
needs_charset(<<"application/json">>) -> true;
needs_charset(<<"application/xml">>) -> true;
needs_charset(_) -> false.

