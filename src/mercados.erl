-module(mercados).

-export([
    cuotas_iniciales/2,
    recalcular/3,
    evaluar/3,
    anular_seleccion/2,
    calcular_pago/2,
    multiplicar_cuotas/1
]).

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").
-endif.

-define(MARGEN_DEFAULT, 8). %% 8%

%% Genera los mercados iniciales con sus cuotas
cuotas_iniciales(Pilotos, Opciones) ->
    Margen = maps:get(margen, Opciones, ?MARGEN_DEFAULT),
    MercadoGanador = generar_mercado_ganador(Pilotos, Margen),
    MercadoPodio = generar_mercado_podio(Pilotos, Margen),
    MercadoAbandonos = generar_mercado_total_abandonos(Pilotos, Margen),
    MercadosH2H = generar_mercados_h2h(Pilotos, Margen),
    MercadoVueltaRapida = generar_mercado_vr(Pilotos, Margen),

    [
        MercadoGanador,
        MercadoPodio,
        MercadoAbandonos,
        MercadoVueltaRapida
        | MercadosH2H
    ].

recalcular(Mercados, ClasificacionActual, Opciones) ->
    Margen = maps:get(margen, Opciones, ?MARGEN_DEFAULT),
    lists:map(
        fun(Mercado) ->
            recalcular_mercado(Mercado, ClasificacionActual, Margen)
        end,
        Mercados
    ).

recalcular_mercado(#{tipo := <<"ganador">>} = M, Clasif, Margen) ->
    %% Ajustar cuotas en función de la posición actual y vuelta
    Activos = [P || P <- Clasif, maps:get(estado, P, en_pista) =:= en_pista],
    N = length(Activos),
    if
        N =:= 0 ->
            M#{estado => <<"cerrado">>};
        true ->
            Selecciones = maps:get(selecciones, M),
            NuevasSel = lists:map(
                fun(#{seleccion := Dorsal} = Sel) ->
                    case lists:filter(fun(P) -> maps:get(dorsal, P) =:= Dorsal end, Clasif) of
                        [#{estado := dnf}] ->
                            Sel#{cuota => 0, suspendida => true};
                        [#{posicion := Pos}] ->
                            ProbBase = max(0.02, 1.0 / (Pos * 1.5 + 0.5)),
                            Cuota = prob_a_cuota(ProbBase, Margen),
                            Sel#{cuota => Cuota, suspendida => false};
                        _ ->
                            Sel#{cuota => 9999, suspendida => true}
                    end
                end,
                Selecciones
            ),
            M#{selecciones => NuevasSel}
    end;
recalcular_mercado(M, _Clasif, _Margen) ->
    M.

%% Evalúa una selección individual contra el resultado final
%% Retorna: ganada | perdida | anulada
evaluar(#{tipo := <<"ganador">>}, #{seleccion := Dorsal}, Resultado) ->
    case obtener_clasificado(1, Resultado) of
        #{dorsal := Dorsal} -> ganada;
        _ -> perdida
    end;

evaluar(#{tipo := <<"podio">>}, #{seleccion := Dorsal}, Resultado) ->
    Top3 = [dorsal_de(P) || P <- obtener_top_n(3, Resultado)],
    case lists:member(Dorsal, Top3) of
        true -> ganada;
        false -> perdida
    end;

evaluar(#{tipo := <<"total_abandonos">>}, #{seleccion := Sel}, Resultado) ->
    TotalDnfs = contar_dnfs(Resultado),
    EsGanador = case Sel of
        <<"0">> -> TotalDnfs =:= 0;
        <<"1">> -> TotalDnfs =:= 1;
        <<"2+">> -> TotalDnfs >= 2;
        _ -> false
    end,
    if EsGanador -> ganada; true -> perdida end;

evaluar(#{tipo := <<"h2h">>}, #{seleccion := DorsalElegido, rival := DorsalRival}, Resultado) ->
    PA = buscar_piloto_en_resultado(DorsalElegido, Resultado),
    PB = buscar_piloto_en_resultado(DorsalRival, Resultado),
    case {maps:get(estado, PA, undefined), maps:get(estado, PB, undefined)} of
        {dnf, dnf} ->
            %% Si ambos abandonan, se anula
            anulada;
        {dnf, _} ->
            perdida;
        {_, dnf} ->
            ganada;
        _ ->
            PosA = maps:get(posicion, PA, 999),
            PosB = maps:get(posicion, PB, 999),
            if
                PosA < PosB -> ganada;
                PosA > PosB -> perdida;
                true -> anulada
            end
    end;

evaluar(#{tipo := <<"vuelta_rapida">>}, #{seleccion := Dorsal}, Resultado) ->
    MV = case maps:get(mejor_vuelta, Resultado, undefined) of
        undefined -> maps:get(<<"mejor_vuelta">>, Resultado, undefined);
        V -> V
    end,
    case MV of
        #{dorsal := Dorsal} -> ganada;
        #{<<"dorsal">> := Dorsal} -> ganada;
        _ -> perdida
    end;

evaluar(_Mercado, _Seleccion, _Resultado) ->
    anulada.

anular_seleccion(_Boleto, _SeleccionIndex) ->
    %% Anula una selección dentro de una combinada recalculando la cuota
    ok.

%% Multiplica cuotas en enteros (cada cuota está en centésimas, ej: 215 = 2.15)
%% Fórmula: (a * b + 50) div 100
multiplicar_cuotas([]) -> 100;
multiplicar_cuotas([C]) -> C;
multiplicar_cuotas([C1, C2 | Resto]) ->
    Mult = (C1 * C2 + 50) div 100,
    multiplicar_cuotas([Mult | Resto]).

%% Calcula pago en enteros: importe * cuota_total div 100
calcular_pago(Importe, CuotaTotal) ->
    (Importe * CuotaTotal) div 100.

%% --------------------------------------------------------------------
%% Helpers internos
%% --------------------------------------------------------------------
prob_a_cuota(Prob, Margen) when Prob > 0.0 ->
    %% Cuota = max(101, round((1.0 - Margen / 100.0) / Prob * 100))
    Factor = (100 - Margen) / 100.0,
    max(101, round((Factor / Prob) * 100));
prob_a_cuota(_Prob, _Margen) ->
    9999.

generar_mercado_ganador(Pilotos, _Margen) ->
    Selecciones = lists:map(
        fun(P) ->
            Dorsal = maps:get(dorsal, P),
            CuotaBase = maps:get(cuota_base, P, 300),
            #{
                id => list_to_binary(io_lib:format("ganador_~p", [Dorsal])),
                seleccion => Dorsal,
                nombre => maps:get(nombre, P, <<"">>),
                cuota => CuotaBase,
                suspendida => false
            }
        end,
        Pilotos
    ),
    #{
        id => <<"mercado_ganador">>,
        tipo => <<"ganador">>,
        nombre => <<"Ganador de la Carrera">>,
        estado => <<"abierto">>,
        selecciones => Selecciones
    }.

generar_mercado_podio(Pilotos, _Margen) ->
    Selecciones = lists:map(
        fun(P) ->
            Dorsal = maps:get(dorsal, P),
            CuotaGan = maps:get(cuota_base, P, 300),
            CuotaPodio = max(110, (CuotaGan * 45) div 100),
            #{
                id => list_to_binary(io_lib:format("podio_~p", [Dorsal])),
                seleccion => Dorsal,
                nombre => maps:get(nombre, P, <<"">>),
                cuota => CuotaPodio,
                suspendida => false
            }
        end,
        Pilotos
    ),
    #{
        id => <<"mercado_podio">>,
        tipo => <<"podio">>,
        nombre => <<"Llegada en Podio (Top 3)">>,
        estado => <<"abierto">>,
        selecciones => Selecciones
    }.

generar_mercado_total_abandonos(_Pilotos, _Margen) ->
    #{
        id => <<"mercado_abandonos">>,
        tipo => <<"total_abandonos">>,
        nombre => <<"Total de Abandonos (DNF)">>,
        estado => <<"abierto">>,
        selecciones => [
            #{id => <<"dnf_0">>, seleccion => <<"0">>, nombre => <<"Sin abandonos (0)">>, cuota => 250, suspendida => false},
            #{id => <<"dnf_1">>, seleccion => <<"1">>, nombre => <<"Exactamente 1">>, cuota => 210, suspendida => false},
            #{id => <<"dnf_2plus">>, seleccion => <<"2+">>, nombre => <<"2 o mas">>, cuota => 280, suspendida => false}
        ]
    }.

generar_mercados_h2h(Pilotos, _Margen) when length(Pilotos) >= 2 ->
    P1 = lists:nth(1, Pilotos),
    P2 = lists:nth(2, Pilotos),
    D1 = maps:get(dorsal, P1),
    D2 = maps:get(dorsal, P2),
    [
        #{
            id => list_to_binary(io_lib:format("h2h_~p_vs_~p", [D1, D2])),
            tipo => <<"h2h">>,
            nombre => iolist_to_binary(io_lib:format("H2H: #~p vs #~p", [D1, D2])),
            estado => <<"abierto">>,
            selecciones => [
                #{id => list_to_binary(io_lib:format("h2h_~p", [D1])), seleccion => D1, rival => D2, nombre => maps:get(nombre, P1), cuota => 185, suspendida => false},
                #{id => list_to_binary(io_lib:format("h2h_~p", [D2])), seleccion => D2, rival => D1, nombre => maps:get(nombre, P2), cuota => 195, suspendida => false}
            ]
        }
    ];
generar_mercados_h2h(_Pilotos, _Margen) ->
    [].

generar_mercado_vr(Pilotos, _Margen) ->
    Selecciones = lists:map(
        fun(P) ->
            Dorsal = maps:get(dorsal, P),
            #{
                id => list_to_binary(io_lib:format("vr_~p", [Dorsal])),
                seleccion => Dorsal,
                nombre => maps:get(nombre, P, <<"">>),
                cuota => 350,
                suspendida => false
            }
        end,
        Pilotos
    ),
    #{
        id => <<"mercado_vr">>,
        tipo => <<"vuelta_rapida">>,
        nombre => <<"Vuelta Rapida">>,
        estado => <<"abierto">>,
        selecciones => Selecciones
    }.

obtener_clasificado(Pos, Resultado) ->
    Clasif = maps:get(clasificacion, Resultado, maps:get(<<"clasificacion">>, Resultado, [])),
    case lists:filter(fun(P) -> maps:get(posicion, P, maps:get(<<"posicion">>, P, 0)) =:= Pos end, Clasif) of
        [P | _] ->
            #{
                dorsal => maps:get(dorsal, P, maps:get(<<"dorsal">>, P, 0)),
                estado => normalizar_estado(maps:get(estado, P, maps:get(<<"estado">>, P, terminado)))
            };
        [] ->
            #{}
    end.

obtener_top_n(N, Resultado) ->
    Clasif = maps:get(clasificacion, Resultado, maps:get(<<"clasificacion">>, Resultado, [])),
    Sorted = lists:sort(fun(A, B) ->
        maps:get(posicion, A, maps:get(<<"posicion">>, A, 99)) =<
        maps:get(posicion, B, maps:get(<<"posicion">>, B, 99))
    end, Clasif),
    lists:sublist(Sorted, N).

contar_dnfs(Resultado) ->
    Clasif = maps:get(clasificacion, Resultado, maps:get(<<"clasificacion">>, Resultado, [])),
    length([P || P <- Clasif, normalizar_estado(maps:get(estado, P, maps:get(<<"estado">>, P, en_pista))) =:= dnf]).

buscar_piloto_en_resultado(Dorsal, Resultado) ->
    Clasif = maps:get(clasificacion, Resultado, maps:get(<<"clasificacion">>, Resultado, [])),
    case lists:filter(fun(P) -> maps:get(dorsal, P, maps:get(<<"dorsal">>, P, 0)) =:= Dorsal end, Clasif) of
        [P | _] ->
            #{
                dorsal => Dorsal,
                posicion => maps:get(posicion, P, maps:get(<<"posicion">>, P, 999)),
                estado => normalizar_estado(maps:get(estado, P, maps:get(<<"estado">>, P, terminado)))
            };
        [] ->
            #{dorsal => Dorsal, posicion => 999, estado => dnf}
    end.

dorsal_de(P) ->
    maps:get(dorsal, P, maps:get(<<"dorsal">>, P, 0)).

normalizar_estado(<<"dnf">>) -> dnf;
normalizar_estado(dnf) -> dnf;
normalizar_estado(<<"terminado">>) -> terminado;
normalizar_estado(terminado) -> terminado;
normalizar_estado(_) -> en_pista.

%% --------------------------------------------------------------------
%% EUnit Tests
%% --------------------------------------------------------------------
-ifdef(TEST).

multiplicar_cuotas_test() ->
    %% 2.00 * 1.50 = 3.00 => 200 * 150 = 30000 => (30000 + 50) div 100 = 300
    ?assertEqual(300, multiplicar_cuotas([200, 150])),
    %% 2.15 * 1.80 = 3.87 => 215 * 180 = 38700 => 387
    ?assertEqual(387, multiplicar_cuotas([215, 180])).

calcular_pago_test() ->
    %% 1000 N-yen a 2.15 (215) => 2150 N-yen
    ?assertEqual(2150, calcular_pago(1000, 215)).

evaluar_ganador_test() ->
    Res = #{
        clasificacion => [
            #{dorsal => 7, posicion => 1, estado => terminado},
            #{dorsal => 5, posicion => 2, estado => terminado}
        ]
    },
    Mercado = #{tipo => <<"ganador">>},
    ?assertEqual(ganada, evaluar(Mercado, #{seleccion => 7}, Res)),
    ?assertEqual(perdida, evaluar(Mercado, #{seleccion => 5}, Res)).

evaluar_h2h_doble_dnf_test() ->
    Res = #{
        clasificacion => [
            #{dorsal => 7, posicion => 1, estado => dnf},
            #{dorsal => 5, posicion => 2, estado => dnf}
        ]
    },
    Mercado = #{tipo => <<"h2h">>},
    %% Si ambos abandonan, se anula
    ?assertEqual(anulada, evaluar(Mercado, #{seleccion => 7, rival => 5}, Res)).

-endif.
