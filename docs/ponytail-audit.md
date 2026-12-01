# Ponytail Audit Report

**Date:** 2026-11-30  
**What this repo does:** Single-player 3D flight game built in Godot 4.7. You fly a stunt plane through a course of rings over a generated mountain range, and if you crash, the plane breaks into flying pieces with a fiery explosion.  
**Assumed load:** One player running the desktop game locally at 60 FPS.

> **Status note:** All **Must fix** items (**#1–#7**), plus **#13** and the debris parts of **#11**, are now fixed and verified live in Godot 4.7.2 (including an extra 100× `.blend` scale fix in `plane_destruction.gd`). Findings **#8, #9, #10, #12**, and the non-crash leftovers in **#11** remain open.

---

## Must fix

1. **Mountain normals point underground, breaking snow and sunlight** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L146-152`, `Assets/NACHITEN/shaders/mountain_terrain.gdshader:L29-51`) — **Fixed**
   - **What this is:** Builds the surface normal (an arrow showing which way each ground triangle faces) for the generated mountains.
   - **Problem:** Both cross products (`(p10 - p00).cross(p11 - p00)` and `(p11 - p00).cross(p01 - p00)`) always gave a negative `y` value, so every triangle normal pointed straight down into the earth.
   - **Fix applied:** Swapped the two vectors in both cross products: `(p11 - p00).cross(p10 - p00).normalized()` and `(p01 - p00).cross(p11 - p00).normalized()`. Verified all 1,316,646 normals now have `y > 0` (`0.3281..1.0`).
   - **If we skip it:** The whole mountain range stays dark, grey, and snowless no matter how you tune the shader.

2. **Crash camera flips 180 degrees through the explosion** (`Assets/NACHITEN/scripts/smooth_camera.gd:L100-111`) — **Fixed**
   - **What this is:** Pulls the camera back after a crash for a wide view of the wreckage.
   - **Problem:** Once the tracked debris moved 1 meter from the crash point, `_crash_away_dir = drift.normalized()` pointed in the same direction the debris flew instead of behind it, flipping the camera target 24 meters ahead through the fireball and terrain.
   - **Fix applied:** Removed the `drift` overwrite so the camera keeps the initial `_crash_away_dir` set in `on_target_destroyed`.
   - **If we skip it:** Every forward crash snaps the camera across the wreck and can push it inside a mountain.

3. **Debris fade-out runs one piece at a time and scales physics bodies to zero** (`Assets/NACHITEN/scripts/plane_destruction.gd:L148-160`) — **Fixed**
   - **What this is:** Shrinks and deletes crash debris 15 seconds after impact using a tween.
   - **Problem:** `tween.set_parallel(true)` was missing, so pieces shrank sequentially instead of together, and scaling `RigidBody3D` nodes to `Vector3.ZERO` breaks Godot physics colliders.
   - **Fix applied:** Added `set_parallel(true)`, froze each `RigidBody3D`, and tweened each part's `Visual` child mesh `scale` to `Vector3.ZERO`.
   - **If we skip it:** Debris vanishes piece-by-piece over tens of seconds and throws physics errors.

4. **Turning off the debug HUD disables the Game Over screen** (`Assets/NACHITEN/scripts/plane_controller.gd:L230-234`, `L293-299`) — **Fixed**
   - **What this is:** Shows the crash banner telling the player to press `R` to fly again.
   - **Problem:** `_debug_hud_layer` was only created when `show_debug_hud` was `true`, so `_show_crash_hud()` returned early when disabled.
   - **Fix applied:** Created a `CanvasLayer` on demand inside `_show_crash_hud()` when `_debug_hud_layer` is `null` (also moved the banner to top-center with informal Argentine Spanish copy).
   - **If we skip it:** Players in a release build crash with no UI and no hint that `R` restarts the level.

5. **Crash camera follows the left wing instead of the fuselage** (`Assets/NACHITEN/scripts/plane_destruction.gd:L133-139`) — **Fixed**
   - **What this is:** Picks the main plane body (`main_fuselage_rb`) for the crash camera to watch.
   - **Problem:** Checking `"sm_veh_plane_stunt_01" in mesh_node.name.to_lower()` matched every child part of the plane, overwriting `main_fuselage_rb` until the last child (`SM_Veh_Plane_Stunt_01_Wing_L`).
   - **Fix applied:** Matched the exact name: `part_lower == "sm_veh_plane_stunt_01" or "fuselage" in part_lower`.
   - **If we skip it:** After every crash, the camera chases a loose wing instead of the plane body.

6. **Debris anti-burying fix never lifts the debris (plus 100× `.blend` scale bug)** (`Assets/NACHITEN/scripts/plane_destruction.gd:L72-80`, `L171-225`) — **Fixed**
   - **What this is:** Spawns plane pieces clear of the terrain collider at their real world size.
   - **Problem:** `rb.global_transform = mesh_node.global_transform` spawned pieces at the buried crash height while `safe_spawn_origin` was only used as the blast center above them. Live Godot testing also revealed `SM_Veh_Plane_Stunt_01.blend` uses `0.01` scale (cm), which `RigidBody3D` reset to `1.0`, blowing debris and colliders up to 100× size.
   - **Fix applied:** Set `debris_container.top_level = true`, raised each `RigidBody3D` by `+1.5` on `Y`, passed `contact_point` as the blast origin, orthonormalized the `RigidBody3D` basis, and applied `mesh_scale` to `Visual`, `BoxShape3D`, and `center_of_mass`.
   - **If we skip it:** Nose-dive crashes spawn debris inside the mountain collider or at 100× scale.

7. **Ring 5 is 3.4 km off course and all 9 rings link to a missing node** (`Assets/NACHITEN/scenes/plane_scene.tscn:L56-108`) — **Fixed**
   - **What this is:** The 9 flight rings placed in the main level scene.
   - **Problem:** `SM_Prop_Plane_Ring_05` was at `Z = 3595.1` while Ring 4 is at `177.5` and Ring 6 is at `257.2`, putting Ring 5 kilometers away and carving an unwanted hole in the distant mountains. All 9 rings also had `skeleton = NodePath("../../Demo_Objects")` copied from an old demo scene, logging missing-node errors on load.
   - **Fix applied:** Moved `SM_Prop_Plane_Ring_05` to `(0, 30, 217.3)` between Ring 4 and Ring 6, and removed `skeleton = NodePath("../../Demo_Objects")` from all 9 rings.
   - **If we skip it:** Ring 5 is missing from the track and every scene load prints 9 broken-path errors.

---

## Should fix

8. **Pressing `R` freezes the game to rebuild 439,000 static terrain triangles** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L97-218`, `Assets/NACHITEN/scripts/plane_controller.gd:L94`) — **Open**
   - **What this is:** Generates the mountain mesh (`380 × 580` grid = 1.3 million vertices) and physics heightmap when the scene loads.
   - **Problem:** Every retry calls `reload_current_scene()`, destroying the unchanged terrain and re-running ~2 million square-root distance checks in GDScript on the main thread (comparing `.length()` against all 9 rings for every grid point).
   - **Fix:** Reset the plane, camera, and debris in place instead of reloading the scene (or cache the built `ArrayMesh` and `HeightMapShape3D`), and compare `length_squared()` against `ring_clear_radius * ring_clear_radius` before calling `sqrt`.
   - **If we skip it:** Startup and every `R` retry stall the game for seconds.

9. **No automated tests for terrain math or crash setup** (`Assets/NACHITEN/scripts/procedural_terrain.gd`, `Assets/NACHITEN/scripts/plane_destruction.gd`) — **Open**
   - **What this is:** The two scripts holding all 3D geometry and physics-destruction logic.
   - **Problem:** There are no tests committed in the repo, which is why upside-down normals, wrong fuselage tracking, and broken spawn elevation went unnoticed.
   - **Fix:** Add one small headless Godot test script in the repo that checks generated mountain normals have `y > 0`, terrain under rings stays clear, and `explode()` returns the fuselage with valid colliders.
   - **If we skip it:** Future edits to the terrain or plane model can silently break lighting or crash physics again.

10. **Export packs 13.5 MB of unused Synty assets and ring uses wrong path case** (`export_presets.cfg:L9`, `Assets/NACHITEN/scenes/SM_Prop_Plane_Ring_01.tscn:L3`) — **Open**
    - **What this is:** The Windows export setup and the ring scene's mesh reference.
    - **Problem:** `export_filter="all_resources"` bundles hundreds of unused Synty characters, weapons, demo scenes, `.bak` files, and the unused `SM_Veh_Plane_Stunt_01.fbx` into `PlaneGame.exe`. Also, `SM_Prop_Plane_Ring_01.tscn` points to lowercase `res://assets/...` while the folder is `Assets/`, which breaks path fallback in case-sensitive `.pck` packages and on Linux/macOS.
    - **Fix:** Change `export_filter` to `"scenes"`, delete unused `SM_Veh_Plane_Stunt_01.fbx` and `unidot_asset_database.res.depren`, and fix `res://assets/` to `res://Assets/`.
    - **If we skip it:** Exported builds carry megabytes of dead files, and ring loading is fragile outside the Windows editor.

11. **Dead options and leftovers from removed features** (`Assets/NACHITEN/scripts/plane_destruction.gd`, `Assets/NACHITEN/scripts/procedural_terrain.gd:L35`, `Assets/NACHITEN/scripts/plane_controller.gd:L85-88`) — **Partially fixed**
    - **What this is:** Inspector toggles, signals, and helper code left behind after earlier refactors.
    - **Problem:** `debris_mutual_collision_delay`, `spawned_rbs`, and `plane_destroyed` were dead in `plane_destruction.gd` (now removed). Still open: `low_poly_shading` in `procedural_terrain.gd` is never read, and `MeshCollider` lookup in `plane_controller.gd` never matches the `.blend` model.
    - **Fix:** Delete `low_poly_shading` and the `MeshCollider` block.
    - **If we skip it:** Tweaking unused Inspector settings wastes time.

12. **Hardcoded keys duplicate and override InputMap actions** (`Assets/NACHITEN/scripts/plane_controller.gd:L128-155`) — **Open**
    - **What this is:** Reads flight controls after registering actions in Godot's `InputMap`.
    - **Problem:** Each control checks both `Input.is_action_pressed(...)` and `Input.is_physical_key_pressed(...)` for the exact same keys, so remapping keys in Project Settings cannot stop the hardcoded keys from firing.
    - **Fix:** Keep `_setup_input_actions()` and remove the extra `or Input.is_physical_key_pressed(...)` checks.
    - **If we skip it:** Changing controls requires editing two places and breaks custom key remapping.

---

## Nice to have

13. **Shader prewarm dummy runs forever and explosion smoke cuts off early** (`Assets/NACHITEN/scripts/plane_destruction.gd:L45-49`, `Assets/NACHITEN/scripts/explosion_vfx.gd:L71-80`) — **Fixed**
    - **What this is:** Pre-compiles the explosion shader at launch and cleans up the explosion scene after it plays.
    - **Problem:** `ShaderPrewarmDummy` kept a `1000` meter cull margin and ran the 3D noise shader every frame for the whole session; `explosion_vfx.gd` freed itself at `1.3s`, cutting off `SmokeDebris` (`1.4s`).
    - **Fix applied:** Freed `dummy` after `0.1s`, and waited for the longest particle lifetime before `queue_free()`.
    - **If we skip it:** Small wasted GPU work near `(0, 0, 0)` and a slight pop when explosion smoke ends.

---

**Verdict:** Crash & debris issues (#2–#6, #13) are fixed and verified; fix **#1** (upside-down mountain normals) and **#7** (Ring 5 position & missing `skeleton` paths) next.

**Lean:** ~12 lines remaining to delete (`low_poly_shading`, `MeshCollider`, duplicate key checks), plus unused Synty/FBX/depren cleanup.

**Not checked:** Live steep-slope crashes, `R` reload flow, binary models/textures, and third-party scenes under `Assets/Synty/PolygonStarter/`.
