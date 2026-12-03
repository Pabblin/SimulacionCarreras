-module(puntos).

-export([
    puntos_por_posicion/1,
    asignar_puntos/1,
    asignar_puntos/2
]).

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").
-endif.

puntos_por_posicion(1) -> 25;
puntos_por_posicion(2) -> 18;
puntos_por_posicion(3) -> 15;
puntos_por_posicion(4) -> 12;
puntos_por_posicion(5) -> 10;
puntos_por_posicion(6) -> 8;
puntos_por_posicion(7) -> 6;
puntos_por_posicion(8) -> 4;
puntos_por_posicion(9) -> 2;
puntos_por_posicion(10) -> 1;
puntos_por_posicion(_) -> 0.

asignar_puntos(ClasificacionFinal) ->
    asignar_puntos(ClasificacionFinal, undefined).

asignar_puntos(ClasificacionFinal, DorsalVueltaRapida) ->
    lists:map(
        fun(Piloto) ->
            Pos = maps:get(posicion, Piloto, 99),
            Estado = maps:get(estado, Piloto, en_pista),
            Dorsal = maps:get(dorsal, Piloto),
            BasePts = if
                Estado =:= dnf -> 0;
                true -> puntos_por_posicion(Pos)
            end,
            BonusVR = if
                Estado =/= dnf andalso Pos =< 10 andalso Dorsal =:= DorsalVueltaRapida -> 1;
                true -> 0
            end,
            Piloto#{
                puntos => BasePts + BonusVR,
                puntos_base => BasePts,
                puntos_vuelta_rapida => BonusVR
            }
        end,
        ClasificacionFinal
    ).

%% --------------------------------------------------------------------
%% Tests
%% --------------------------------------------------------------------
-ifdef(TEST).

puntos_tabla_test() ->
    ?assertEqual(25, puntos_por_posicion(1)),
    ?assertEqual(18, puntos_por_posicion(2)),
    ?assertEqual(1, puntos_por_posicion(10)),
    ?assertEqual(0, puntos_por_posicion(11)).

asignar_puntos_test() ->
    Pilotos = [
        #{posicion => 1, dorsal => 7, estado => terminado},
        #{posicion => 2, dorsal => 5, estado => terminado},
        #{posicion => 3, dorsal => 12, estado => dnf}
    ],
    ConPuntos = asignar_puntos(Pilotos, 7),
    P1 = lists:nth(1, ConPuntos),
    P2 = lists:nth(2, ConPuntos),
    P3 = lists:nth(3, ConPuntos),
    ?assertEqual(26, maps:get(puntos, P1)), %% 25 + 1
    ?assertEqual(18, maps:get(puntos, P2)),
    ?assertEqual(0, maps:get(puntos, P3)).  %% DNF = 0

-endif.

