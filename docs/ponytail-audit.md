# Ponytail Audit Report

**Date:** 2026-11-30  
**What this repo does:** A 3D arcade flight prototype built in Godot 4.7 (Forward Plus). The player flies a stunt plane through floating rings over procedural mountains and breaks into 30 physics debris pieces with a fireball shader on crash.  
**Assumed load:** One player running the desktop game locally at 60 FPS (one plane, one terrain generated at scene load).

---

## Must fix

_None remaining._ All 5 must-fix items from this audit were resolved and moved to [Fixed (Already resolved)](#fixed-already-resolved).

---

## Should fix

_None remaining._ All 6 should-fix items from this audit were resolved and moved to [Fixed (Already resolved)](#fixed-already-resolved).

---

## Nice to have

_None remaining._ All 3 nice-to-have items from this audit were resolved and moved to [Fixed (Already resolved)](#fixed-already-resolved).

---

**Verdict:** All audit items (**#1–#22**, including must-fix, should-fix, and nice-to-have) are resolved.  
**Lean:** ~10 lines to delete (`low_poly_shading`, `MeshCollider`, duplicate key checks), plus unused Synty/FBX/depren cleanup.  
**Not checked:** Binary `.blend`/`.fbx` contents (`SM_Veh_Plane_Stunt_01.blend`), third-party `Assets/Synty/PolygonStarter/` scenes/materials, and live Godot runtime execution in this pass.

---

## Fixed (Already resolved)

1. **`explosion_speed` in `PlaneController` silently overwrites `PlaneDestruction`** (`Assets/NACHITEN/scripts/plane_controller.gd`, `Assets/NACHITEN/scripts/plane_destruction.gd:L9`) — **Fixed**
   - **What this is:** Both `PlaneController` and `PlaneDestruction` exported `explosion_speed` for crash slow-motion tuning.
   - **Problem:** `PlaneController` overwrote `_destruction.explosion_speed` in `_ready()` and `_on_crash()`, ignoring Inspector edits on `PlaneDestruction`.
   - **Fix applied:** Removed `explosion_speed` and its assignments from `plane_controller.gd` so `PlaneDestruction` is the single source of truth.

2. **`lerp(..., rate * delta)` can overshoot on frame hitches** (`Assets/NACHITEN/scripts/plane_controller.gd:L135,L157-158,L289`) — **Fixed**
   - **What this is:** Smooths plane speed, pitch, yaw, and wing bank every physics frame.
   - **Problem:** Passing `rate * delta` directly to `lerp()` could exceed `1.0` on lag spikes and overshoot target limits.
   - **Fix applied:** Replaced all four calls with framerate-independent `1.0 - exp(-rate * delta)`.

3. **`get_height_at` can produce `NaN` if noise drops below `-1.0`** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L197`) — **Fixed**
   - **What this is:** Converts 2D `FastNoiseLite` noise into terrain elevation using `pow(norm, 1.4)`.
   - **Problem:** Unclamped `norm` could go slightly negative and produce `NaN` from `pow(negative, 1.4)`.
   - **Fix applied:** Clamped `norm` via `clampf((n + 1.0) * 0.5, 0.0, 1.0)` before `pow()`.

4. **`SmoothCamera._ready` crashes if `current_scene` is `null`** (`Assets/NACHITEN/scripts/smooth_camera.gd:L46-50`) — **Fixed**
   - **What this is:** Automatically finds `PlayerPlane` when `target` is not assigned in the Inspector.
   - **Problem:** Called `get_tree().current_scene.find_child(...)` without checking if `current_scene` was `null`.
   - **Fix applied:** Fell back to `get_parent()` when `current_scene` is `null` and guarded `find_child` with `if root:`.

5. **`_collect_ring_positions` misses rings inside a parent folder node** (`Assets/NACHITEN/scripts/procedural_terrain.gd:L88-92`) — **Fixed**
   - **What this is:** Scans the scene for ring nodes so the terrain carves a clear canyon around them.
   - **Problem:** Only looped over direct children of `root`, missing rings grouped inside container nodes.
   - **Fix applied:** Switched to `root.find_children("*Ring*", "Node3D", true, false)`.

6. **Pressing `R` freezes the game to rebuild 439,000 static terrain triangles** (`Assets/NACHITEN/scripts/procedural_terrain.gd`) — **Fixed**
   - **What this is:** Builds the `380 × 580` terrain mesh and `HeightMapShape3D` collider on scene load.
   - **Problem:** `reload_current_scene()` rebuilt the unchanged terrain every retry, and `get_height_at` previously called `sqrt()` on every vertex.
   - **Fix applied:** `d_sq < r_clear_sq` squared-distance check was already applied in `get_height_at`; added a static `_terrain_cache` in `procedural_terrain.gd` so runtime retries reuse the built `ArrayMesh` and `HeightMapShape3D`.

7. **No automated tests for flight, terrain math, or crash physics** (`scripts/test_smoke.gd`) — **Fixed**
   - **What this is:** Headless Godot smoke test suite.
   - **Problem:** Terrain normals, `NaN` clamping, ring clearance, boost math, and `explode()` physics had no automated check.
   - **Fix applied:** Added `scripts/test_smoke.gd` verifying terrain normals (`y > 0`), no `NaN` heights, ring clearance, terrain cache hit, `PlaneController` boost math, and `PlaneDestruction.explode()`.

8. **Export packs unused Synty assets and ring uses wrong path case** (`export_presets.cfg`, `Assets/NACHITEN/scenes/SM_Prop_Plane_Ring_01.tscn`) — **Fixed**
   - **What this is:** Windows export filter, ring mesh path case, and unused legacy files.
   - **Problem:** `export_filter="all_resources"` bundled unused assets, unused `.fbx`/`.depren` files remained in the repo, and `SM_Prop_Plane_Ring_01.tscn` previously used `res://assets/`.
   - **Fix applied:** `res://Assets/` in `SM_Prop_Plane_Ring_01.tscn` was already fixed; updated `export_filter="scenes"` in `export_presets.cfg` and deleted `SM_Veh_Plane_Stunt_01.fbx`, `.fbx.import`, and `unidot_asset_database.res.depren`.

9. **Dead options and leftovers from earlier refactors** (`Assets/NACHITEN/scripts/procedural_terrain.gd`, `Assets/NACHITEN/scripts/plane_controller.gd`) — **Fixed**
   - **What this is:** Unused `low_poly_shading` export and `MeshCollider` lookup.
   - **Problem:** Dead toggle in the Inspector and obsolete collider lookup.
   - **Fix applied:** Removed `low_poly_shading` from `procedural_terrain.gd` and the `MeshCollider` block from `plane_controller.gd`.

10. **Hardcoded keys duplicate and override `InputMap` actions** (`Assets/NACHITEN/scripts/plane_controller.gd`) — **Fixed**
    - **What this is:** Flight input polling in `_process_speed()` and `_process_steering()`.
    - **Problem:** Duplicate `Input.is_physical_key_pressed(...)` checks prevented clean `InputMap` remapping.
    - **Fix applied:** Removed redundant `is_physical_key_pressed` checks so controls read exclusively from `InputMap` actions.

11. **Fallback material assignment on plane parts is non-recursive** (`Assets/NACHITEN/scripts/plane_controller.gd`) — **Fixed**
    - **What this is:** Applies `PolygonStarter_Mat_Plane_01_mat.tres` to plane mesh parts without an override material.
    - **Problem:** Direct `get_children()` loop missed nested mesh parts in the `.blend` hierarchy.
    - **Fix applied:** Extracted recursive `_apply_fallback_material_recursive()` helper.

12. **Shared `PhysicsMaterial` allocated 30 times per crash** (`Assets/NACHITEN/scripts/plane_destruction.gd`) — **Fixed**
    - **What this is:** Shared bounce/friction `PhysicsMaterial` for debris `RigidBody3D` pieces.
    - **Problem:** `_create_debris_part()` allocated a new `PhysicsMaterial` per piece.
    - **Fix applied:** Created `_debris_physics_material` once in `_ready()` and reused it across all debris parts.

13. **`MeshNode.name` cache key assumes unique names across the hierarchy** (`Assets/NACHITEN/scripts/plane_destruction.gd`) — **Fixed**
    - **What this is:** Caches `BoxShape3D` collision shapes per plane mesh part.
    - **Problem:** Keying by `mesh_node.name` could collide if two nested sub-meshes shared a name.
    - **Fix applied:** Keyed `_cached_shapes` by `mesh_node.get_instance_id()`.

14. **`project.godot` still named `"Polygon_Starter"`** (`project.godot:L17`) — **Fixed**
    - **What this is:** Window title / application name in `project.godot`.
    - **Problem:** Previously showed `"Polygon_Starter"` when run from the editor.
    - **Fix applied:** Already updated to `config/name="PlaneGame"`.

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
