# Análisis y Estimación: Modo Online para PlaneGame

> **Resumen ejecutivo (Ponytail):** Meter online a PlaneGame como **carrera simultánea sin colisiones entre aviones** usando **ENet nativo de Godot (`ENetMultiplayerPeer`)** toma **~4 a 8 días de desarrollo (30–60 hs)** y cuesta **$0/mes** en servidores. Si se quiere evitar que el host abra puertos (UX sin fricción para amigos en distintas redes), el salto lógico es **Steamworks (`GodotSteam`)** o un **relay liviano**, sumando **+3 a 6 días** y **$100 USD únicos (Steam)** o **$5–10 USD/mes (VPS)**. Un servidor dedicado autoritativo con combate/colisiones es over-engineering para el estado actual del proyecto (3–6+ semanas).

---

## 1. Diagnóstico del código actual

El proyecto está en **Godot 4.7 (Forward Plus)** apuntando a **Windows Desktop x86_64** (`export_presets.cfg`).

### Lo que ya juega a favor
- **Terreno determinista:** `scripts/procedural_terrain.gd` genera las montañas desde `FastNoiseLite` con `noise_seed = 1337`. No hace falta transmitir mallas ni colisiones por red; alcanza con sincronizar la semilla si alguna vez se randomiza.
- **Movimiento simple:** `scripts/plane_controller.gd` mueve un `CharacterBody3D` con velocidad escalar + rotación pitch/yaw. Sincronizar posición, rotación y estado de boost/hélice consume muy poco ancho de banda.
- **Circuito acotado:** 20 aros numerados (`RingCircuitManager` + `RingCheckpoint`), fácil de resetear por ronda sin recargar toda la escena.

### Acoplamientos single-player a resolver
Hoy varios scripts asumen que existe un único avión llamado `PlayerPlane`:

| Archivo | Qué asume hoy | Qué hay que cambiar |
|---|---|---|
| `scripts/plane_controller.gd` | Lee `Input` directo en `_physics_process`, crea sus propios HUDs (`CanvasLayer`) y audio en `_ready()`. | Verificar `is_multiplayer_authority()`. Solo el avión local lee `Input`, crea HUDs y reproduce audio de motor principal; los remotos solo interpolan transform/visuales. |
| `scripts/smooth_camera.gd` | Busca `find_child("PlayerPlane", true, false)` en `_ready()`. | Asignar `target` dinámicamente solo al avión cuya autoridad sea el peer local. |
| `scripts/ring_checkpoint.gd` | Filtra `if body.name != "PlayerPlane": return` y cambia `visible`/`monitoring` globalmente. | Validar por grupo o referencia al avión local (si el progreso es individual) y mantener el estado visual local por jugador. |
| `scripts/ring_circuit_manager.gd` | Busca `"PlayerPlane"`, lleva un único `_current_index` y timer, y la tecla `R` llama a `get_tree().reload_current_scene()`. | Llevar tabla de progreso/tiempos por `peer_id` para el leaderboard y reemplazar `reload_current_scene()` por un reinicio de ronda coordinado por RPC. |
| `scripts/plane_destruction.gd` | Instancia escombros `RigidBody3D` y shader VFX localmente al chocar. | Mantener los escombros como efecto local puramente visual disparado vía `@rpc` cuando un avión choca. |

---

## 2. Alcance recomendado vs. lo que conviene recortar

### Alcance MVP recomendado: Carrera simultánea ("Ghost vivo")
- Hasta 4–8 jugadores en la misma pista de 20 aros.
- Cada jugador ve a los demás aviones volar en tiempo real (interpolados), pero **sin colisiones físicas entre aviones**.
- Cada jugador tiene su propio progreso de aros activo en su cliente y reporta checkpoints/tiempo final al host para el ranking en vivo.
- Si un jugador choca (`PlaneDestruction`), explota para todos vía RPC y queda espectando o respawnea tras unos segundos (decisión de diseño pendiente antes de codear).

### Qué NO hacer en la primera versión
- **No** colisiones entre aviones ni combate/disparos (multiplica x3–x4 el trabajo por predicción, reconciliación y lag compensation).
- **No** servidor dedicado autoritativo ni anticheat.
- **No** matchmaking público ni cuentas/persistencia en base de datos.

---

## 3. Opciones de arquitectura online (Pros y Contras)

### Opción 1: ENet nativo P2P / Host-Client (`ENetMultiplayerPeer`)
Un jugador hace de **Host** (servidor + cliente) y el resto se conecta directo a su IP y puerto usando `MultiplayerSpawner` y `MultiplayerSynchronizer` integrados en Godot 4.

- **Pros:**
  - $0 de infraestructura y 0 dependencias externas (100% nativo en Godot 4.7).
  - La implementación más rápida y corta posible.
  - Ideal para validar si el modo online es divertido antes de invertir en infraestructura.
- **Contras:**
  - Requiere port-forwarding en el router del host o usar una VPN tipo ZeroTier/Hamachi/Radmin para jugar por internet.
  - Expone la IP pública del host a los demás jugadores.
  - Si el host se desconecta, la partida se cierra para todos (sin host migration).

### Opción 2: Steamworks P2P (`GodotSteam` + Steam Lobbies)
Usa los relays de Valve (`SteamMultiplayerPeer` / Networking Sockets) y el sistema de salas e invitaciones de Steam.

- **Pros:**
  - UX sin fricción: invitar amigos desde la lista de Steam o unirse por código de lobby, sin abrir puertos ni copiar IPs.
  - NAT traversal gratis cubierto por la red de relays de Valve ($0/mes de servidores).
  - IPs privadas protegidas por el relay de Steam.
- **Contras:**
  - Requiere integrar el plugin/GDExtension `GodotSteam` y mantener compatibilidad con Godot 4.7.
  - Publicar y usar un AppID propio cuesta **$100 USD (pago único, Steam Direct)**. En desarrollo se puede testear con el AppID de prueba `480`, pero con limitaciones.
  - Ata el multiplayer a distribuir el juego en Steam.

### Opción 3: Relay liviano / Código de sala (ej. Noray o WebSocket/WebRTC Relay propio)
Los clientes usan la API de alto nivel de Godot, pero el tráfico o el handshake pasa por un servidor relay chico para atravesar NAT sin abrir puertos.

- **Pros:**
  - Funciona fuera de Steam (builds sueltas `.exe` en itch.io, etc.) sin port-forwarding.
  - Permite códigos de sala cortos (ej. `ABCD`) en lugar de IPs.
- **Contras:**
  - Suma piezas de infraestructura: hay que hostear y mantener el relay en un VPS (**~$5–10 USD/mes**) o depender de servicios de terceros (ej. Epic Online Services).
  - Más código de señalización, reconexión y manejo de errores de red.

### Opción 4: Servidor Dedicado Autoritativo (Headless Godot en VPS)
Se exporta un binario `dedicated_server` corriendo en Linux en la nube; los clientes solo envían inputs y el servidor simula todo.

- **Pros:**
  - Anticheat real (el cliente no decide su posición ni sus tiempos).
  - Partidas independientes de que un jugador se desconecte; base sólida para rankings globales.
- **Contras:**
  - Over-engineering para el tamaño actual del juego.
  - Requiere predicción del lado del cliente y reconciliación para que volar con 80–150ms de ping no se sienta pesado.
  - Costo mensual fijo de servidores + tiempo de DevOps (deploy, monitoreo, actualización de versiones).

---

## 4. Estimación de esfuerzo y costos

### Camino A — MVP con ENet (`ENetMultiplayerPeer`)
| Tarea | Esfuerzo estimado |
|---|---|
| Spawner de aviones + separación de autoridad (`PlaneController`, `SmoothCamera`, HUDs locales) | 1 – 2 días |
| Sincronización de transform, velocidad, pitch/yaw visual, boost y crash (`MultiplayerSynchronizer` + RPC) | 1 día |
| Refactor de `RingCircuitManager` / `RingCheckpoint` (progreso local, tabla de tiempos/posiciones, reset de ronda sin `reload_current_scene`) | 1 – 2 días |
| UI mínima de red (Host / Join por IP:puerto, lobby simple con lista de jugadores y botón Iniciar) | 1 – 2 días |
| Manejo de desconexiones y pruebas multi-instancia en local | 1 día |
| **Total MVP ENet** | **~4 – 8 días (30–60 hs)** |
| **Costo de infraestructura** | **$0 / mes** |

### Camino B — Sumar UX sin port-forwarding (Steam o Relay) sobre el MVP
- **Con `GodotSteam`:** +3 a 5 días de integración/testing en 2 cuentas + **$100 USD (único pago Steam Direct)**.
- **Con Relay (Noray / VPS propio):** +4 a 6 días de integración y deploy + **$5 – 10 USD/mes** de hosting.

### Camino C — Servidor Dedicado + Colisiones/Combate
- **Desarrollo:** 3 a 6+ semanas.
- **Infraestructura:** **$20 – 50+ USD/mes** según regiones y jugadores concurrentes.

---

## 5. Riesgos y decisiones a cerrar antes de empezar

1. **Qué pasa al chocar en carrera:** definir si el jugador queda eliminado mirando al resto (espectador) o respawnea en el último aro con penalización de tiempo.
2. **Aros individuales vs. compartidos:** en carrera de aros conviene que cada jugador tenga su propio progreso local (todos pasan por los 20 aros); si fueran compartidos, el lag decidiría quién "roba" el aro.
3. **Versión de Godot (4.7):** antes de elegir `GodotSteam` o cualquier GDExtension externa, verificar que exista build precompilado compatible con 4.7 para no perder días compilando desde fuente.
