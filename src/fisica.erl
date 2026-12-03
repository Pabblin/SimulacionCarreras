-module(fisica).

-export([
    init_piloto/2,
    actualizar/3,
    evaluar_dnf/2
]).

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").
-endif.

-define(TEMP_OPTIMA_MIN, 75.0).
-define(TEMP_OPTIMA_MAX, 90.0).

init_piloto(Dorsal, Config) ->
    #{
        dorsal => Dorsal,
        nombre => maps:get(nombre, Config, <<"Piloto ", (integer_to_binary(Dorsal))/binary>>),
        equipo => maps:get(equipo, Config, <<"Independiente">>),
        moto => maps:get(moto, Config, <<"Standard 500">>),
        vmax => float(maps:get(vmax, Config, 300)),
        aceleracion => float(maps:get(aceleracion, Config, 90)),
        fiabilidad => float(maps:get(fiabilidad, Config, 90)),
        riesgo_dnf => float(maps:get(riesgo_dnf, Config, 15)),
        velocidad => 0.0,
        distancia => 0.0,
        distancia_total => 0.0,
        vuelta => 1,
        desgaste => 0.0,
        temperatura => 65.0,
        estado => en_pista,
        causa_dnf => undefined,
        tiempo_vuelta_actual => 0.0,
        mejor_vuelta => undefined,
        tiempos_vueltas => [],
        tiempo_total => 0.0,
        reinicios => maps:get(reinicios, Config, 0),
        rpm => 3000,
        kers => 100.0,
        frenos_temp => 150.0,
        estres => 10.0,
        %% Ritmo inicial aleatorio: cada carrera sale con
        %% jerarquias distintas desde la largada.
        ritmo => 0.92 + 0.16 * rand:uniform()
    }.

actualizar(Piloto, DtRaw, Contexto) ->
    case maps:get(estado, Piloto) of
        en_pista ->
            actualizar_en_pista(Piloto, DtRaw, Contexto);
        _Otro ->
            Piloto
    end.

actualizar_en_pista(Piloto, DtRaw, Contexto) ->
    Escala = float(maps:get(escala_tiempo, Contexto, 1.0)),
    Dt = (DtRaw / 1000.0) * Escala,

    Vmax = maps:get(vmax, Piloto),
    VelActual = maps:get(velocidad, Piloto),
    TempActual = maps:get(temperatura, Piloto),
    DesgasteActual = maps:get(desgaste, Piloto),
    Acel = maps:get(aceleracion, Piloto),
    KersActual = maps:get(kers, Piloto),

    %% Factores de rendimiento
    FactorDesgaste = factor_desgaste(DesgasteActual),
    FactorTemp = factor_temperatura(TempActual),
    FactorClima = factor_clima(maps:get(clima, Contexto, <<"seco">>)),
    GripPista = maps:get(grip, Contexto, 100) / 100.0,

    %% Ritmo: multiplicador estocastico (paseo aleatorio con reversion a la
    %% media 1.0). Rompe el determinismo de la simulacion: sin esto todos los
    %% pilotos corrian siempre a su Vmax fija y el orden de llegada era
    %% invariable, sin adelantamientos.
    RitmoActual = maps:get(ritmo, Piloto, 1.0),
    RitmoNuevo = clamp_ritmo(
        RitmoActual + (rand:uniform() - 0.5) * 0.035 - 0.006 * (RitmoActual - 1.0)),
    VmaxTeorica = Vmax * GripPista * FactorClima * FactorDesgaste * FactorTemp * RitmoNuevo,
    VmaxEfectiva = case maps:get(bandera, Contexto, verde) of
        amarilla -> min(120.0, VmaxTeorica);
        _ -> VmaxTeorica
    end,

    %% Aceleracion / KERS
    {NuevaVel, NuevoKers} =
        if
            VelActual < VmaxEfectiva ->
                UsaKers = KersActual > 15.0 andalso VelActual > 100.0,
                TasaAcc = (Acel / 100.0) * 45.0 + (if UsaKers -> 15.0; true -> 0.0 end),
                V1 = min(VmaxEfectiva, VelActual + TasaAcc * Dt),
                K1 = if UsaKers -> max(0.0, KersActual - 8.0 * Dt); true -> KersActual end,
                {V1, K1};
            VelActual > VmaxEfectiva ->
                %% Frenado
                TasaFreno = 55.0,
                V1 = max(VmaxEfectiva, VelActual - TasaFreno * Dt),
                K1 = min(100.0, KersActual + 10.0 * Dt),
                {V1, K1};
            true ->
                {VmaxEfectiva, KersActual}
        end,

    %% Distancia
    Vel_m_s = NuevaVel * (1000.0 / 3600.0),
    DeltaDist = Vel_m_s * Dt,
    NuevaDist = maps:get(distancia, Piloto) + DeltaDist,
    NuevaDistTotal = maps:get(distancia_total, Piloto) + DeltaDist,

    %% Temperatura motor
    Carga = NuevaVel / max(1.0, Vmax),
    Calor = Carga * 8.0 * Dt,
    Enfriamiento = (TempActual - 65.0) * 0.08 * Dt,
    NuevaTemp = max(60.0, min(130.0, TempActual + Calor - Enfriamiento)),

    %% Desgaste: acelerado fuertemente si temp > 90°C
    MultTemp = if NuevaTemp > ?TEMP_OPTIMA_MAX -> 2.5; true -> 1.0 end,
    DeltaDesgaste = (DeltaDist / 1000.0) * 0.25 * MultTemp,
    NuevoDesgaste = min(100.0, DesgasteActual + DeltaDesgaste),

    %% Tiempos
    TActual = maps:get(tiempo_vuelta_actual, Piloto) + Dt,
    TTotal = maps:get(tiempo_total, Piloto) + Dt,

    %% RPM y telemetría
    Rpm = round(3500 + (NuevaVel / max(1.0, Vmax)) * 10500),
    FrenosTemp = if
        VelActual > NuevaVel -> min(650.0, maps:get(frenos_temp, Piloto) + 40.0 * Dt);
        true -> max(100.0, maps:get(frenos_temp, Piloto) - 15.0 * Dt)
    end,
    Estres = min(100.0, (NuevoDesgaste * 0.4) + ((NuevaTemp - 60.0) * 0.5) + (NuevaVel / Vmax * 20.0)),

    PilotoActualizado = Piloto#{
        velocidad => NuevaVel,
        distancia => NuevaDist,
        distancia_total => NuevaDistTotal,
        desgaste => NuevoDesgaste,
        temperatura => NuevaTemp,
        tiempo_vuelta_actual => TActual,
        tiempo_total => TTotal,
        kers => NuevoKers,
        rpm => Rpm,
        frenos_temp => FrenosTemp,
        estres => Estres,
        ritmo => RitmoNuevo
    },

    %% DNF probabilista por tick: probabilidad por segundo simulado segun
    %% riesgo_dnf del piloto, gastre acumulado y fiabilidad. Antes la unica
    %% causa era desgaste >= 100 (practicamente inalcanzable), por lo que los
    %% abandonos y el orden final siempre eran identicos.
    Riesgo = maps:get(riesgo_dnf, PilotoActualizado, 15.0),
    Fiab = maps:get(fiabilidad, PilotoActualizado, 90.0),
    ProbFallo = (Riesgo / 100.0) * (Dt / 2200.0)
        * (1.0 + NuevoDesgaste / 50.0) * (200.0 - Fiab) / 110.0,
    PilotoRiesgo = case rand:uniform() < ProbFallo of
        true ->
            PilotoActualizado#{estado => dnf, causa_dnf => mecanico, velocidad => 0.0};
        false ->
            PilotoActualizado
    end,
    evaluar_dnf(PilotoRiesgo, Contexto).

clamp_ritmo(R) -> min(1.20, max(0.84, R)).

factor_desgaste(Desgaste) when Desgaste < 40.0 -> 1.0;
factor_desgaste(Desgaste) when Desgaste < 80.0 -> 1.0 - (Desgaste - 40.0) * 0.005;
factor_desgaste(Desgaste) -> max(0.6, 0.8 - (Desgaste - 80.0) * 0.01).

factor_temperatura(Temp) when Temp < 70.0 -> 0.95;
factor_temperatura(Temp) when Temp =< ?TEMP_OPTIMA_MAX -> 1.0;
factor_temperatura(Temp) -> max(0.7, 1.0 - (Temp - ?TEMP_OPTIMA_MAX) * 0.015).

factor_clima(<<"lluvia">>) -> 0.82;
factor_clima(<<"lluvia_acida">>) -> 0.75;
factor_clima(_) -> 1.0.

evaluar_dnf(Piloto, _Contexto) ->
    Desgaste = maps:get(desgaste, Piloto),
    if
        Desgaste >= 100.0 ->
            Piloto#{
                estado => dnf,
                causa_dnf => mecanico,
                velocidad => 0.0
            };
        true ->
            Piloto
    end.

%% --------------------------------------------------------------------
%% EUnit Tests
%% --------------------------------------------------------------------
-ifdef(TEST).

init_piloto_test() ->
    P = init_piloto(7, #{vmax => 320, aceleracion => 95}),
    ?assertEqual(7, maps:get(dorsal, P)),
    ?assertEqual(0.0, maps:get(velocidad, P)),
    ?assertEqual(en_pista, maps:get(estado, P)).

aceleracion_test() ->
    P0 = init_piloto(7, #{vmax => 300, aceleracion => 100}),
    P1 = actualizar(P0, 1000, #{grip => 100, clima => <<"seco">>, bandera => verde}),
    ?assert(maps:get(velocidad, P1) > 0.0),
    ?assert(maps:get(distancia, P1) > 0.0).

bandera_amarilla_limite_test() ->
    P0 = (init_piloto(7, #{vmax => 300, aceleracion => 100}))#{velocidad => 250.0},
    P1 = actualizar(P0, 2000, #{grip => 100, bandera => amarilla}),
    ?assert(maps:get(velocidad, P1) < 250.0).

desgaste_critico_dnf_test() ->
    P0 = (init_piloto(7, #{vmax => 300}))#{desgaste => 99.99},
    P1 = actualizar(P0, 5000, #{grip => 100, bandera => verde, escala_tiempo => 10.0}),
    ?assertEqual(dnf, maps:get(estado, P1)),
    ?assertEqual(mecanico, maps:get(causa_dnf, P1)).

-endif.

