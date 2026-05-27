# samp-darts

Filterscript de dardos para SA-MP con modelos custom, juego 301/501, 2 jugadores o práctica.

## Características

- Tableros de dardos con modelo 3D custom (streamer)
- Modos de juego: **301** y **501**
- 2 jugadores o modo práctica en solitario
- Sistema de apuntado con cámara fija + WASD
- Barra de fuerza (hold ENTER para cargar, suelta para lanzar)
- Temblor solo al cargar (no en reposo)
- Dardo fantasma que sigue al cursor
- Cámara cinematográfica post-tiro (zoom al dardo)
- HUD: puntuación, dardos restantes, último golpe
- Zonas correctamente calibradas: bull, outer bull, triple, doble, simple

## Dependencias

- [SA-MP Streamer Plugin](https://github.com/samp-incognito/samp-streamer-plugin)
- Modelos custom en la carpeta `models/`

## Instalación

1. Copiar `filterscripts/dardos.pwn` (o el `.amx` compilado) a tu carpeta `filterscripts/`
2. Copiar los archivos de `models/` a la carpeta `models/` de tu servidor
3. Registrar los modelos custom en tu gamemode o filterscript principal:
   ```pawn
   // ID -2001 = tablero_dardos  |  ID -2002 = dardo
   AddSimpleModel(-1, -2001, "tablero_dardos", "tablero_dardos");
   AddSimpleModel(-1, -2002, "dardo", "dardo");
   ```
4. Agregar `dardos` a `filterscripts` en `server.cfg`

## Comandos

| Comando | Descripción |
|---|---|
| `/dartroom` | Teleport al tablero |
| `/dardos` / `/dardos301` | Unirse a partida de 301 |
| `/dardos501` | Unirse a partida de 501 |
| `/practicardardos` | Modo práctica (solo) |
| `/salirdardos` | Salir de la partida |

## Calibración

Carga `dardos_cal` **en lugar** de `dardos` para ajustar zonas del tablero en tiempo real.

| Comando | Descripción |
|---|---|
| `/dardoscal` | Entrar al modo calibración |
| `/salircal` | Salir |
| `/sectoroff <grados>` | Rotar sectores |
| `/tripler <inner> <outer>` | Anillo triple |
| `/doubler <inner>` | Anillo doble |
| `/bulloutr <r>` | Outer bull (25 pts) |
| `/dartoff <valor>` | Profundidad de la punta |
| `/centeroff <dx> <dz>` | Desplazar centro del bullseye |
| `/boardradius <r>` | Radio total del tablero |
| `/getcal` | Imprimir valores actuales |
| `/cleardarts` | Limpiar dardos clavados |
