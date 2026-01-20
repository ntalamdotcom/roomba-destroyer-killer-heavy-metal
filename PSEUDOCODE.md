# Pseudocodigo (ES)

## Rutina RoboC (alinear, mover, evitar)

```
cuando presiona StartButton:
    routine_active = true
    modo = ALIGN
    girar hacia Goal

bucle en cada frame de fisica:
    si chequeo-llegada == true:
        parar todo movimiento
        mostrar "Goal alcanzado"
        return

    actualizar banderas de colision (sensor1, safe_left, safe_right)

    si modo == ALIGN:
        si esta mirando a Goal dentro de tolerancia:
            iniciar ADVANCE
        si paso el angulo deseado:
            iniciar ADVANCE
        si no:
            girar hacia Goal

    si modo == TURN_CLEAR:
        si sensor1, safe_left y safe_right estan libres:
            iniciar ADVANCE
        si no:
            desviar (girar) lejos del lado bloqueado

    si modo == ADVANCE:
        si sensor1 o safe_left o safe_right colisionan:
            modo = TURN_CLEAR
            elegir giro
        si no y avance >= advance_distance:
            clear_streak += 1
            si clear_streak >= 2:
                clear_streak = 0
                modo = ALIGN
            si no:
                iniciar ADVANCE
        si no:
            Muevase hacia adelante

    si modo == IDLE:
        si routine_active:
            si hay bloqueo:
                modo = TURN_CLEAR
                elegir giro
            si no:
                modo = ALIGN
        si no:
            usar joistick para girar (si esta habilitado)
```

## Reinicio

```
cuando presiona RestartButton:
    get-posicion actual de RoboC
    randomizar (x,z) en [-10, 10]
    resetear velocidades y estado
    limpiar "Goal alcanzado"
    habilitar StartButton
```

## Estados externos

```
espero-LLegar:
    mientras goal no alcanzado:
        seguir la rutina

chequeo-llegada:
    si RoboC colisiona con Goal:
        devolver true
    si no:
        devolver false
```
