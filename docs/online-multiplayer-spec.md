# Especificación Técnica: Online MVP (ENet Desacoplado)

> **Objetivo:** Implementar multiplayer online para PlaneGame usando `ENetMultiplayerPeer` (Host-Client directo, $0/mes), manteniendo la capa de red aislada para poder migrar mañana a Steamworks (`GodotSteam`) o un Relay sin reescribir la lógica de vuelo ni de carrera.

---

## 1. Arquitectura Desacoplada

La regla de oro es separar **cómo se conectan los jugadores** de **cómo funciona el juego en red**:

```
[ UI Lobby ]  --->  [ NetSession (Autoload) ]  --->  multiplayer.multiplayer_peer (ENet hoy / Steam o Relay mañana)
                             │
                             ▼ (solo usa señales y MultiplayerAPI estándar de Godot)
                [ RaceManager / RingCircuitManager ]
                             │
                             ▼
                [ PlayerPlane (PlaneController + PlaneDestruction) ]
```

### Piezas principales

1. **`NetSession` (Nuevo Autoload)**
   - Única clase que instancia `ENetMultiplayerPeer`.
   - Expone API mínima: `host(port, max_players = 6)`, `join(ip, port)`, `leave()`, `is_host()`, `is_online()`.
   - Guarda el perfil local (`nickname`, por defecto `"Player%04d" % randi_range(1000, 9999)` si el campo queda vacío) y un diccionario `players[peer_id] = { "name": ... }` sincronizado al conectar.
   - Reemite señales estándar (`peer_connected`, `peer_disconnected`, `connected_ok`, `connection_failed`, `server_disconnected`, `players_updated`).
   - **Por qué desacopla:** Si mañana se cambia a `GodotSteam` o Relay, solo se reemplaza la creación de `multiplayer_peer` dentro de `NetSession`; ningún otro script importa ni conoce ENet.

2. **Menú Principal y Dualidad Singleplayer / Online (`main_menu.tscn`)**
   - Nueva escena de arranque (`run/main_scene`) liviana con 2 caminos claros:
     - **Singleplayer:** Carga `plane_scene.tscn` con `NetSession.is_online() == false`. El flujo actual queda intacto: reloj contrarreloj con bonus por aro, `R` recarga la escena, récord local en `user://circuit_save.cfg`.
     - **Online:** Abre panel simple de conexión (`Nickname` opcional, `Crear Partida (Host)` en puerto configurable, o `Unirse` con `IP:Puerto`). Al conectar pasa a un lobby mínimo (lista de hasta 6 jugadores + botón `Iniciar Carrera` solo para el Host).
   - **Regla de oro:** Un solo `plane_scene.tscn` y mismos scripts base; el comportamiento diferencial se inyecta según `NetSession.is_online()`, sin duplicar escenas ni lógica de vuelo.

3. **Autoridad por Jugador (`PlaneController` + `SmoothCamera`)**
   - En **Singleplayer**, `PlayerPlane` sigue funcionando exactamente igual que hoy (sin nodos de red activos).
   - En **Online**, cada avión instanciado por `MultiplayerSpawner` lleva como nombre `str(peer_id)` y `set_multiplayer_authority(peer_id)`.
   - **Avión local (`is_multiplayer_authority() == true`):**
     - Lee `Input`, ejecuta `_physics_process`, crea sus HUDs (`CanvasLayer`), reproduce audio de motor y se asigna como `target` de `SmoothCamera`.
   - **Avión remoto (`is_multiplayer_authority() == false`):**
     - No lee `Input`, no crea HUDs propios, no corre colisiones autoritativas contra aros y no toma la cámara.
     - Recibe `global_transform`, `_current_speed`, `_is_boosting` y banking vía `MultiplayerSynchronizer` e interpola suavemente su posición/rotación visual.

4. **Circuito y Carrera (`RingCircuitManager` + `RingCheckpoint`)**
   - **Modo Singleplayer:** Sin cambios (contrarreloj con `initial_time` + `bonus_time_per_ring`, `R` = `reload_current_scene()`).
   - **Modo Online (Carrera Pura):**
     - Sin reloj regresivo ni derrota por tiempo. Corre un cronómetro ascendente compartido desde la largada.
     - **Progreso individual de aros:** Cada cliente muestra y valida sus propios `RingCheckpoint` únicamente contra su avión local (en lugar de `body.name != "PlayerPlane"`).
     - **Ranking en vivo:** Al cruzar cada aro, el cliente notifica al Host vía `@rpc` (`ring_index`, `elapsed_time`). El Host ordena el ranking por `(aros_completados DESC, tiempo_al_ultimo_aro ASC)` y lo difunde al HUD de todos mostrando nombre, aro actual y tiempo.
     - **Timer de gracia (60s):** En cuanto el primer jugador cruza el Aro 20, el Host inicia una cuenta regresiva de **60 segundos** visible para todos. Al llegar a 0 (o cuando todos terminan), cierra la carrera y muestra el podio final con botón `Volver al Lobby` / `Nueva Carrera` (solo Host).

---

## 2. Mecánica de Respawn tras Choque (Online)

Cuando un jugador choca contra el terreno o sale de los límites:

1. **Explosión visible para todos:**
   - El dueño del avión dispara `@rpc("any_peer", "call_local", "reliable")` para ejecutar `PlaneDestruction.explode()` localmente en todos los clientes (los escombros siguen siendo simulación física puramente visual/local) y la cámara entra en modo cinemático viendo el choque.
2. **Respawn manual al presionar `R`:**
   - En Online, `R` **no** recarga la escena: si el avión está destruido (`_is_destroyed == true`), dispara el respawn instantáneo en el punto de control correspondiente. *(En Singleplayer, `R` sigue haciendo `reload_current_scene()`.)*
3. **Cálculo del punto de respawn (`último aro - 1`):**
   - Si el jugador ya tocó al menos el Aro 2 (`last_ring_index >= 1`), respawnea en la posición y orientación del aro `last_ring_index - 1` (ej. tocó Aro 3 → respawnea en Aro 2).
   - Si choca antes de cruzar el Aro 2 (`last_ring_index <= 0`), respawnea en el **inicio de la pista** (spawn inicial).
   - El progreso del jugador retrocede acorde (`current_index = respawn_ring + 1`, o `0` si volvió al inicio), obligándolo a volver a cruzar el aro anterior para evitar que chocar a propósito acorte camino.
4. **Cambios necesarios en scripts existentes para soportar respawn sin recargar escena:**
   - `scripts/plane_destruction.gd`: agregar `reset()` para volver a mostrar `SM_Veh_Plane_Stunt_01`, limpiar `_is_destroyed` y dejar que los escombros viejos se destruyan solos tras unos segundos.
   - `scripts/plane_controller.gd`: agregar `respawn_at(target_tf: Transform3D)` para restaurar `collision_layer`/`collision_mask`, rehabilitar `CollisionShape3D`, reiniciar velocidad a `base_speed`, boost y ángulos suavizados.
   - `scripts/smooth_camera.gd`: agregar `reset_to_target(plane: Node3D)` para salir de `_is_crash_cam` y volver a enganchar la cámara al avión.

---

## 3. Fases de Implementación

- [x] **Fase 1 — Menú Principal, `NetSession` y Dualidad de Modo:** `NetSession` autoload (ENet, máx 6 jugadores, nickname random `PlayerXXXX`), escena `main_menu.tscn` (Singleplayer / Online Host-Join / Lobby) y wiring para que Singleplayer siga idéntico al actual.
- [ ] **Fase 2 — Vuelo Compartido y Respawn:** `MultiplayerSpawner` + `MultiplayerSynchronizer` con interpolación en remotos, autoridad en `PlaneController`/`SmoothCamera`, RPC de explosión y `respawn_at()` con `R` en `último aro - 1` (o inicio de pista).
- [ ] **Fase 3 — Carrera Pura y Ranking:** Refactor de `RingCircuitManager` / `RingCheckpoint` para modo Online (cronómetro ascendente, ranking en vivo por `peer_id`, timer de gracia de 60s tras el 1°, pantalla de resultados con reinicio de ronda por Host y manejo limpio de desconexiones).
