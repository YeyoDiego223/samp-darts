// ============================================================
//  DARDOS - Script de calibracion de zonas
//  Carga este filterscript EN LUGAR de dardos para calibrar.
//
//  Comandos:
//    /dardoscal             - entrar al modo calibracion
//    /salircal              - salir
//    /sectoroff <grados>    - rotar los sectores (ej: /sectoroff 18)
//    /tripler <inner> <outer> - ajustar anillo triple (ej: /tripler 0.120 0.140)
//    /doubler <inner>       - ajustar anillo doble (ej: /doubler 0.230)
//    /getcal                - imprimir los valores actuales para copiar
//    /cleardarts            - limpiar los dardos clavados
//    /dartoff <valor>       - ajustar profundidad de la punta (ej: /dartoff 0.10)
//    /centeroff <dx> <dz>  - desplazar centro del bullseye (ej: /centeroff 0.05 0.0)
//    /boardradius <r>      - radio total del tablero (ej: /boardradius 0.28)
// ============================================================

#include <a_samp>
#include <streamer>
#define FILTERSCRIPT

// ---- Posicion del tablero (misma que en dardos.pwn) ----
#define BOARD_X         1477.0979
#define BOARD_Y         1377.18
#define BOARD_Z         11.1999
#define BOARD_MODEL_Z   10.7699   // BOARD_Z + g_BoardModelZOffset (-0.43)
#define BOARD_ANG       0.0
#define THROW_DIST      2.37
#define BOARD_RADIUS    0.2590
#define MODEL_BOARD     -2001
#define MODEL_DART      -2002

static g_Sectors[20] = {20,1,18,4,13,6,10,15,2,17,3,19,7,16,8,11,14,9,12,5};

// Valores ajustables en tiempo real
new Float:g_BullIn  = 0.024;   // Bull interior (50pts)
new Float:g_BullOut = 0.030;   // Bull exterior (25pts) — PENDIENTE calibrar con /bulloutr
new Float:g_TrIn    = 0.1226;  // Triple inner
new Float:g_TrOut   = 0.1526;  // Triple outer
new Float:g_DbIn    = 0.2282;  // Double inner
new Float:g_SectOff  = 0.0;    // rotacion de sectores en grados
new Float:g_DartOff  = 0.1099; // profundidad de la punta en la superficie
new Float:g_CenterX  = -0.0070; // desplazamiento horizontal del centro (mundo X)
new Float:g_CenterZ  = -0.0030; // desplazamiento vertical del centro (mundo Z)
new Float:g_BRadius  = 0.2590;  // radio total del tablero

new g_Board = -1;
new bool:g_Mode[MAX_PLAYERS];
new Float:g_AimX[MAX_PLAYERS];
new Float:g_AimZ[MAX_PLAYERS];
new g_AimObj[MAX_PLAYERS];
new g_Tmr[MAX_PLAYERS];
new bool:g_Viewing[MAX_PLAYERS];
new g_ViewTmr[MAX_PLAYERS];
new g_DartObjs[200];
new g_DartCount = 0;

forward CalUpdate(playerid);
forward CalCamBack(playerid);
forward OnPlayerKeyStateChange(playerid, newkeys, oldkeys);
forward Float:_A2(Float:y, Float:x);

public OnFilterScriptInit()
{
    for(new i = 0; i < MAX_PLAYERS; i++)
    {
        g_Mode[i]    = false;
        g_AimObj[i]  = -1;
        g_Tmr[i]     = -1;
        g_ViewTmr[i] = -1;
        g_Viewing[i] = false;
    }
    g_Board = CreateDynamicObject(MODEL_BOARD, BOARD_X, BOARD_Y, BOARD_MODEL_Z, 0.0, 0.0, BOARD_ANG);
    print("[DarCal] Cargado. /dardoscal para calibrar.");
    return 1;
}

public OnFilterScriptExit()
{
    if(g_Board != -1) DestroyDynamicObject(g_Board);
    for(new i = 0; i < g_DartCount; i++)
        if(g_DartObjs[i] != -1) DestroyDynamicObject(g_DartObjs[i]);
    return 1;
}

public OnPlayerKeyStateChange(playerid, newkeys, oldkeys)
{
    if(!g_Mode[playerid] || g_Viewing[playerid]) return;
    if((newkeys & 16) && !(oldkeys & 16))
        _DoThrow(playerid);
}

public CalUpdate(playerid)
{
    if(!g_Mode[playerid]) return;
    SetPlayerPos(playerid, BOARD_X, BOARD_Y - THROW_DIST, BOARD_Z - 0.6);
    if(g_Viewing[playerid]) return;

    new _k, ud, lr;
    GetPlayerKeys(playerid, _k, ud, lr);
    g_AimX[playerid] += float(lr) * 0.012 / 128.0;
    g_AimZ[playerid] -= float(ud) * 0.012 / 128.0;

    new Float:d = floatsqroot(g_AimX[playerid]*g_AimX[playerid] + g_AimZ[playerid]*g_AimZ[playerid]);
    if(d > g_BRadius) { g_AimX[playerid] *= g_BRadius/d; g_AimZ[playerid] *= g_BRadius/d; }

    if(g_AimObj[playerid] != -1)
    {
        new Float:aX = BOARD_X + g_CenterX + g_AimX[playerid];
        new Float:aY = BOARD_Y - g_DartOff;
        new Float:aZ = BOARD_Z + g_CenterZ + g_AimZ[playerid];
        SetPlayerObjectPos(playerid, g_AimObj[playerid], aX, aY, aZ);
    }
}

public CalCamBack(playerid)
{
    g_ViewTmr[playerid] = -1;
    g_Viewing[playerid] = false;
    if(!g_Mode[playerid]) return;
    // Restaurar camara de apuntado
    SetPlayerCameraPos(playerid, BOARD_X, BOARD_Y - THROW_DIST + 0.6, BOARD_Z + 0.05);
    SetPlayerCameraLookAt(playerid, BOARD_X, BOARD_Y, BOARD_Z);
}

_DoThrow(playerid)
{
    new Float:lbx = g_AimX[playerid];
    new Float:lbz = g_AimZ[playerid];
    new Float:dist = floatsqroot(lbx*lbx + lbz*lbz);

    new Float:hitX = BOARD_X + g_CenterX + lbx;
    new Float:hitY = BOARD_Y;
    new Float:hitZ = BOARD_Z + g_CenterZ + lbz;

    new zone[16];
    new number = 0, mult = 1, pts = 0;

    if(dist < g_BullIn)
    {
        format(zone, 16, "BULL");
        pts = 50;
    }
    else if(dist < g_BullOut)
    {
        format(zone, 16, "OUTER BULL");
        pts = 25;
    }
    else if(dist > g_BRadius)
    {
        format(zone, 16, "MISS");
    }
    else
    {
        new Float:a = _A2(lbx, lbz);
        if(a < 0.0) a += 360.0;
        a += g_SectOff;
        if(a >= 360.0) a -= 360.0;
        else if(a < 0.0) a += 360.0;
        new idx = floatround((a + 9.0) / 18.0, floatround_floor) % 20;
        number = g_Sectors[idx];

        if(dist >= g_TrIn && dist < g_TrOut)  { mult = 3; format(zone,16,"TRIPLE"); }
        else if(dist >= g_DbIn)                { mult = 2; format(zone,16,"DOUBLE"); }
        else                                   { mult = 1; format(zone,16,"SINGLE"); }
        pts = number * mult;
    }

    new str[128];
    format(str, sizeof str, "[CAL] dist=%.4f | %s %d | pts=%d", dist, zone, number, pts);
    SendClientMessage(playerid, 0xFFFF00FF, str);

    // Clavar dardo visual
    if(g_DartCount < 200)
    {
        new Float:dX = hitX;
        new Float:dY = hitY - g_DartOff;
        g_DartObjs[g_DartCount++] = CreateDynamicObject(MODEL_DART, dX, dY, hitZ, 0.0, 90.0, 0.0);
    }

    // Zoom al dardo: 0.25u frente al tablero desde el punto de impacto
    SetPlayerCameraPos(playerid, hitX, hitY - 0.25, hitZ + 0.02);
    SetPlayerCameraLookAt(playerid, hitX, hitY, hitZ);
    g_Viewing[playerid] = true;
    if(g_ViewTmr[playerid] != -1) KillTimer(g_ViewTmr[playerid]);
    g_ViewTmr[playerid] = SetTimerEx("CalCamBack", 1500, false, "i", playerid);
}

public OnPlayerCommandText(playerid, cmdtext[])
{
    if(strcmp(cmdtext, "/dardoscal", true) == 0)
    {
        if(g_Mode[playerid]) { SendClientMessage(playerid, 0xFF0000FF, "Ya en modo cal. /salircal para salir."); return 1; }
        g_Mode[playerid] = true;
        g_AimX[playerid] = 0.0;
        g_AimZ[playerid] = 0.0;
        g_Viewing[playerid] = false;
        SetPlayerPos(playerid, BOARD_X, BOARD_Y - THROW_DIST, BOARD_Z - 0.6);
        SetPlayerFacingAngle(playerid, 0.0);
        TogglePlayerControllable(playerid, 0);
        SetPlayerCameraPos(playerid, BOARD_X, BOARD_Y - THROW_DIST + 0.6, BOARD_Z + 0.05);
        SetPlayerCameraLookAt(playerid, BOARD_X, BOARD_Y, BOARD_Z);
        if(g_AimObj[playerid] != -1) DestroyPlayerObject(playerid, g_AimObj[playerid]);
        g_AimObj[playerid] = CreatePlayerObject(playerid, MODEL_DART, BOARD_X, BOARD_Y - g_DartOff, BOARD_Z, 0.0, 90.0, 0.0);
        if(g_Tmr[playerid] != -1) KillTimer(g_Tmr[playerid]);
        g_Tmr[playerid] = SetTimerEx("CalUpdate", 50, true, "i", playerid);
        SendClientMessage(playerid, 0x00FF00FF, "[CAL] WASD=apuntar | ENTER=lanzar | /salircal=salir");
        SendClientMessage(playerid, 0xAAAAAAFF, "[CAL] Comandos: /sectoroff /tripler /doubler /getcal /cleardarts");
        return 1;
    }

    if(strcmp(cmdtext, "/salircal", true) == 0)
    {
        if(!g_Mode[playerid]) { SendClientMessage(playerid, 0xFF0000FF, "No estas en modo cal."); return 1; }
        g_Mode[playerid] = false;
        g_Viewing[playerid] = false;
        if(g_Tmr[playerid] != -1)    { KillTimer(g_Tmr[playerid]);    g_Tmr[playerid] = -1; }
        if(g_ViewTmr[playerid] != -1){ KillTimer(g_ViewTmr[playerid]); g_ViewTmr[playerid] = -1; }
        if(g_AimObj[playerid] != -1) { DestroyPlayerObject(playerid, g_AimObj[playerid]); g_AimObj[playerid] = -1; }
        TogglePlayerControllable(playerid, 1);
        SetCameraBehindPlayer(playerid);
        return 1;
    }

    if(strcmp(cmdtext, "/cleardarts", true) == 0)
    {
        for(new i = 0; i < g_DartCount; i++)
            if(g_DartObjs[i] != -1) { DestroyDynamicObject(g_DartObjs[i]); g_DartObjs[i] = -1; }
        g_DartCount = 0;
        SendClientMessage(playerid, 0xFFFFFFFF, "[CAL] Dardos limpiados.");
        return 1;
    }

    if(strcmp(cmdtext, "/bulloutr ", true, 10) == 0)
    {
        g_BullOut = floatstr(cmdtext[10]);
        new str[64];
        format(str, sizeof str, "[CAL] Outer bull radius = %.4f", g_BullOut);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/sectoroff ", true, 11) == 0)
    {
        g_SectOff = floatstr(cmdtext[11]);
        new str[64];
        format(str, sizeof str, "[CAL] Sector offset = %.1f grados", g_SectOff);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/tripler ", true, 9) == 0)
    {
        new i = 9;
        while(cmdtext[i] != ' ' && cmdtext[i] != 0) i++;
        g_TrIn = floatstr(cmdtext[9]);
        if(cmdtext[i] == ' ') g_TrOut = floatstr(cmdtext[i+1]);
        new str[80];
        format(str, sizeof str, "[CAL] Triple inner=%.4f outer=%.4f", g_TrIn, g_TrOut);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/doubler ", true, 9) == 0)
    {
        g_DbIn = floatstr(cmdtext[9]);
        new str[64];
        format(str, sizeof str, "[CAL] Double inner = %.4f", g_DbIn);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/boardradius ", true, 13) == 0)
    {
        g_BRadius = floatstr(cmdtext[13]);
        new str[64];
        format(str, sizeof str, "[CAL] Board radius = %.4f", g_BRadius);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/centeroff ", true, 11) == 0)
    {
        new i = 11;
        while(cmdtext[i] != ' ' && cmdtext[i] != 0) i++;
        g_CenterX = floatstr(cmdtext[11]);
        if(cmdtext[i] == ' ') g_CenterZ = floatstr(cmdtext[i+1]);
        new str[80];
        format(str, sizeof str, "[CAL] Center offset dx=%.4f dz=%.4f", g_CenterX, g_CenterZ);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/dartoff ", true, 9) == 0)
    {
        g_DartOff = floatstr(cmdtext[9]);
        new str[64];
        format(str, sizeof str, "[CAL] Dart offset = %.4f", g_DartOff);
        SendClientMessage(playerid, 0xFFFF00FF, str);
        return 1;
    }

    if(strcmp(cmdtext, "/getcal", true) == 0)
    {
        new str[128];
        format(str, sizeof str, "BULL_OUT=%.4f TR_IN=%.4f TR_OUT=%.4f DB_IN=%.4f SECT=%.1f DART=%.4f CX=%.4f CZ=%.4f RAD=%.4f",
            g_BullOut, g_TrIn, g_TrOut, g_DbIn, g_SectOff, g_DartOff, g_CenterX, g_CenterZ, g_BRadius);
        SendClientMessage(playerid, 0x00FF00FF, str);
        return 1;
    }

    return 0;
}

stock Float:_A2(Float:y, Float:x)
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
