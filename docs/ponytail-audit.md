# Ponytail Audit Report

**Date:** 2026-11-30  
**What this repo does:** A 3D arcade flight prototype built in Godot 4.7 (Forward Plus). The player flies a stunt plane through floating rings over procedural mountains and breaks into 30 physics debris pieces with a fireball shader on crash.  
**Assumed load:** One player running the desktop game locally at 60 FPS (one plane, one terrain generated at scene load).

---

## Must fix

1. **`explosion_speed` in `PlaneController` silently overwrites `PlaneDestruction`** (`Assets/NACHITEN/scripts/plane_controller.gd:L45,L78,L223`, `Assets/NACHITEN/scripts/plane_destruction.gd:L9`)
   - **What this is:** Both `PlaneController` and `PlaneDestruction` export `explosion_speed` so you can tune crash slow-motion in the Godot Inspector.
   - **Problem:** `PlaneController` copies its own `explosion_speed` onto `PlaneDestruction` in `_ready()` and `_on_crash()`. If you edit `explosion_speed` on the `PlaneDestruction` node in the Inspector, `PlaneController` silently resets it to `1.0` at runtime.
   - **Fix:** Remove `explosion_speed` from `PlaneController` and read it from `_destruction` (or remove the export from `PlaneDestruction`), so only one node owns the setting.
   - **If we skip it:** Tuning `PlaneDestruction.explosion_speed` in the Inspector has no effect in game.

2. **`lerp(..., rate * delta)` can overshoot on frame hitches** (`Assets/NACHITEN/scripts/plane_controller.gd:L141,L163-164,L296`)
   - **What this is:** Smooths plane speed, pitch, yaw, and wing bank every physics frame.
   - **Problem:** It passes `rate * delta` directly to `lerp()`. If a frame hitch makes `delta > 0.25s` (with `rotation_lerp = 4.0` or `bank_lerp = 5.0`), `rate * delta` exceeds `1.0` and `lerp()` overshoots past `max_speed`, `min_speed`, or max input. `smooth_camera.gd` already avoids this using `1.0 - exp(-speed * delta)`.
   - **Fix:** Replace `lerp(a, b, rate * delta)` with `lerp(a, b, 1.0 - exp(-rate * delta))` on those four lines.
   - **If we skip it:** Any lag spike can briefly push the plane past `max_speed` or invert steering smoothing.

3. **`get_height_at` can produce `NaN` if noise drops below `-1.0`** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L197-199`)
   - **What this is:** Converts 2D `FastNoiseLite` noise into terrain elevation using `pow(norm, 1.4)`.
   - **Problem:** `norm` is computed as `(n + 1.0) * 0.5` without clamping. If fractal FBM noise returns a value slightly below `-1.0`, `norm` is negative and `pow(negative, 1.4)` returns `NaN` (Not a Number), corrupting mesh vertices and `HeightMapShape3D` collision.
   - **Fix:** Clamp `norm` before `pow`: `var norm: float = clampf((n + 1.0) * 0.5, 0.0, 1.0)`.
   - **If we skip it:** Changing noise octaves or seed can create invisible terrain holes and broken physics collisions.

4. **`SmoothCamera._ready` crashes if `current_scene` is `null`** (`Assets/NACHITEN/scripts/smooth_camera.gd:L47-48`)
   - **What this is:** Automatically finds `PlayerPlane` when `target` is not assigned in the Inspector.
   - **Problem:** It calls `get_tree().current_scene.find_child(...)` without checking if `current_scene` exists. Instancing `plane_scene.tscn` inside a wrapper scene or test harness before `current_scene` is set throws a null-reference error.
   - **Fix:** Use `var root := get_tree().current_scene if get_tree().current_scene else get_parent()` (matching `procedural_terrain.gd:L88`) and check `if root:` before calling `find_child`.
   - **If we skip it:** Running `plane_scene.tscn` as a sub-scene crashes on load.

5. **`_collect_ring_positions` misses rings inside a parent folder node** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L86-93`)
   - **What this is:** Scans the scene for ring nodes so the terrain carves a clear canyon around them.
   - **Problem:** It only loops over `root.get_children()` (direct children of the scene root). If rings are grouped under a `Rings` container node, it finds zero rings and mountains can bury the course.
   - **Fix:** Use `root.find_children("*Ring*", "Node3D", true, false)` so nested rings are found too.
   - **If we skip it:** Organizing rings into a container node silently disables mountain carving around them.

---

## Should fix

6. **Pressing `R` freezes the game to rebuild 439,000 static terrain triangles** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L13,L97-218`, `Assets/NACHITEN/scripts/plane_controller.gd:L98-99`)
   - **What this is:** Builds a `380 × 580` grid (`220,400` height samples, `1,316,646` unindexed vertices) and physics heightmap on the main thread when the scene loads.
   - **Problem:** Every retry calls `reload_current_scene()`, destroying the unchanged terrain and re-running ~`1.98M` `Vector2.length()` square-root checks in GDScript (9 rings × `220,400` points).
   - **Fix:** Reset the plane, camera, and debris in place instead of reloading the scene (or cache the built `ArrayMesh` and `HeightMapShape3D`), and compare `length_squared()` against `ring_clear_radius * ring_clear_radius` before calling `sqrt`.
   - **If we skip it:** Startup, every `R` retry, and any new rings stall the game for seconds.

7. **No automated tests for flight, terrain math, or crash physics** (`Assets/NACHITEN/scripts/`)
   - **What this is:** The scripts holding all flight, geometry, and physics-destruction logic have no test suite.
   - **Problem:** Risky math—terrain normals, `NaN` clamping, ring clearance, pitch clamping, and debris collider/velocity setup—can break silently when exports or scene trees change.
   - **Fix:** Add one small headless Godot test script that checks generated mountain normals have `y > 0`, no `NaN` heights, ring clearance, and `explode()` returns the fuselage with non-negative `Y` velocity and valid colliders.
   - **If we skip it:** Future edits to the terrain or plane model can silently break lighting or crash physics again.

8. **Export packs unused Synty assets and ring uses wrong path case** (`export_presets.cfg:L9`, `Assets/NACHITEN/scenes/SM_Prop_Plane_Ring_01.tscn:L3`)
   - **What this is:** The Windows export setup and the ring scene's mesh reference.
   - **Problem:** `export_filter="all_resources"` bundles hundreds of unused Synty characters, weapons, demo scenes, `.bak` files, and the unused `SM_Veh_Plane_Stunt_01.fbx` into `PlaneGame.exe`. Also, `SM_Prop_Plane_Ring_01.tscn` points to lowercase `res://assets/...` while the folder is `Assets/`, which breaks path fallback in case-sensitive `.pck` packages and on Linux/macOS.
   - **Fix:** Change `export_filter` to `"scenes"`, delete unused `SM_Veh_Plane_Stunt_01.fbx` and `unidot_asset_database.res.depren`, and fix `res://assets/` to `res://Assets/`.
   - **If we skip it:** Exported builds carry megabytes of dead files, and ring loading is fragile outside the Windows editor.

9. **Dead options and leftovers from earlier refactors** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L35`, `Assets/NACHITEN/scripts/plane_controller.gd:L90-93`)
   - **What this is:** Inspector toggles and defensive lookups left behind after earlier changes.
   - **Problem:** `low_poly_shading` in `procedural_terrain.gd` is never read (toggling it in the Inspector does nothing), and the `MeshCollider` lookup in `plane_controller.gd` targets a collider name from an older model setup.
   - **Fix:** Delete `low_poly_shading` (or implement indexed smooth normals when `false`) and remove the `MeshCollider` block if the `.blend` no longer ships one.
   - **If we skip it:** Tweaking unused Inspector settings wastes time.

10. **Hardcoded keys duplicate and override `InputMap` actions** (`Assets/NACHITEN/scripts/plane_controller.gd:L109-160`)
    - **What this is:** Reads flight controls after registering actions in Godot's `InputMap`.
    - **Problem:** `_process_speed()` and `_process_steering()` check both `Input.is_action_pressed(...)` and `Input.is_physical_key_pressed(...)` for the exact same keys, so remapping keys in Project Settings cannot stop the hardcoded keys from firing.
    - **Fix:** Keep `_setup_input_actions()` and remove the extra `or Input.is_physical_key_pressed(...)` checks.
    - **If we skip it:** Changing controls requires editing two places and breaks custom key remapping.

11. **Fallback material assignment on plane parts is non-recursive** (`Assets/NACHITEN/scripts/plane_controller.gd:L83-87`)
    - **What this is:** Applies `PolygonStarter_Mat_Plane_01_mat.tres` to any plane mesh part without an override material.
    - **Problem:** `plane_controller.gd` loops over `_visual_mesh.get_children()` (direct children only), while `plane_destruction.gd:L52-56` walks the hierarchy recursively. Nested mesh parts in the 30-part `.blend` model will miss the fallback material during flight.
    - **Fix:** Walk `_visual_mesh` recursively when applying the fallback material.
    - **If we skip it:** Nested plane parts appear with default/untextured materials in flight.

---

## Nice to have

12. **Shared `PhysicsMaterial` allocated 30 times per crash** (`Assets/NACHITEN/scripts/plane_destruction.gd:L166-169`)
    - **What this is:** Creates a `PhysicsMaterial` (`bounce = 0.08`, `friction = 0.80`) for every debris `RigidBody3D`.
    - **Problem:** `_create_debris_part()` allocates a new identical `PhysicsMaterial` for each piece (~30 allocations on the crash frame).
    - **Fix:** Create one `_debris_physics_material` in `_ready()` and reuse it across all debris parts.
    - **If we skip it:** Minor extra allocation on the crash frame.

13. **`MeshNode.name` cache key assumes unique names across the hierarchy** (`Assets/NACHITEN/scripts/plane_destruction.gd:L72,L210`)
    - **What this is:** Caches `BoxShape3D` collision shapes in `_cached_shapes` keyed by `mesh_node.name`.
    - **Problem:** If two nested Blender sub-meshes share a node name, the second reuses the first part's box size.
    - **Fix:** Key `_cached_shapes` by `mesh_node.get_instance_id()` instead of `mesh_node.name`.
    - **If we skip it:** Duplicate sub-mesh names get wrong debris collider sizes.

14. **`project.godot` still named `"Polygon_Starter"`** (`project.godot:L17`, `export_presets.cfg:L30`)
    - **What this is:** `project.godot` sets `config/name="Polygon_Starter"`, while `export_presets.cfg` uses `"PlaneGame"`.
    - **Problem:** Running from the editor shows `"Polygon_Starter"` in the window title.
    - **Fix:** Update `config/name="PlaneGame"` in `project.godot`.
    - **If we skip it:** Window title shows the asset pack name instead of the game name.

---

**Verdict:** Core crash & terrain bugs from the first pass are fixed; fix **#1–#5** (`explosion_speed` overwrite, `lerp` overshoot, `NaN` noise clamp, and camera/ring lookups) next.  
**Lean:** ~15 lines to delete (`explosion_speed` duplication, `low_poly_shading`, `MeshCollider`, duplicate key checks), plus unused Synty/FBX/depren cleanup.  
**Not checked:** Binary `.blend`/`.fbx` contents (`SM_Veh_Plane_Stunt_01.blend`), third-party `Assets/Synty/PolygonStarter/` scenes/materials, and live Godot runtime execution in this pass.

---

## Fixed (Already resolved)

15. **Mountain normals point underground, breaking snow and sunlight** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L146-152`, `Assets/NACHITEN/shaders/mountain_terrain.gdshader:L29-51`) — **Fixed**
    - **What this is:** Builds the surface normal for each generated mountain triangle.
    - **Problem:** Both cross products gave a negative `y` value, pointing every triangle normal into the earth.
    - **Fix applied:** Swapped the two vectors in both cross products; verified all 1,316,646 normals have `y > 0`.

16. **Crash camera flips 180 degrees through the explosion** (`Assets/NACHITEN/scripts/smooth_camera.gd:L100-111`) — **Fixed**
    - **What this is:** Pulls the camera back after a crash for a wide view of the wreckage.
    - **Problem:** Overwriting `_crash_away_dir` with `drift.normalized()` flipped the camera ahead of the debris through the fireball and terrain.
    - **Fix applied:** Removed the `drift` overwrite so the camera keeps the initial `_crash_away_dir` set in `on_target_destroyed`.

17. **Debris fade-out runs one piece at a time and scales physics bodies to zero** (`Assets/NACHITEN/scripts/plane_destruction.gd`) — **Fixed**
    - **What this is:** Faded out and deleted crash debris after impact.
    - **Problem:** Missing `set_parallel(true)` shrank pieces sequentially and scaling `RigidBody3D` to `Vector3.ZERO` broke colliders.
    - **Fix applied:** Removed the broken sequential `RigidBody3D` fade-out and leftover dead properties (`debris_mutual_collision_delay`, `spawned_rbs`, `plane_destroyed`).

18. **Turning off the debug HUD disables the Game Over screen** (`Assets/NACHITEN/scripts/plane_controller.gd:L235-285`) — **Fixed**
    - **What this is:** Shows the crash banner telling the player to press `R` to fly again.
    - **Problem:** `_show_crash_hud()` returned early when `show_debug_hud` was `false`.
    - **Fix applied:** Created a `CanvasLayer` on demand inside `_show_crash_hud()` when `_debug_hud_layer` is `null`.

19. **Crash camera follows the left wing instead of the fuselage** (`Assets/NACHITEN/scripts/plane_destruction.gd:L136-138`) — **Fixed**
    - **What this is:** Picks `main_fuselage_rb` for the crash camera to watch.
    - **Problem:** Substring matching `"sm_veh_plane_stunt_01" in ...` matched every child part until the last wing.
    - **Fix applied:** Matched the exact name: `part_lower == "sm_veh_plane_stunt_01" or "fuselage" in part_lower`.

20. **Debris anti-burying fix never lifts the debris (plus 100× `.blend` scale bug)** (`Assets/NACHITEN/scripts/plane_destruction.gd:L72-78,L154-226`) — **Fixed**
    - **What this is:** Spawns plane pieces clear of the terrain collider at their real world size.
    - **Problem:** Pieces spawned buried at crash height and `RigidBody3D` reset the `0.01` `.blend` scale to `1.0`.
    - **Fix applied:** Set `debris_container.top_level = true`, raised each `RigidBody3D` by `+1.5` on `Y`, orthonormalized the `RigidBody3D` basis, and applied `mesh_scale` to `Visual`, `BoxShape3D`, and `center_of_mass`.

21. **Ring 5 is 3.4 km off course and all 9 rings link to a missing node** (`Assets/NACHITEN/scenes/plane_scene.tscn:L56-99`) — **Fixed**
    - **What this is:** The 9 flight rings placed in the main level scene.
    - **Problem:** `SM_Prop_Plane_Ring_05` was at `Z = 3595.1` and all 9 rings had `skeleton = NodePath("../../Demo_Objects")`.
    - **Fix applied:** Moved `SM_Prop_Plane_Ring_05` to `(0, 30, 217.3)` and removed `skeleton = NodePath("../../Demo_Objects")` from all 9 rings.

22. **Shader prewarm dummy runs forever and explosion smoke cuts off early** (`Assets/NACHITEN/scripts/plane_destruction.gd:L48`, `Assets/NACHITEN/scripts/explosion_vfx.gd:L71-80`) — **Fixed**
    - **What this is:** Pre-compiles the explosion shader at launch and cleans up the explosion scene after it plays.
    - **Problem:** `ShaderPrewarmDummy` stayed alive for the whole session, and `explosion_vfx.gd` freed itself at `1.3s` before `SmokeDebris` (`1.4s`) finished.
    - **Fix applied:** Freed `dummy` after `0.1s`, and waited for the longest particle lifetime before `queue_free()`.
