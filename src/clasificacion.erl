-module(clasificacion).

-export([
    ordenar/1,
    detectar_adelantamientos/2,
    calcular_gaps/1,
    calcular_posiciones/1
]).

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").
-endif.

%% Ordena la lista de mapas de estado de pilotos
ordenar(Pilotos) ->
    lists:sort(fun comparar_pilotos/2, Pilotos).

comparar_pilotos(A, B) ->
    EstadoA = maps:get(estado, A, en_pista),
    EstadoB = maps:get(estado, B, en_pista),
    PrioridadA = prioridad_estado(EstadoA),
    PrioridadB = prioridad_estado(EstadoB),
    if
        PrioridadA =/= PrioridadB ->
            PrioridadA < PrioridadB;
        EstadoA =:= terminado ->
            maps:get(tiempo_total, A, 0.0) =< maps:get(tiempo_total, B, 0.0);
        EstadoA =:= dnf ->
            %% Quien completó más vueltas antes de DNF queda por delante
            VueltaA = maps:get(vuelta, A, 0),
            VueltaB = maps:get(vuelta, B, 0),
            if
                VueltaA =/= VueltaB -> VueltaA > VueltaB;
                true -> maps:get(distancia, A, 0.0) >= maps:get(distancia, B, 0.0)
            end;
        true ->
            %% en_pista o reiniciando
            VueltaA = maps:get(vuelta, A, 0),
            VueltaB = maps:get(vuelta, B, 0),
            if
                VueltaA =/= VueltaB ->
                    VueltaA > VueltaB;
                true ->
                    maps:get(distancia, A, 0.0) >= maps:get(distancia, B, 0.0)
            end
    end.

prioridad_estado(terminado) -> 1;
prioridad_estado(en_pista) -> 2;
prioridad_estado(reiniciando) -> 2;
prioridad_estado(dnf) -> 3;
prioridad_estado(_) -> 4.

%% Detecta adelantamientos entre dos ordenamientos consecutivos.
%% Solo cuenta swaps entre pilotos activos (en_pista o reiniciando en ambos).
detectar_adelantamientos(PilotosPrevios, PilotosActuales) ->
    %% Extraer solo dorsales activos en ambos
    ActivosPrev = [maps:get(dorsal, P) || P <- PilotosPrevios, es_activo(P)],
    ActivosAct  = [maps:get(dorsal, P) || P <- PilotosActuales, es_activo(P)],
    %% Filtrar para mantener solo los que están presentes en ambos
    Comunes = sets:intersection(sets:from_list(ActivosPrev), sets:from_list(ActivosAct)),
    L1 = [D || D <- ActivosPrev, sets:is_element(D, Comunes)],
    L2 = [D || D <- ActivosAct, sets:is_element(D, Comunes)],
    detectar_swaps(L1, L2).

es_activo(P) ->
    E = maps:get(estado, P, en_pista),
    E =:= en_pista orelse E =:= reiniciando.

detectar_swaps(L1, L2) ->
    %% Un adelantamiento ocurre cuando para un par (A, B),
    %% A estaba detras de B en L1 (pos(A) > pos(B)) y ahora esta por delante (pos(A) < pos(B)).
    Idx1 = maps:from_list(lists:zip(L1, lists:seq(1, length(L1)))),
    Idx2 = maps:from_list(lists:zip(L2, lists:seq(1, length(L2)))),
    [
        #{adelantador => A, adelantado => B}
        || A <- L2, B <- L2, A =/= B,
           maps:get(A, Idx2) < maps:get(B, Idx2),  %% A va antes que B ahora
           maps:get(A, Idx1) > maps:get(B, Idx1)   %% pero A iba despues que B antes
    ].

%% Añade campo 'posicion', 'gap_lider' e 'intervalo'
calcular_posiciones(PilotosOrdenados) ->
    calcular_gaps(PilotosOrdenados).

calcular_gaps([]) -> [];
calcular_gaps([Lider | Resto]) ->
    LiderConPos = Lider#{
        posicion => 1,
        gap_lider => <<"LEADER">>,
        intervalo => <<"LEADER">>
    },
    calcular_gaps_resto(Resto, 2, LiderConPos, [LiderConPos]).

calcular_gaps_resto([], _Pos, _Anterior, Acc) ->
    lists:reverse(Acc);
calcular_gaps_resto([P | Resto], Pos, Anterior, Acc) ->
    GapLider = calcular_diferencia(P, lists:last(Acc)),
    Intervalo = calcular_diferencia(P, Anterior),
    PActualizado = P#{
        posicion => Pos,
        gap_lider => GapLider,
        intervalo => Intervalo
    },
    calcular_gaps_resto(Resto, Pos + 1, PActualizado, [PActualizado | Acc]).

calcular_diferencia(P, Base) ->
    EstadoP = maps:get(estado, P, en_pista),
    if
        EstadoP =:= dnf ->
            <<"DNF">>;
        true ->
            VelBase = max(50.0, maps:get(velocidad, Base, 200.0)),
            DistP = maps:get(distancia_total, P, 0.0),
            DistBase = maps:get(distancia_total, Base, 0.0),
            DeltaM = max(0.0, DistBase - DistP),
            Segundos = DeltaM / (VelBase * (1000.0 / 3600.0)),
            if
                Segundos < 0.05 -> <<"+0.0s">>;
                true ->
                    iolist_to_binary(io_lib:format("+~.2fs", [Segundos]))
            end
    end.

%% --------------------------------------------------------------------
%% Tests
%% --------------------------------------------------------------------
-ifdef(TEST).

ordenar_test() ->
    P1 = #{dorsal => 7, vuelta => 2, distancia => 500.0, estado => en_pista},
    P2 = #{dorsal => 5, vuelta => 2, distancia => 600.0, estado => en_pista},
    P3 = #{dorsal => 12, vuelta => 1, distancia => 2000.0, estado => en_pista},
    P4 = #{dorsal => 3, vuelta => 3, distancia => 10.0, estado => dnf},
    Orden = ordenar([P1, P2, P3, P4]),
    Dorsales = [maps:get(dorsal, P) || P <- Orden],
    ?assertEqual([5, 7, 12, 3], Dorsales).

adelantamiento_test() ->
    Prev = [
        #{dorsal => 7, estado => en_pista},
        #{dorsal => 5, estado => en_pista},
        #{dorsal => 12, estado => en_pista}
    ],
    Act = [
        #{dorsal => 5, estado => en_pista},
        #{dorsal => 7, estado => en_pista},
        #{dorsal => 12, estado => en_pista}
    ],
    Swaps = detectar_adelantamientos(Prev, Act),
    ?assertEqual([#{adelantador => 5, adelantado => 7}], Swaps).

no_adelantamiento_en_dnf_test() ->
    Prev = [
        #{dorsal => 7, estado => en_pista},
        #{dorsal => 5, estado => en_pista}
    ],
    Act = [
        #{dorsal => 5, estado => en_pista},
        #{dorsal => 7, estado => dnf}
    ],
    Swaps = detectar_adelantamientos(Prev, Act),
    ?assertEqual([], Swaps).

-endif.

