-module(neogp_metrics).

-export([
    init_metrics/0,
    inc_vueltas/2,
    inc_adelantamientos/1,
    inc_abandonos/1,
    observe_tiempo_vuelta/1,
    inc_carreras_activas/0,
    dec_carreras_activas/0,
    inc_reinicios/1,
    inc_ws_conexiones/0,
    dec_ws_conexiones/0,
    inc_ws_descartados/0,
    observe_tick_duration/1,
    %% Fase 8
    inc_boletos/1,
    inc_apostado/1,
    inc_pagado/1,
    set_mercados_abiertos/1,
    observe_cuotas_recalculo/1
]).

init_metrics() ->
    prometheus_counter:declare([
        {name, neogp_vueltas_total},
        {help, "Total de vueltas completadas por pista y piloto"},
        {labels, [pista, piloto]}
    ]),
    prometheus_counter:declare([
        {name, neogp_adelantamientos_total},
        {help, "Total de adelantamientos en carrera"},
        {labels, [pista]}
    ]),
    prometheus_counter:declare([
        {name, neogp_abandonos_total},
        {help, "Total de abandonos (DNF) por causa"},
        {labels, [causa]}
    ]),
    prometheus_histogram:declare([
        {name, neogp_tiempo_vuelta_seconds},
        {help, "Duración en segundos de vueltas simuladas"},
        {buckets, [10, 20, 30, 45, 60, 75, 90, 120]}
    ]),
    prometheus_gauge:declare([
        {name, neogp_carreras_activas},
        {help, "Número de carreras en ejecución"}
    ]),
    prometheus_counter:declare([
        {name, neogp_reinicios_total},
        {help, "Reinicios de procesos por supervisión"},
        {labels, [proceso]}
    ]),
    prometheus_gauge:declare([
        {name, neogp_ws_conexiones},
        {help, "Conexiones WebSocket activas"}
    ]),
    prometheus_counter:declare([
        {name, neogp_ws_descartados_total},
        {help, "Frames WebSocket descartados por lentitud"}
    ]),
    prometheus_histogram:declare([
        {name, neogp_tick_duracion_seconds},
        {help, "Duración del procesamiento del tick en segundos"},
        {buckets, [0.001, 0.005, 0.010, 0.025, 0.050, 0.100]}
    ]),

    %% Fase 8
    prometheus_counter:declare([
        {name, neogp_boletos_total},
        {help, "Total de boletos creados/liquidados"},
        {labels, [estado]}
    ]),
    prometheus_counter:declare([
        {name, neogp_apostado_total},
        {help, "Total acumulado de N-yen apostados"}
    ]),
    prometheus_counter:declare([
        {name, neogp_pagado_total},
        {help, "Total acumulado de N-yen pagados a jugadores"}
    ]),
    prometheus_gauge:declare([
        {name, neogp_mercados_abiertos},
        {help, "Número de mercados de apuestas abiertos"}
    ]),
    prometheus_histogram:declare([
        {name, neogp_cuotas_recalculo_seconds},
        {help, "Tiempo de recalculo de cuotas de mercados"},
        {buckets, [0.001, 0.005, 0.010, 0.050, 0.100, 0.250]}
    ]),
    ok.

inc_vueltas(Pista, Piloto) ->
    PilotoBin = if is_integer(Piloto) -> integer_to_binary(Piloto); true -> Piloto end,
    prometheus_counter:inc(neogp_vueltas_total, [Pista, PilotoBin]).

inc_adelantamientos(Pista) ->
    prometheus_counter:inc(neogp_adelantamientos_total, [Pista]).

inc_abandonos(Causa) ->
    prometheus_counter:inc(neogp_abandonos_total, [Causa]).

observe_tiempo_vuelta(Seconds) ->
    prometheus_histogram:observe(neogp_tiempo_vuelta_seconds, Seconds).

inc_carreras_activas() ->
    prometheus_gauge:inc(neogp_carreras_activas).

dec_carreras_activas() ->
    prometheus_gauge:dec(neogp_carreras_activas).

inc_reinicios(Proceso) ->
    prometheus_counter:inc(neogp_reinicios_total, [Proceso]).

inc_ws_conexiones() ->
    prometheus_gauge:inc(neogp_ws_conexiones).

dec_ws_conexiones() ->
    prometheus_gauge:dec(neogp_ws_conexiones).

inc_ws_descartados() ->
    prometheus_counter:inc(neogp_ws_descartados_total).

observe_tick_duration(Seconds) ->
    prometheus_histogram:observe(neogp_tick_duracion_seconds, Seconds).

%% Fase 8
inc_boletos(Estado) ->
    prometheus_counter:inc(neogp_boletos_total, [Estado]).

inc_apostado(Importe) ->
    prometheus_counter:inc(neogp_apostado_total, [], Importe).

inc_pagado(Importe) ->
    prometheus_counter:inc(neogp_pagado_total, [], Importe).

set_mercados_abiertos(Count) ->
    prometheus_gauge:set(neogp_mercados_abiertos, Count).

observe_cuotas_recalculo(Seconds) ->
    prometheus_histogram:observe(neogp_cuotas_recalculo_seconds, Seconds).

