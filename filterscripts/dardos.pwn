// ============================================================
//   SISTEMA DE DARDOS | SA-MP
//   Filterscript complementario al billar
// ============================================================

#include <a_samp>
#include <streamer>

#define FILTERSCRIPT

// -------------------------------------------------------
// CONSTANTES
// -------------------------------------------------------
#define MAX_DART_BOARDS     3
#define INVALID_BOARD       -1
#define DARTS_PER_TURN      3
#define THROW_DISTANCE      2.37
#define AIM_SPEED           0.012   // unidades de tablero por tick (50ms) a maxima entrada
#define CHARGE_SPEED        0.06    // velocidad de la barra de carga por tick (0→1 en ~833ms)
#define CHARGE_DRIFT        0.0010  // temblor solo mientras se carga (en reposo = 0)

// Radios calibrados del tablero (valores finales via dardos_cal)
#define BULL_INNER_R        0.024
#define BULL_OUTER_R        0.0434
#define TRIPLE_INNER_R      0.1226
#define TRIPLE_OUTER_R      0.1526
#define DOUBLE_INNER_R      0.2282
#define BOARD_RADIUS        0.2590
#define DART_SURFACE_OFF    0.1099  // distancia punta-tablero

#define MODEL_DARTBOARD     -2001   // tablero_dardos.dff / tablero_dardos.txd
#define MODEL_DART          -2002   // dardo.dff / dardo.txd

// Offset del modelo visual respecto al centro de puntuacion (bd_Z).
// Ajustable en tiempo real con /modelz. Guardar valor final en CreateDartBoard si se quiere persistir.
new Float:g_BoardModelZOffset  = -0.43;   // origen del modelo en la base
new Float:g_BoardCenterOffX   = -0.0070; // desplazamiento horizontal del centro visual
new Float:g_BoardCenterOffZ   = -0.0030; // desplazamiento vertical del centro visual

#define KEY_HORN            262144

#define DART_STATE_IDLE     0
#define DART_STATE_PLAYING  1

// -------------------------------------------------------
// NUMEROS DEL TABLERO (horario desde 12 en punto)
// -------------------------------------------------------
static g_DartSectors[20] = {20,1,18,4,13,6,10,15,2,17,3,19,7,16,8,11,14,9,12,5};

// -------------------------------------------------------
// ESTRUCTURAS
// -------------------------------------------------------
enum E_BOARD
{
    bool:bd_Active,
    bd_State,
    bd_Object,
    Float:bd_X,
    Float:bd_Y,
    Float:bd_Z,
    Float:bd_Angle,
    bd_Player0,
    bd_Player1,
    bd_CurrentTurn,
    bd_Score0,
    bd_Score1,
    bd_DartsLeft,
    bd_StartScore,
    bd_DartObj[3],
    bd_Interior
}

// -------------------------------------------------------
// GLOBALES
// -------------------------------------------------------
new g_Boards[MAX_DART_BOARDS][E_BOARD];
new g_PlayerBoard[MAX_PLAYERS];
new bool:g_Throwing[MAX_PLAYERS];
new g_ThrowTimer[MAX_PLAYERS];
new Float:g_ThrowX[MAX_PLAYERS];
new Float:g_ThrowY[MAX_PLAYERS];
new Float:g_ThrowZ[MAX_PLAYERS];
new Float:g_AimLBX[MAX_PLAYERS];
new Float:g_AimLBZ[MAX_PLAYERS];
new g_AimObj[MAX_PLAYERS];
new bool:g_Charging[MAX_PLAYERS];
new Float:g_ChargeBar[MAX_PLAYERS];
new Float:g_ChargeDir[MAX_PLAYERS];
new Text:g_ChargeTD[MAX_PLAYERS];
new Text:g_ScoreTD[MAX_PLAYERS];
new Text:g_DartsLeftTD[MAX_PLAYERS];
new Text:g_LastHitTD[MAX_PLAYERS];
new bool:g_ViewingHit[MAX_PLAYERS];
new bool:g_TurnEnding[MAX_PLAYERS];
new g_CamTimer[MAX_PLAYERS];
new Float:g_LastDartX[MAX_PLAYERS];
new Float:g_LastDartY[MAX_PLAYERS];
new Float:g_LastDartZ[MAX_PLAYERS];
new g_FlyDart[MAX_PLAYERS];
new bool:g_WinPending[MAX_PLAYERS];
new bool:g_MissDart[MAX_PLAYERS];

// -------------------------------------------------------
// FORWARDS
// -------------------------------------------------------
forward ThrowUpdate(playerid);
forward _DartNextTurn(bd);
forward _DartReset(bd);
forward Float:_DartAtan2(Float:y, Float:x);
forward OnPlayerKeyStateChange(playerid, newkeys, oldkeys);
forward _DartCamReturn(playerid);
forward _DartCamPhase2(playerid);
forward _ApplyCamAim(playerid);

// -------------------------------------------------------
// OnFilterScriptInit
// -------------------------------------------------------
public OnFilterScriptInit()
{
    print(" [Dardos] Filterscript cargado.");

    for(new i = 0; i < MAX_PLAYERS; i++)
    {
        g_PlayerBoard[i]  = INVALID_BOARD;
        g_Throwing[i]     = false;
        g_ThrowTimer[i]   = -1;
        g_AimLBX[i]       = 0.0;
        g_AimLBZ[i]       = 0.0;
        g_AimObj[i]       = -1;
        g_Charging[i]     = false;
        g_ChargeBar[i]    = 0.0;
        g_ChargeDir[i]    = 1.0;
        g_ChargeTD[i]     = Text:INVALID_TEXT_DRAW;
        g_ScoreTD[i]      = Text:INVALID_TEXT_DRAW;
        g_DartsLeftTD[i]  = Text:INVALID_TEXT_DRAW;
        g_LastHitTD[i]    = Text:INVALID_TEXT_DRAW;
        g_ViewingHit[i]   = false;
        g_TurnEnding[i]   = false;
        g_CamTimer[i]     = -1;
        g_FlyDart[i]      = -1;
        g_WinPending[i]   = false;
    }

    for(new i = 0; i < MAX_DART_BOARDS; i++)
    {
        g_Boards[i][bd_Active] = false;
        for(new j = 0; j < 3; j++)
            g_Boards[i][bd_DartObj][j] = -1;
    }

    // Tablero junto al bar del casino exterior (interior 0, mundo por defecto).
    // Agrega mas tableros con CreateDartBoard() si necesitas.
    CreateDartBoard(1477.0979, 1377.18, 11.1999, 0.0, 0, 301);

    print(" [Dardos] Tablero creado.");
    return 1;
}

public OnFilterScriptExit()
{
    for(new i = 0; i < MAX_DART_BOARDS; i++)
        if(g_Boards[i][bd_Active]) DestroyDartBoard(i);
    return 1;
}

public OnPlayerDisconnect(playerid, reason)
{
    if(g_PlayerBoard[playerid] != INVALID_BOARD)
        _LeaveBoard(playerid);
    return 1;
}

// -------------------------------------------------------
// CREAR / DESTRUIR TABLERO
// -------------------------------------------------------
stock CreateDartBoard(Float:x, Float:y, Float:z, Float:angle, interior, startScore)
{
    new id = INVALID_BOARD;
    for(new i = 0; i < MAX_DART_BOARDS; i++)
        if(!g_Boards[i][bd_Active]) { id = i; break; }
    if(id == INVALID_BOARD) return INVALID_BOARD;

    g_Boards[id][bd_Active]     = true;
    g_Boards[id][bd_State]      = DART_STATE_IDLE;
    g_Boards[id][bd_X]          = x;
    g_Boards[id][bd_Y]          = y;
    g_Boards[id][bd_Z]          = z;
    g_Boards[id][bd_Angle]      = angle;
    g_Boards[id][bd_Player0]    = INVALID_PLAYER_ID;
    g_Boards[id][bd_Player1]    = INVALID_PLAYER_ID;
    g_Boards[id][bd_StartScore] = startScore;
    g_Boards[id][bd_Interior]   = interior;
    g_Boards[id][bd_Object]     = CreateDynamicObject(
        MODEL_DARTBOARD, x, y, z + g_BoardModelZOffset, 0.0, 0.0, angle,
        .worldid = -1, .interiorid = interior
    );
    return id;
}

stock DestroyDartBoard(id)
{
    if(!g_Boards[id][bd_Active]) return;
    DestroyDynamicObject(g_Boards[id][bd_Object]);
    _ClearDartsFromBoard(id);
    g_Boards[id][bd_Active] = false;
}

// -------------------------------------------------------
// ENTRAR / SALIR
// -------------------------------------------------------
stock _JoinBoard(playerid, bd, bool:practice)
{
    g_PlayerBoard[playerid] = bd;

    if(practice)
    {
        g_Boards[bd][bd_Player0] = playerid;
        g_Boards[bd][bd_Player1] = playerid;
        _StartDartGame(bd);
        return;
    }

    if(g_Boards[bd][bd_Player0] == INVALID_PLAYER_ID)
    {
        g_Boards[bd][bd_Player0] = playerid;
        new name[24], str[80];
        GetPlayerName(playerid, name, sizeof name);
        format(str, sizeof str, "* %s se unio al tablero de dardos. Esperando rival...", name);
        SendClientMessageToAll(0xFFFF00FF, str);
    }
    else
    {
        g_Boards[bd][bd_Player1] = playerid;
        _StartDartGame(bd);
    }
}

stock _LeaveBoard(playerid)
{
    new bd = g_PlayerBoard[playerid];
    if(bd == INVALID_BOARD) return;

    if(g_Throwing[playerid]) _ExitThrowMode(playerid);
    _HideDartHUD(playerid);

    if(g_Boards[bd][bd_Player0] == playerid)      g_Boards[bd][bd_Player0] = INVALID_PLAYER_ID;
    else if(g_Boards[bd][bd_Player1] == playerid) g_Boards[bd][bd_Player1] = INVALID_PLAYER_ID;

    g_PlayerBoard[playerid] = INVALID_BOARD;

    new p0 = g_Boards[bd][bd_Player0];
    new p1 = g_Boards[bd][bd_Player1];
    new other = INVALID_PLAYER_ID;
    if(p0 != INVALID_PLAYER_ID && p0 != playerid) other = p0;
    else if(p1 != INVALID_PLAYER_ID && p1 != playerid) other = p1;

    if(other != INVALID_PLAYER_ID && IsPlayerConnected(other))
    {
        SendClientMessage(other, 0xFF6600FF, "* Tu rival abandono. Eres el ganador.");
        if(g_Throwing[other]) _ExitThrowMode(other);
        _HideDartHUD(other);
        g_PlayerBoard[other] = INVALID_PLAYER_ID;
        g_Boards[bd][bd_Player0] = INVALID_PLAYER_ID;
        g_Boards[bd][bd_Player1] = INVALID_PLAYER_ID;
    }

    g_Boards[bd][bd_State] = DART_STATE_IDLE;
    _ClearDartsFromBoard(bd);
}

// -------------------------------------------------------
// INICIAR PARTIDA
// -------------------------------------------------------
stock _StartDartGame(bd)
{
    g_Boards[bd][bd_State]       = DART_STATE_PLAYING;
    g_Boards[bd][bd_CurrentTurn] = 0;
    g_Boards[bd][bd_Score0]      = g_Boards[bd][bd_StartScore];
    g_Boards[bd][bd_Score1]      = g_Boards[bd][bd_StartScore];
    g_Boards[bd][bd_DartsLeft]   = DARTS_PER_TURN;
    _ClearDartsFromBoard(bd);

    new p0 = g_Boards[bd][bd_Player0];
    new p1 = g_Boards[bd][bd_Player1];
    new n0[24], n1[24], str[128];
    GetPlayerName(p0, n0, sizeof n0);
    GetPlayerName(p1, n1, sizeof n1);
    format(str, sizeof str, "~r~DARDOS %d~n~~w~%s ~g~VS~w~ %s", g_Boards[bd][bd_StartScore], n0, n1);
    GameTextForPlayer(p0, str, 3000, 3);
    if(p1 != p0) GameTextForPlayer(p1, str, 3000, 3);

    _BeginTurn(bd);
}

// -------------------------------------------------------
// TURNO
// -------------------------------------------------------
stock _BeginTurn(bd)
{
    g_Boards[bd][bd_DartsLeft] = DARTS_PER_TURN;
    _ClearDartsFromBoard(bd);

    new turn   = g_Boards[bd][bd_CurrentTurn];
    new active = (turn == 0) ? g_Boards[bd][bd_Player0] : g_Boards[bd][bd_Player1];
    new other  = (turn == 0) ? g_Boards[bd][bd_Player1] : g_Boards[bd][bd_Player0];

    _UpdateDartHUD(active, bd);
    if(other != INVALID_PLAYER_ID && other != active) _UpdateDartHUD(other, bd);

    if(other != INVALID_PLAYER_ID && other != active)
    {
        new name[24], str[80];
        GetPlayerName(active, name, sizeof name);
        new score = (turn == 0) ? g_Boards[bd][bd_Score0] : g_Boards[bd][bd_Score1];
        format(str, sizeof str, "* Turno de %s (%d pts restantes).", name, score);
        SendClientMessage(other, 0xAAAAAAFF, str);
    }

    SendClientMessage(active, 0x00FF00FF, "* Tu turno! WASD=apuntar | manten ENTER para cargar, suelta para lanzar | H=cancelar.");
    _EnterThrowMode(active, bd);
}

stock _SwitchTurn(bd)
{
    g_Boards[bd][bd_CurrentTurn] = (g_Boards[bd][bd_CurrentTurn] == 0) ? 1 : 0;
    _BeginTurn(bd);
}

// -------------------------------------------------------
// MODO LANZAMIENTO
// -------------------------------------------------------
stock _EnterThrowMode(playerid, bd)
{
    new Float:angle = g_Boards[bd][bd_Angle];
    new Float:nx = floatsin(angle, degrees);
    new Float:ny = floatcos(angle, degrees);

    // Jugador al frente del tablero (lado opuesto a la normal del modelo)
    new Float:px = g_Boards[bd][bd_X] - nx * THROW_DISTANCE;
    new Float:py = g_Boards[bd][bd_Y] - ny * THROW_DISTANCE;
    new Float:pz = g_Boards[bd][bd_Z] - 0.6;

    g_ThrowX[playerid] = px;
    g_ThrowY[playerid] = py;
    g_ThrowZ[playerid] = pz;

    // Cursor empieza en el centro visual del tablero (corregido)
    g_AimLBX[playerid] = g_BoardCenterOffX;
    g_AimLBZ[playerid] = g_BoardCenterOffZ;

    SetPlayerPos(playerid, px, py, pz);
    SetPlayerFacingAngle(playerid, angle);
    TogglePlayerControllable(playerid, 0);

    // Camara fija apuntando al tablero; el jugador usa WASD/flechas para mover el cursor.
    // Camara 0.6u mas cerca al tablero que el jugador
    SetTimerEx("_ApplyCamAim", 50, false, "i", playerid);

    // Indicador visual del cursor (dardo fantasma, solo visible para este jugador)
    if(g_AimObj[playerid] != -1) DestroyPlayerObject(playerid, g_AimObj[playerid]);
    g_AimObj[playerid] = CreatePlayerObject(playerid, MODEL_DART,
        g_Boards[bd][bd_X], g_Boards[bd][bd_Y], g_Boards[bd][bd_Z],
        0.0, 90.0, angle);

    g_Throwing[playerid] = true;

    if(g_ThrowTimer[playerid] != -1) KillTimer(g_ThrowTimer[playerid]);
    g_ThrowTimer[playerid] = SetTimerEx("ThrowUpdate", 50, true, "i", playerid);
}

stock _ExitThrowMode(playerid)
{
    if(g_CamTimer[playerid] != -1)
    {
        KillTimer(g_CamTimer[playerid]);
        g_CamTimer[playerid] = -1;
    }
    g_ViewingHit[playerid] = false;
    g_TurnEnding[playerid] = false;
    if(g_ThrowTimer[playerid] != -1)
    {
        KillTimer(g_ThrowTimer[playerid]);
        g_ThrowTimer[playerid] = -1;
    }
    if(g_AimObj[playerid] != -1)
    {
        DestroyPlayerObject(playerid, g_AimObj[playerid]);
        g_AimObj[playerid] = -1;
    }
    if(g_FlyDart[playerid] != -1)
    {
        DestroyPlayerObject(playerid, g_FlyDart[playerid]);
        g_FlyDart[playerid] = -1;
    }
    g_WinPending[playerid] = false;
    g_MissDart[playerid] = false;
    g_Charging[playerid] = false;
    _HideChargeTD(playerid);
    g_Throwing[playerid] = false;
    ClearAnimations(playerid);
    TogglePlayerControllable(playerid, 1);
    SetCameraBehindPlayer(playerid);
}

// -------------------------------------------------------
// TIMER: mantener posicion y detectar ENTER/H
// -------------------------------------------------------
public ThrowUpdate(playerid)
{
    if(!g_Throwing[playerid]) return;
    new bd = g_PlayerBoard[playerid];
    if(bd == INVALID_BOARD) { _ExitThrowMode(playerid); return; }

    if(g_ViewingHit[playerid]) return; // camara activa: no resetear posicion (cancela animacion)
    SetPlayerPos(playerid, g_ThrowX[playerid], g_ThrowY[playerid], g_ThrowZ[playerid]);

    new _keys, ud, lr;
    GetPlayerKeys(playerid, _keys, ud, lr);

    // Mover cursor de apuntado con WASD / flechas
    g_AimLBX[playerid] += float(lr) * AIM_SPEED / 128.0;
    g_AimLBZ[playerid] -= float(ud) * AIM_SPEED / 128.0;
    // Temblor solo al cargar (en reposo no tiembla)
    if(g_Charging[playerid])
    {
        g_AimLBX[playerid] += (float(random(11)) - 5.0) * CHARGE_DRIFT;
        g_AimLBZ[playerid] += (float(random(11)) - 5.0) * CHARGE_DRIFT;
    }
    // Animar barra de carga
    if(g_Charging[playerid])
    {
        g_ChargeBar[playerid] += g_ChargeDir[playerid] * CHARGE_SPEED;
        if(g_ChargeBar[playerid] >= 1.0) { g_ChargeBar[playerid] = 1.0; g_ChargeDir[playerid] = -1.0; }
        else if(g_ChargeBar[playerid] <= 0.0) { g_ChargeBar[playerid] = 0.0; g_ChargeDir[playerid] = 1.0; }
        _UpdateChargeTD(playerid);
    }
    // Clamp dentro del tablero (desde centro visual)
    new Float:effX = g_AimLBX[playerid] - g_BoardCenterOffX;
    new Float:effZ = g_AimLBZ[playerid] - g_BoardCenterOffZ;
    new Float:aimDist = floatsqroot(effX*effX + effZ*effZ);
    if(aimDist > BOARD_RADIUS)
    {
        new Float:scale = BOARD_RADIUS / aimDist;
        g_AimLBX[playerid] = g_BoardCenterOffX + effX * scale;
        g_AimLBZ[playerid] = g_BoardCenterOffZ + effZ * scale;
    }

    // Mover indicador visual al cursor actual
    if(g_AimObj[playerid] != -1)
    {
        new Float:bAng = g_Boards[bd][bd_Angle];
        new Float:aX = g_Boards[bd][bd_X] + g_AimLBX[playerid] * floatcos(bAng, degrees)
                       - floatsin(bAng, degrees) * DART_SURFACE_OFF;
        new Float:aY = g_Boards[bd][bd_Y] - g_AimLBX[playerid] * floatsin(bAng, degrees)
                       - floatcos(bAng, degrees) * DART_SURFACE_OFF;
        new Float:aZ = g_Boards[bd][bd_Z] + g_AimLBZ[playerid];
        SetPlayerObjectPos(playerid, g_AimObj[playerid], aX, aY, aZ);
    }
}

// Disparo instantaneo al presionar la tecla (sin delay del timer)
public OnPlayerKeyStateChange(playerid, newkeys, oldkeys)
{
    if(!g_Throwing[playerid]) return;
    if(g_ViewingHit[playerid]) return; // no input durante camara lateral
    new bd = g_PlayerBoard[playerid];
    if(bd == INVALID_BOARD) return;

    if((newkeys & KEY_SECONDARY_ATTACK) && !(oldkeys & KEY_SECONDARY_ATTACK))
    {
        // Mantener = inicia carga
        g_Charging[playerid] = true;
        g_ChargeBar[playerid] = 0.0;
        g_ChargeDir[playerid] = 1.0;
        _ShowChargeTD(playerid);
    }
    else if(!(newkeys & KEY_SECONDARY_ATTACK) && (oldkeys & KEY_SECONDARY_ATTACK))
    {
        // Soltar = lanzar con la precision actual de la barra
        if(g_Charging[playerid])
        {
            new Float:prec = g_ChargeBar[playerid];
            g_Charging[playerid] = false;
            _HideChargeTD(playerid);
            _ThrowDart(playerid, bd, prec);
        }
    }
    else if((newkeys & KEY_HORN) && !(oldkeys & KEY_HORN))
    {
        _ExitThrowMode(playerid);
        g_Boards[bd][bd_DartsLeft] = 0;
        SendClientMessage(playerid, 0xFF6600FF, "* Cancelaste el turno. Perdiste los dardos restantes.");
        SetTimerEx("_DartNextTurn", 1200, false, "i", bd);
    }
}

// -------------------------------------------------------
// LANZAR DARDO
// -------------------------------------------------------
stock _ThrowDart(playerid, bd, Float:precision = 1.0)
{
    // Animacion de lanzamiento — se ve desde la camara lateral de fase 1
    ApplyAnimation(playerid, "GRENADE", "WEAPON_throw", 1.8, 0, 1, 1, 1, 0);

    new Float:lbx = g_AimLBX[playerid];
    new Float:lbz = g_AimLBZ[playerid];

    // Scatter inversamente proporcional a la barra (0%=max dispersion, 100%=perfecto)
    new Float:scatter = (1.0 - precision) * 0.08;
    lbx += float(random(201) - 100) * scatter / 100.0;
    lbz += float(random(201) - 100) * scatter / 100.0;

    // Distancia desde el centro visual calibrado
    new Float:eff_lbx = lbx - g_BoardCenterOffX;
    new Float:eff_lbz = lbz - g_BoardCenterOffZ;
    new Float:dist = floatsqroot(eff_lbx*eff_lbx + eff_lbz*eff_lbz);

    // Convertir coords locales del tablero a coords mundo
    new Float:angle = g_Boards[bd][bd_Angle];
    new Float:bX    = g_Boards[bd][bd_X];
    new Float:bY    = g_Boards[bd][bd_Y];
    new Float:bZ    = g_Boards[bd][bd_Z];
    new Float:hitX  = bX + lbx * floatcos(angle, degrees);
    new Float:hitY  = bY - lbx * floatsin(angle, degrees);
    new Float:hitZ  = bZ + lbz;

    if(dist > BOARD_RADIUS) { _RegisterMiss(playerid, bd); return; }

    // Objeto visual del dardo clavado
    new dartIdx = DARTS_PER_TURN - g_Boards[bd][bd_DartsLeft];
    if(dartIdx >= 0 && dartIdx < 3)
    {
        if(g_Boards[bd][bd_DartObj][dartIdx] != -1)
            DestroyDynamicObject(g_Boards[bd][bd_DartObj][dartIdx]);
        // Mismo offset que el dardo fantasma para que coincidan visualmente
        new Float:dX = hitX - floatsin(angle, degrees) * DART_SURFACE_OFF;
        new Float:dY = hitY - floatcos(angle, degrees) * DART_SURFACE_OFF;
        g_Boards[bd][bd_DartObj][dartIdx] = CreateDynamicObject(MODEL_DART, dX, dY, hitZ, 0.0, 90.0, angle);
        Streamer_Update(playerid); // forzar stream inmediato para que aparezca sin que el jugador se mueva
    }

    // Calcular zona y puntos
    new points     = 0;
    new multiplier = 1;
    new number     = 0;

    if(dist < BULL_INNER_R)
    {
        points = 50;
    }
    else if(dist < BULL_OUTER_R)
    {
        points = 25;
    }
    else
    {
        // Angulo desde 12 en punto, sentido horario
        new Float:a = _DartAtan2(eff_lbx, eff_lbz);
        if(a < 0.0) a += 360.0;
        new sector = floatround((a + 9.0) / 18.0, floatround_floor) % 20;
        number = g_DartSectors[sector];

        if(dist >= TRIPLE_INNER_R && dist < TRIPLE_OUTER_R) multiplier = 3;
        else if(dist >= DOUBLE_INNER_R)                     multiplier = 2;

        points = number * multiplier;
    }

    // Aplicar puntaje
    new turn     = g_Boards[bd][bd_CurrentTurn];
    new curScore = (turn == 0) ? g_Boards[bd][bd_Score0] : g_Boards[bd][bd_Score1];
    new newScore = curScore - points;

    // GameText con resultado
    new gtext[64];
    if(points == 50)         format(gtext, sizeof gtext, "~r~BULLSEYE!~n~~g~-50");
    else if(points == 25)    format(gtext, sizeof gtext, "~y~BULL~n~~g~-25");
    else if(multiplier == 3) format(gtext, sizeof gtext, "~y~TRIPLE %d~n~~g~-%d", number, points);
    else if(multiplier == 2) format(gtext, sizeof gtext, "~r~DOBLE %d~n~~g~-%d", number, points);
    else                     format(gtext, sizeof gtext, "%d~n~~g~-%d", number, points);
    GameTextForPlayer(playerid, gtext, 1500, 3);

    // Bust: se pasa del puntaje restante
    if(newScore < 0)
    {
        new msg[80];
        format(msg, sizeof msg, "* BUST! %d - %d = %d. Turno perdido, puntaje sin cambio.", curScore, points, newScore);
        SendClientMessage(playerid, 0xFF4444FF, msg);
        g_Boards[bd][bd_DartsLeft] = 0;
    }
    else
    {
        if(turn == 0) g_Boards[bd][bd_Score0] = newScore;
        else          g_Boards[bd][bd_Score1] = newScore;

        g_Boards[bd][bd_DartsLeft]--;
        _UpdateDartHUD(playerid, bd);
        _UpdateLastHitTD(playerid, points, multiplier);

        if(newScore == 0) g_WinPending[playerid] = true;
    }

    // Camara lateral para ver donde cayo el dardo
    g_TurnEnding[playerid] = (g_Boards[bd][bd_DartsLeft] <= 0 || g_WinPending[playerid]);
    _ShowHitCamera(playerid, bd, hitX, hitY, hitZ);
}

stock _RegisterMiss(playerid, bd)
{
    GameTextForPlayer(playerid, "~r~FALLO!", 1500, 3);
    g_Boards[bd][bd_DartsLeft]--;
    _UpdateDartHUD(playerid, bd);
    g_TurnEnding[playerid] = (g_Boards[bd][bd_DartsLeft] <= 0);
    g_MissDart[playerid] = true;
    // Dardo cae al suelo al pie del tablero
    new Float:floorZ = g_ThrowZ[playerid];
    _ShowHitCamera(playerid, bd,
        g_Boards[bd][bd_X], g_Boards[bd][bd_Y], floorZ);
}

public _DartNextTurn(bd)
{
    if(!g_Boards[bd][bd_Active] || g_Boards[bd][bd_State] != DART_STATE_PLAYING) return;
    _SwitchTurn(bd);
}

// -------------------------------------------------------
// GANAR
// -------------------------------------------------------
stock _HandleWin(bd, winner)
{
    _ExitThrowMode(winner);
    new name[24];
    GetPlayerName(winner, name, sizeof name);
    new str[80];
    format(str, sizeof str, "* !%s gano la partida de dardos!", name);
    SendClientMessageToAll(0x00FF00FF, str);
    GameTextForPlayer(winner, "~g~GANASTE!", 4000, 3);

    new p0 = g_Boards[bd][bd_Player0];
    new p1 = g_Boards[bd][bd_Player1];
    if(p0 != winner && p0 != INVALID_PLAYER_ID) GameTextForPlayer(p0, "~r~PERDISTE!", 4000, 3);
    if(p1 != winner && p1 != p0)               GameTextForPlayer(p1, "~r~PERDISTE!", 4000, 3);

    _HideDartHUD(p0);
    if(p1 != p0) _HideDartHUD(p1);

    SetTimerEx("_DartReset", 5000, false, "i", bd);
}

public _DartReset(bd)
{
    new p0 = g_Boards[bd][bd_Player0];
    new p1 = g_Boards[bd][bd_Player1];
    if(p0 != INVALID_PLAYER_ID)
    {
        if(g_Throwing[p0]) _ExitThrowMode(p0);
        g_PlayerBoard[p0] = INVALID_BOARD;
    }
    if(p1 != INVALID_PLAYER_ID && p1 != p0)
    {
        if(g_Throwing[p1]) _ExitThrowMode(p1);
        g_PlayerBoard[p1] = INVALID_BOARD;
    }
    g_Boards[bd][bd_Player0] = INVALID_PLAYER_ID;
    g_Boards[bd][bd_Player1] = INVALID_PLAYER_ID;
    g_Boards[bd][bd_State]   = DART_STATE_IDLE;
    _ClearDartsFromBoard(bd);
    SendClientMessageToAll(0xFFFF00FF, "* El tablero de dardos esta disponible.");
}

// -------------------------------------------------------
// HUD
// -------------------------------------------------------
stock _UpdateDartHUD(playerid, bd)
{
    new turn      = g_Boards[bd][bd_CurrentTurn];
    new score     = (turn == 0) ? g_Boards[bd][bd_Score0] : g_Boards[bd][bd_Score1];
    new dartsLeft = g_Boards[bd][bd_DartsLeft];

    if(g_ScoreTD[playerid] == Text:INVALID_TEXT_DRAW)
    {
        g_ScoreTD[playerid] = TextDrawCreate(10.0, 168.0, "301");
        TextDrawFont(g_ScoreTD[playerid], 1);
        TextDrawLetterSize(g_ScoreTD[playerid], 0.58, 2.4);
        TextDrawColor(g_ScoreTD[playerid], 0xFFFF00FF);
        TextDrawSetOutline(g_ScoreTD[playerid], 1);
        TextDrawSetProportional(g_ScoreTD[playerid], 1);
    }
    new sstr[8];
    format(sstr, sizeof sstr, "%d", score);
    TextDrawSetString(g_ScoreTD[playerid], sstr);
    TextDrawShowForPlayer(playerid, g_ScoreTD[playerid]);

    if(g_DartsLeftTD[playerid] == Text:INVALID_TEXT_DRAW)
    {
        g_DartsLeftTD[playerid] = TextDrawCreate(10.0, 200.0, "ooo");
        TextDrawFont(g_DartsLeftTD[playerid], 1);
        TextDrawLetterSize(g_DartsLeftTD[playerid], 0.30, 1.2);
        TextDrawColor(g_DartsLeftTD[playerid], 0xFFFFFFFF);
        TextDrawSetOutline(g_DartsLeftTD[playerid], 1);
        TextDrawSetProportional(g_DartsLeftTD[playerid], 1);
    }
    new dstr[4] = "   ";
    for(new i = 0; i < dartsLeft && i < 3; i++) dstr[i] = 'o';
    TextDrawSetString(g_DartsLeftTD[playerid], dstr);
    TextDrawShowForPlayer(playerid, g_DartsLeftTD[playerid]);
}

stock _UpdateLastHitTD(playerid, points, multiplier)
{
    if(g_LastHitTD[playerid] == Text:INVALID_TEXT_DRAW)
    {
        g_LastHitTD[playerid] = TextDrawCreate(10.0, 220.0, "-0");
        TextDrawFont(g_LastHitTD[playerid], 1);
        TextDrawLetterSize(g_LastHitTD[playerid], 0.28, 1.1);
        TextDrawSetOutline(g_LastHitTD[playerid], 1);
        TextDrawSetProportional(g_LastHitTD[playerid], 1);
    }
    new lstr[16];
    if(multiplier > 1) format(lstr, sizeof lstr, "-%d (x%d)", points, multiplier);
    else               format(lstr, sizeof lstr, "-%d", points);

    new col = 0x00FF00FF;
    if(multiplier == 3)                   col = 0xFF8800FF;
    else if(multiplier == 2)              col = 0xFF4444FF;
    else if(points == 50 || points == 25) col = 0xFF0000FF;

    TextDrawColor(g_LastHitTD[playerid], col);
    TextDrawSetString(g_LastHitTD[playerid], lstr);
    TextDrawShowForPlayer(playerid, g_LastHitTD[playerid]);
}

stock _HideDartHUD(playerid)
{
    if(g_ScoreTD[playerid] != Text:INVALID_TEXT_DRAW)
    {
        TextDrawHideForPlayer(playerid, g_ScoreTD[playerid]);
        TextDrawDestroy(g_ScoreTD[playerid]);
        g_ScoreTD[playerid] = Text:INVALID_TEXT_DRAW;
    }
    if(g_DartsLeftTD[playerid] != Text:INVALID_TEXT_DRAW)
    {
        TextDrawHideForPlayer(playerid, g_DartsLeftTD[playerid]);
        TextDrawDestroy(g_DartsLeftTD[playerid]);
        g_DartsLeftTD[playerid] = Text:INVALID_TEXT_DRAW;
    }
    if(g_LastHitTD[playerid] != Text:INVALID_TEXT_DRAW)
    {
        TextDrawHideForPlayer(playerid, g_LastHitTD[playerid]);
        TextDrawDestroy(g_LastHitTD[playerid]);
        g_LastHitTD[playerid] = Text:INVALID_TEXT_DRAW;
    }
}

stock _ShowChargeTD(playerid)
{
    if(g_ChargeTD[playerid] == Text:INVALID_TEXT_DRAW)
    {
        g_ChargeTD[playerid] = TextDrawCreate(245.0, 378.0, "FUERZA:[          ]");
        TextDrawFont(g_ChargeTD[playerid], 2);
        TextDrawLetterSize(g_ChargeTD[playerid], 0.28, 1.1);
        TextDrawSetOutline(g_ChargeTD[playerid], 1);
        TextDrawSetProportional(g_ChargeTD[playerid], 1);
    }
    _UpdateChargeTD(playerid);
}

stock _HideChargeTD(playerid)
{
    if(g_ChargeTD[playerid] != Text:INVALID_TEXT_DRAW)
    {
        TextDrawHideForPlayer(playerid, g_ChargeTD[playerid]);
        TextDrawDestroy(g_ChargeTD[playerid]);
        g_ChargeTD[playerid] = Text:INVALID_TEXT_DRAW;
    }
}

stock _UpdateChargeTD(playerid)
{
    if(g_ChargeTD[playerid] == Text:INVALID_TEXT_DRAW) return;
    new str[24] = "FUERZA:[          ]";
    new filled = floatround(g_ChargeBar[playerid] * 10.0, floatround_floor);
    for(new i = 0; i < filled && i < 10; i++) str[8 + i] = '|';
    TextDrawSetString(g_ChargeTD[playerid], str);
    new color;
    if(g_ChargeBar[playerid] >= 0.7)      color = 0x44FF44FF; // verde = buena precision
    else if(g_ChargeBar[playerid] >= 0.3) color = 0xFFFF00FF; // amarillo
    else                                   color = 0xFF4444FF; // rojo = poca precision
    TextDrawColor(g_ChargeTD[playerid], color);
    TextDrawShowForPlayer(playerid, g_ChargeTD[playerid]);
}

stock _ClearDartsFromBoard(bd)
{
    for(new j = 0; j < 3; j++)
    {
        if(g_Boards[bd][bd_DartObj][j] != -1)
        {
            DestroyDynamicObject(g_Boards[bd][bd_DartObj][j]);
            g_Boards[bd][bd_DartObj][j] = -1;
        }
    }
}

// -------------------------------------------------------
// CAMARA LATERAL POST-TIRO
// -------------------------------------------------------
stock _ShowHitCamera(playerid, bd, Float:hitX, Float:hitY, Float:hitZ)
{
    new Float:bAng = g_Boards[bd][bd_Angle];
    new Float:bnx  = floatsin(bAng, degrees);
    new Float:bny  = floatcos(bAng, degrees);
    // Vector lateral (perpendicular al tablero en XY)
    new Float:sidX =  bny;
    new Float:sidY = -bnx;

    // Posicion real del dardo
    new Float:dartX = hitX - bnx * DART_SURFACE_OFF;
    new Float:dartY = hitY - bny * DART_SURFACE_OFF;

    // Guardar para fase 2
    g_LastDartX[playerid] = dartX;
    g_LastDartY[playerid] = dartY;
    g_LastDartZ[playerid] = hitZ;

    // Ocultar dardo fantasma al lanzar
    if(g_AimObj[playerid] != -1)
    {
        DestroyPlayerObject(playerid, g_AimObj[playerid]);
        g_AimObj[playerid] = -1;
    }

    // Dardo volador: sale desde la mano del jugador y viaja al punto de impacto
    new Float:flyStartX = g_ThrowX[playerid] + bnx * 0.45;
    new Float:flyStartY = g_ThrowY[playerid] + bny * 0.45;
    new Float:flyStartZ = g_ThrowZ[playerid] + 0.85;
    new Float:flyDist = floatsqroot(
        (dartX - flyStartX) * (dartX - flyStartX) +
        (dartY - flyStartY) * (dartY - flyStartY) +
        (hitZ  - flyStartZ) * (hitZ  - flyStartZ));
    new Float:flySpeed = (flyDist > 0.01) ? (flyDist / 0.7) : 1.0; // llega exactamente en 700ms

    if(g_FlyDart[playerid] != -1) DestroyPlayerObject(playerid, g_FlyDart[playerid]);
    g_FlyDart[playerid] = CreatePlayerObject(playerid, MODEL_DART, flyStartX, flyStartY, flyStartZ, 0.0, 90.0, bAng);
    MovePlayerObject(playerid, g_FlyDart[playerid], dartX, dartY, hitZ, flySpeed);

    // FASE 1 (700ms): camara diagonal — alejada del tablero y con toque lateral, mira el dardo de cerca
    new Float:f1StartX = g_ThrowX[playerid] + sidX * 0.9;
    new Float:f1StartY = g_ThrowY[playerid] + sidY * 0.9;
    new Float:f1StartZ = g_ThrowZ[playerid] + 1.1;
    // Final: 0.6u alejada del tablero (hacia el jugador) + 0.25u lateral + 0.22u arriba
    new Float:f1EndX   = dartX - bnx * 0.6 + sidX * 0.25;
    new Float:f1EndY   = dartY - bny * 0.6 + sidY * 0.25;
    new Float:f1EndZ   = hitZ  + 0.22;

    InterpolateCameraPos(playerid, f1StartX, f1StartY, f1StartZ, f1EndX, f1EndY, f1EndZ, 700, CAMERA_MOVE);
    InterpolateCameraLookAt(playerid,
        g_ThrowX[playerid] + bnx * 0.8, g_ThrowY[playerid] + bny * 0.8, g_ThrowZ[playerid] + 0.9,
        dartX, dartY, hitZ,
        700, CAMERA_MOVE);

    g_ViewingHit[playerid] = true;
    if(g_CamTimer[playerid] != -1) KillTimer(g_CamTimer[playerid]);
    // Fase 2 arranca al terminar la fase 1; el retorno total sigue siendo 1200ms
    SetTimerEx("_DartCamPhase2", 700, false, "i", playerid);
    g_CamTimer[playerid] = SetTimerEx("_DartCamReturn", 1700, false, "i", playerid);
}

public _DartCamPhase2(playerid)
{
    if(!g_ViewingHit[playerid]) return;
    new bd = g_PlayerBoard[playerid];
    if(bd == INVALID_BOARD) return;

    new Float:bAng = g_Boards[bd][bd_Angle];
    new Float:bnx  = floatsin(bAng, degrees);
    new Float:bny  = floatcos(bAng, degrees);
    new Float:sidX =  bny;
    new Float:sidY = -bnx;

    new Float:dartX = g_LastDartX[playerid];
    new Float:dartY = g_LastDartY[playerid];
    new Float:hitZ  = g_LastDartZ[playerid];

    // Destruir dardo volador solo si fue tiro valido; para fallos el dardo queda en el suelo
    if(!g_MissDart[playerid] && g_FlyDart[playerid] != -1)
    {
        DestroyPlayerObject(playerid, g_FlyDart[playerid]);
        g_FlyDart[playerid] = -1;
    }

    // FASE 2 (500ms): zoom frontal al dardo desde la posicion diagonal
    new Float:fromX = dartX - bnx * 0.6 + sidX * 0.25;
    new Float:fromY = dartY - bny * 0.6 + sidY * 0.25;
    new Float:fromZ = hitZ  + 0.22;
    new Float:toX   = dartX - bnx * 0.4;
    new Float:toY   = dartY - bny * 0.4;
    new Float:toZ   = hitZ  + 0.10;

    InterpolateCameraPos(playerid, fromX, fromY, fromZ, toX, toY, toZ, 500, CAMERA_MOVE);
    InterpolateCameraLookAt(playerid, dartX, dartY, hitZ, dartX, dartY, hitZ, 500, CAMERA_MOVE);
}

stock _RestoreAimCamera(playerid, bd)
{
    new Float:bAng = g_Boards[bd][bd_Angle];
    new Float:bnx  = floatsin(bAng, degrees);
    new Float:bny  = floatcos(bAng, degrees);
    new Float:px   = g_ThrowX[playerid];
    new Float:py   = g_ThrowY[playerid];
    new Float:pz   = g_ThrowZ[playerid];
    SetPlayerCameraPos(playerid, px + bnx * 0.6, py + bny * 0.6, pz + 0.65);
    SetPlayerCameraLookAt(playerid, g_Boards[bd][bd_X], g_Boards[bd][bd_Y], g_Boards[bd][bd_Z]);
}

public _DartCamReturn(playerid)
{
    g_CamTimer[playerid] = -1;
    g_ViewingHit[playerid] = false;
    ClearAnimations(playerid);
    if(!g_Throwing[playerid]) return;
    new bd = g_PlayerBoard[playerid];
    if(bd == INVALID_BOARD) return;

    if(g_TurnEnding[playerid])
    {
        g_TurnEnding[playerid] = false;
        if(g_WinPending[playerid])
        {
            g_WinPending[playerid] = false;
            _HandleWin(bd, playerid);
        }
        else
        {
            _ExitThrowMode(playerid);
            SetTimerEx("_DartNextTurn", 300, false, "i", bd);
        }
    }
    else
    {
        // Re-crear el dardo fantasma para el siguiente tiro
        new Float:angle = g_Boards[bd][bd_Angle];
        if(g_AimObj[playerid] != -1) DestroyPlayerObject(playerid, g_AimObj[playerid]);
        g_AimObj[playerid] = CreatePlayerObject(playerid, MODEL_DART,
            g_Boards[bd][bd_X], g_Boards[bd][bd_Y], g_Boards[bd][bd_Z],
            0.0, 90.0, angle);
        _RestoreAimCamera(playerid, bd);
    }
}

public _ApplyCamAim(playerid)
{
    if(!g_Throwing[playerid]) return;
    new bd = g_PlayerBoard[playerid];
    if(bd == INVALID_BOARD) return;
    _RestoreAimCamera(playerid, bd);
}

// -------------------------------------------------------
// COMANDOS
// -------------------------------------------------------
public OnPlayerCommandText(playerid, cmdtext[])
{
    // Teleport al bar donde esta el tablero
    if(strcmp(cmdtext, "/dartroom", true) == 0)
    {
        SetPlayerInterior(playerid, 0);
        SetPlayerPos(playerid, 1477.0979, 1374.5, 10.82);
        SetPlayerFacingAngle(playerid, 0.0);
        SendClientMessage(playerid, 0xFFFFFFFF, "* Casino. Usa /dardos o /dardos501. /salirdardos para salir.");
        return 1;
    }

    // Unirse al tablero (301 por defecto, /dardos501 para 501)
    if(strcmp(cmdtext, "/dardos", true) == 0 || strcmp(cmdtext, "/dardos301", true) == 0 || strcmp(cmdtext, "/dardos501", true) == 0)
    {
        if(g_PlayerBoard[playerid] != INVALID_BOARD)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* Ya estas en una partida. Usa /salirdardos.");
            return 1;
        }
        new bd = _GetNearbyBoard(playerid);
        if(bd == INVALID_BOARD)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* No hay ningun tablero cerca. Usa /dartroom para teleportarte.");
            return 1;
        }
        if(g_Boards[bd][bd_State] == DART_STATE_PLAYING)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* El tablero ya tiene una partida en curso.");
            return 1;
        }
        g_Boards[bd][bd_StartScore] = (strcmp(cmdtext, "/dardos501", true) == 0) ? 501 : 301;
        _JoinBoard(playerid, bd, false);
        return 1;
    }

    // Modo practica (solo)
    if(strcmp(cmdtext, "/practicardardos", true) == 0)
    {
        if(g_PlayerBoard[playerid] != INVALID_BOARD)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* Ya estas en una partida. Usa /salirdardos.");
            return 1;
        }
        new bd = _GetNearbyBoard(playerid);
        if(bd == INVALID_BOARD)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* No hay ningun tablero cerca. Usa /dartroom.");
            return 1;
        }
        if(g_Boards[bd][bd_State] == DART_STATE_PLAYING)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* El tablero ya tiene una partida en curso.");
            return 1;
        }
        _JoinBoard(playerid, bd, true);
        return 1;
    }

    // Salir
    if(strcmp(cmdtext, "/salirdardos", true) == 0)
    {
        if(g_PlayerBoard[playerid] == INVALID_BOARD)
        {
            SendClientMessage(playerid, 0xFF0000FF, "* No estas jugando dardos.");
            return 1;
        }
        _LeaveBoard(playerid);
        SendClientMessage(playerid, 0xFFFF00FF, "* Saliste de la partida de dardos.");
        return 1;
    }

    // --- COMANDOS DE AJUSTE EN VIVO ---

    // /boardz <delta>  — mueve zona de puntuacion + modelo juntos
    if(strcmp(cmdtext, "/boardz ", true, 8) == 0)
    {
        new bd = _GetNearbyBoard(playerid);
        if(bd == INVALID_BOARD) {
            SendClientMessage(playerid, 0xFF0000FF, "* Acercate al tablero primero (/dartroom).");
            return 1;
        }
        new Float:delta = floatstr(cmdtext[8]);
        g_Boards[bd][bd_Z] += delta;
        SetDynamicObjectPos(g_Boards[bd][bd_Object],
            g_Boards[bd][bd_X], g_Boards[bd][bd_Y],
            g_Boards[bd][bd_Z] + g_BoardModelZOffset);
        new str[96];
        format(str, sizeof str, "* boardZ = %.4f  modelZ = %.4f  | usa /boardpos para copiar",
            g_Boards[bd][bd_Z], g_Boards[bd][bd_Z] + g_BoardModelZOffset);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    // /modelz <delta>  — mueve solo el modelo visual (la zona de puntuacion no cambia)
    if(strcmp(cmdtext, "/modelz ", true, 8) == 0)
    {
        new bd = _GetNearbyBoard(playerid);
        if(bd == INVALID_BOARD) {
            SendClientMessage(playerid, 0xFF0000FF, "* Acercate al tablero primero (/dartroom).");
            return 1;
        }
        new Float:delta = floatstr(cmdtext[8]);
        g_BoardModelZOffset += delta;
        SetDynamicObjectPos(g_Boards[bd][bd_Object],
            g_Boards[bd][bd_X], g_Boards[bd][bd_Y],
            g_Boards[bd][bd_Z] + g_BoardModelZOffset);
        new str[96];
        format(str, sizeof str, "* modelZOffset = %.4f  (zona sigue en %.4f)",
            g_BoardModelZOffset, g_Boards[bd][bd_Z]);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    // /boardpos  — imprime la linea para copiar al codigo
    if(strcmp(cmdtext, "/boardpos", true) == 0)
    {
        new bd = _GetNearbyBoard(playerid);
        if(bd == INVALID_BOARD) {
            SendClientMessage(playerid, 0xFF0000FF, "* Acercate al tablero primero (/dartroom).");
            return 1;
        }
        new str[192];
        format(str, sizeof str,
            "CreateDartBoard(%.4f, %.4f, %.4f, %.2f, %d, %d);",
            g_Boards[bd][bd_X], g_Boards[bd][bd_Y], g_Boards[bd][bd_Z],
            g_Boards[bd][bd_Angle], g_Boards[bd][bd_Interior], g_Boards[bd][bd_StartScore]);
        SendClientMessage(playerid, 0x00FF00FF, str);
        if(g_BoardModelZOffset != 0.0) {
            new str2[64];
            format(str2, sizeof str2, "g_BoardModelZOffset = %.4f;", g_BoardModelZOffset);
            SendClientMessage(playerid, 0x00FF00FF, str2);
        }
        return 1;
    }

    return 0;
}

// -------------------------------------------------------
// HELPER: tablero mas cercano al jugador
// -------------------------------------------------------
stock _GetNearbyBoard(playerid)
{
    new Float:px, Float:py, Float:pz;
    GetPlayerPos(playerid, px, py, pz);
    new interior = GetPlayerInterior(playerid);
    for(new i = 0; i < MAX_DART_BOARDS; i++)
    {
        if(!g_Boards[i][bd_Active]) continue;
        if(g_Boards[i][bd_Interior] != interior) continue;
        new Float:d = floatsqroot(
            floatpower(px - g_Boards[i][bd_X], 2.0) +
            floatpower(py - g_Boards[i][bd_Y], 2.0)
        );
        if(d < 6.0) return i;
    }
    return INVALID_BOARD;
}

// -------------------------------------------------------
// ATAN2 aproximado (sin floatatan nativo en SA-MP)
// Devuelve angulo en grados desde eje +x, positivo = CCW.
// Para "angulo desde arriba, horario": llamar _DartAtan2(lbx, lbz)
// -------------------------------------------------------
stock Float:_DartAtan2(Float:y, Float:x)
{
    new Float:ax = floatabs(x), Float:ay = floatabs(y);
    if(ax < 0.00001 && ay < 0.00001) return 0.0;
    new Float:a, Float:t;
    if(ax >= ay) {
        t = y / x;
        a = (57.29578 * t) / (1.0 + 0.28125 * t * t);
        if(x < 0.0) a += (y >= 0.0) ? 180.0 : -180.0;
    } else {
        t = x / y;
        new Float:atn = (57.29578 * t) / (1.0 + 0.28125 * t * t);
        if(y >= 0.0) a = 90.0 - atn;
        else         a = -90.0 - atn;
    }
    return a;
}
