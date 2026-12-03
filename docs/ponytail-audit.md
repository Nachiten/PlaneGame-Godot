# Auditoría Ponytail — PlaneGame

**Qué hace este repo:** Es un juego 3D arcade de avión en Godot 4.7 para Windows donde el jugador vuela por un terreno montañoso procedural y atraviesa un circuito contrarreloj de 20 aros. Incluye físicas de vuelo, barra de boost, cámara suave, explosión con desmembramiento de piezas y un script Python para empaquetar releases. **Carga asumida:** 1 jugador local en PC de escritorio (offline, un solo proceso).

---

## Must fix

1. **[DONE] Mantener `[R]` reinicia la escena en bucle** (`Assets/NACHITEN/scripts/ring_circuit_manager.gd:L93-96`)
   - **Qué es:** El gestor del circuito escucha la tecla `R` en `_process()` para reiniciar la partida.
   - **Problema:** Usa `Input.is_physical_key_pressed(KEY_R)` en cada frame sin filtrar repeticiones ni esperar a que se suelte. Si el jugador mantiene `R` más de un frame (algo normal a 60+ FPS), encola múltiples recargas y vuelve a reiniciar en el primer frame de la escena nueva.
   - **Fix:** Mover la detección a `_unhandled_input(event)` y verificar `event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R`.
   - **Si se omite:** Apretar `R` normal o brevemente puede disparar doble recarga o un bucle de reinicios hasta soltar la tecla.

2. **[DONE] El generador de terreno trata el contenedor `Rings` (en 0,0,0) como si fuera un aro** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L106-114`)
   - **Qué es:** Al iniciar, `ProceduralTerrain` busca todos los aros para excavar un cañón despejado a lo largo del recorrido.
   - **Problema:** `root.find_children("*Ring*", "Node3D", true, false)` también captura el nodo padre `Rings` (que está en `(0, 0, 0)`) y cualquier nodo futuro que contenga `"Ring"` en su nombre. Como `'R' < 'S'`, ordena `Rings` como índice 0 antes de `SM_Prop_Plane_Ring_01`.
   - **Fix:** Buscar el contenedor `Rings` y tomar sus hijos (igual que `RingCircuitManager`), o filtrar con `if node is RingCheckpoint:`.
   - **Si se omite:** Si se mueve el contenedor `Rings` o se agrega cualquier nodo con `"Ring"` en el nombre (como efectos o spawners), el terreno excavará cañones falsos hacia esas coordenadas.

3. **[DONE] El cartel de choque tapa la barra superior de tiempo y aros** (`Assets/NACHITEN/scripts/plane_controller.gd:L340-344`, `Assets/NACHITEN/scripts/ring_circuit_manager.gd:L309-313`)
   - **Qué es:** Al chocar el avión, `_show_crash_hud()` muestra el cartel `"¡TE LA PUSISTE!"` arriba en el centro.
   - **Problema:** `TopBar` ocupa `Y = 12..56`, pero `CrashBanner` se posiciona en `Y = 24..164` (`PRESET_CENTER_TOP`), dibujándose justo encima del contador de aros y tiempo. (`CircuitEndBanner` sí usa `Y = 84` para evitarlo.)
   - **Fix:** Cambiar `panel.position = Vector2(-180, 84)` en `_show_crash_hud()`. Una línea.
   - **Si se omite:** Al estrellarse, el jugador no puede leer cuántos aros le faltaban ni cuánto tiempo llevaba.

4. **[DONE] El límite de cabeceo puede trabar el avión mirando verticalmente** (`Assets/NACHITEN/scripts/plane_controller.gd:L251-271`)
   - **Qué es:** `_process_steering()` limita el cabeceo a `max_pitch_angle` (80°) y luego nivela las alas con el horizonte.
   - **Problema:** Si una caída fuerte de FPS empuja `fwd` a quedar vertical (`fwd.x == 0` y `fwd.z == 0`), `Vector2(fwd.x, fwd.z).normalized()` devuelve `(0, 0)` y `fwd` queda `(0, ±1, 0)`. En la línea 268 `absf(forward.y) < 0.999` da falso, saltándose el auto-leveling y dejando el avión clavado en vertical.
   - **Fix:** Si `Vector2(fwd.x, fwd.z).length_squared() < 0.0001`, usar la dirección horizontal previa del avión (o `Vector2(0, 1)`) antes de escalar por `horiz_len`.
   - **Si se omite:** Un tirón de framerate mientras se pica fuerte puede bloquear la orientación del avión.

---

## Should fix

5. **[DONE] Faltan pruebas de fin de circuito, fuera de límites y cámara de choque** (`scripts/test_smoke.gd:L64-84`)
   - **Qué es:** El smoke test headless valida terreno, aros, boost básico y `explode()`.
   - **Problema:** No prueba completar los 20 aros (`WON`), quedarse sin tiempo (`LOST_TIME`), guardar/cargar récord en `ConfigFile`, ni disparar choque por límites del mapa (`_check_map_bounds()`) ni `SmoothCamera.on_target_destroyed()`. Además, el test sale con `WARNING: 2 ObjectDB instances were leaked at exit` porque llama a `quit(0)` en el mismo frame de `queue_free()`.
   - **Fix:** Agregar 2-3 aserciones en `test_smoke.gd` para el último aro, expiración de tiempo y límites del mapa, y esperar un frame tras `queue_free()` antes de `quit(0)`.
   - **Si se omite:** Regresiones en la pantalla de victoria/derrota o en los límites del mapa pasan sin detectarse hasta probar jugando a mano.

6. **[DONE] Generación inicial del terreno hace ~4.4M iteraciones y 580 arrays pequeños** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L148-157, L271-294`)
   - **Qué es:** `generate_terrain()` precalcula una grilla de `380 x 580` (220,400 puntos) evaluando `get_height_at()` en cada vértice.
   - **Problema:** En el primer arranque (antes de poblar `_terrain_cache`), cada punto recorre hasta 19 segmentos de aros y `heights` aloca 580 `PackedFloat32Array` separados.
   - **Fix:** Usar un único `PackedFloat32Array` plano de tamaño `res_x * res_z` (que además sirve directo para `HeightMapShape3D.map_data` sin copiarlo de nuevo en las líneas 218-226).
   - **Si se omite:** El primer arranque de la escena tarda más de lo necesario en CPU y hace alocaciones evitables.

7. **[DONE] Rama duplicada para 1 aro vs N aros en `get_height_at()`** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L260-294`)
   - **Qué es:** El cálculo de suavizado cúbico del cañón alrededor de los aros.
   - **Problema:** Los bloques `if count == 1:` y `else:` duplican la misma fórmula de `ring_factor`, `max_allowed` y `lerpf`.
   - **Fix:** Tratar 1 solo aro como un segmento degenerado `(p0, p0)` en el mismo bucle o extraer un helper local. Ahorra ~10 líneas.
   - **Si se omite:** Cualquier ajuste futuro al radio o despeje (`rp.y - 14.0`) hay que hacerlo en dos lugares.

8. **[DONE] Propiedad `bounds_min.y = -50.0` muerta en `PlaneController`** (`Assets/NACHITEN/scripts/plane_controller.gd:L72, L552-558`)
   - **Qué es:** Límite inferior del mapa exportado en el inspector.
   - **Problema:** Nunca puede alcanzarse porque `_process_movement()` (`L287`) destruye el avión en `global_position.y <= 0.4`, y `_check_map_bounds()` ni siquiera la incluye en `dist_to_edge`.
   - **Fix:** Ajustar `bounds_min.y` a `0.0` (o quitar la comprobación `p.y < bounds_min.y` que ya cubre el piso).
   - **Si se omite:** Queda un parámetro editable en el inspector que engaña sobre dónde está el límite inferior real.

---

## Nice to have

9. **[DONE] Boilerplate repetido de UI y síntesis WAV entre `PlaneController` y `RingCircuitManager`** (`Assets/NACHITEN/scripts/plane_controller.gd:L334-534, L581-611`, `Assets/NACHITEN/scripts/ring_circuit_manager.gd:L303-433, L482-509`)
   - **Qué es:** Ambos scripts construyen paneles `StyleBoxFlat`, `Label` con contorno y buffers `AudioStreamWAV` de 16 bits a 44.1 kHz desde cero.
   - **Problema:** Si se cambia el estilo visual del HUD o el formato de audio, hay que editar código casi idéntico en dos archivos.
   - **Fix:** No hace falta crear capas nuevas; si vuelven a tocarse, unificar la creación de labels/paneles en un pequeño helper compartido.
   - **Si se omite:** Solo añade ~40-60 líneas extra de lectura y mantenimiento.

---

**Verdict:** Sano en lo principal (el smoke test headless pasa), pero conviene corregir primero el reinicio con `[R]` (#1), el filtro de aros en `ProceduralTerrain` (#2) y el solapamiento del cartel de choque (#3).

**Lean:** -50 lines, -0 dependencies possible.

**Not checked:** Ejecución interactiva con ventana/GPU (shaders en vivo, audio real y colisiones jugando con teclado), escenas de ejemplo de terceros en `Assets/Synty/` (sin código propio) y el binario exportado `build/windows/PlaneGame.exe`.
