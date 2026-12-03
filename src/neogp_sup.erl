-module(neogp_sup).
-behaviour(supervisor).

-export([start_link/0]).
-export([init/1]).

start_link() ->
    supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    %% Inicializar métricas prometheus
    neogp_metrics:init_metrics(),

    %% Inicializar pubsub (pg)
    neogp_pubsub:start_link(),

    Port = case application:get_env(neogp, port) of
        {ok, AppPort} -> AppPort;
        undefined ->
            case os:getenv("PORT") of
                false -> 8080;
                PortStr -> list_to_integer(PortStr)
            end
    end,

    AdminPort = case application:get_env(neogp, admin_port) of
        {ok, APort} -> APort;
        undefined ->
            case os:getenv("ADMIN_PORT") of
                false -> 9100;
                APortStr -> list_to_integer(APortStr)
            end
    end,

    %% Cowboy NUNCA escucha fuera de loopback (Plan Despliegue §9, Backend §4/§13)
    Loopback = {127, 0, 0, 1},

    ServeStatic = case application:get_env(neogp, serve_static) of
        {ok, false} -> false;
        _ -> os:getenv("SERVE_STATIC") =/= "false"
    end,

    RutasPublicas0 = [
        {"/health", neogp_health_handler, []},
        {"/api/catalogo", neogp_api_carreras_handler, []},
        {"/api/carreras", neogp_api_carreras_handler, []},
        {"/api/carreras/:id", neogp_api_carreras_handler, []},
        {"/api/carreras/:id/salida", neogp_api_carreras_handler, []},
        {"/api/carreras/:id/procesos", neogp_api_carreras_handler, []},
        {"/api/carreras/:id/pilotos/:dorsal", neogp_api_carreras_handler, []},
        {"/api/carreras/:id/caos", neogp_api_caos_handler, []},
        {"/api/carreras/:id/eventos", neogp_api_caos_handler, []},
        {"/api/carreras/:id/mercados", neogp_api_bookie_handler, []},
        {"/api/resultados", neogp_api_resultados_handler, []},
        {"/api/resultados/:id", neogp_api_resultados_handler, []},
        {"/api/jugadores", neogp_api_bookie_handler, []},
        {"/api/jugadores/me", neogp_api_bookie_handler, []},
        {"/api/boletos", neogp_api_bookie_handler, []},
        {"/api/boletos/:id", neogp_api_bookie_handler, []},
        {"/ws/carreras/:id", neogp_ws_handler, []}
    ],
    %% En producción Nginx sirve el frontend; Cowboy no sirve estáticos (§13)
    RutasPublicas = case ServeStatic of
        true -> RutasPublicas0 ++ [{"/[...]", neogp_spa_handler, []}];
        false -> RutasPublicas0
    end,

    RutasAdmin = [
        {"/metrics", neogp_metrics_handler, []},
        {"/diag/top", neogp_diag_handler, []}
    ],

    Dispatch = cowboy_router:compile([{'_', RutasPublicas}]),
    AdminDispatch = cowboy_router:compile([{'_', RutasAdmin}]),

    CowboyChild = ranch:child_spec(
        neogp_http_listener,
        ranch_tcp,
        #{socket_opts => [{ip, Loopback}, {port, Port}]},
        cowboy_clear,
        #{env => #{dispatch => Dispatch}}
    ),
    AdminChild = ranch:child_spec(
        neogp_admin_listener,
        ranch_tcp,
        #{socket_opts => [{ip, Loopback}, {port, AdminPort}]},
        cowboy_clear,
        #{env => #{dispatch => AdminDispatch}}
    ),

    SupFlags = #{
        strategy => one_for_one,
        intensity => 10,
        period => 10
    },

    Hijos = [
        #{
            id => resultados_store,
            start => {resultados_store, start_link, []},
            restart => permanent,
            shutdown => 3000,
            type => worker,
            modules => [resultados_store]
        },
        #{
            id => boletos_server,
            start => {boletos_server, start_link, []},
            restart => permanent,
            shutdown => 3000,
            type => worker,
            modules => [boletos_server]
        },
        #{
            id => carreras_sup,
            start => {carreras_sup, start_link, []},
            restart => permanent,
            shutdown => infinity,
            type => supervisor,
            modules => [carreras_sup]
        },
        CowboyChild,
        AdminChild
    ],

    {ok, {SupFlags, Hijos}}.
