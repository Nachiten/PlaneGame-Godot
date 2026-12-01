# Flujo Blender → Godot 4 (`SM_Veh_Plane_Stunt_01`)

Cómo editar/cortar el avión en **Blender** y actualizarlo en **Godot 4.7**.

## 1. Dónde está el modelo y cómo se carga
- **Fuente activa:** [SM_Veh_Plane_Stunt_01.blend](file:///C:/Repos%20Godot/PlaneGame/Assets/NACHITEN/models/SM_Veh_Plane_Stunt_01.blend).
- [plane_scene.tscn](file:///C:/Repos%20Godot/PlaneGame/Assets/NACHITEN/scenes/plane_scene.tscn) instancia el `.blend` directamente bajo `PlayerPlane/SM_Veh_Plane_Stunt_01` (no usa una escena intermedia).
- **No tocar `Assets/Synty/`:** los assets base de Synty quedan intactos; todo lo editado va en `Assets/NACHITEN/`.
- **No tocar `.godot/imported/`:** Godot compila ahí el `.blend` automáticamente al guardar (`Ctrl+S`).

> Si Godot no re-importa el `.blend` solo, configurá la ruta de `blender.exe` en **Editor → Editor Settings → FileSystem → Import → Blender**.

## 2. Reglas al agregar o cortar piezas en Blender
1. **Convención de nombres (para masas y tracking en `plane_destruction.gd`):**
   - `SM_Veh_Plane_Stunt_01` (exacto) o con `"fuselage"` / `"body"`: fuselaje principal (`12 kg`, seguido por la cámara de choque).
   - `"wing"`: `7 kg` | `"tail"`: `5 kg` | `"wheel"` / `"prop"`: `4.5 kg` | `"flap"`: `3 kg` | `"glass"`: `2 kg` | resto: `4 kg`.
   - Mantener `SM_Veh_Plane_Stunt_01_Prop` para que siga girando la hélice.
2. **Orientación y escala:** El avión mira hacia `+Z` en Godot. El `.blend` usa escala `0.01` (cm); no hace falta aplicar escala si conservás la del modelo, `plane_destruction.gd` ya escala el collider y la malla visual.
3. **Materiales:** [plane_controller.gd](file:///C:/Repos%20Godot/PlaneGame/Assets/NACHITEN/scripts/plane_controller.gd) asigna automáticamente `PolygonStarter_Mat_Plane_01_mat.tres` a cualquier pieza nueva sin material override (solo `Glass` lleva su override en `plane_scene.tscn`).

## 3. Cómo lo usa `plane_destruction.gd`
Al chocar, [plane_destruction.gd](file:///C:/Repos%20Godot/PlaneGame/Assets/NACHITEN/scripts/plane_destruction.gd):
1. Recorre todos los `MeshInstance3D` hijos de `SM_Veh_Plane_Stunt_01` y oculta el modelo original.
2. Crea un `RigidBody3D` por pieza con `BoxShape3D` ajustado a su `AABB` y `center_of_mass` centrado automáticamente en la geometría.
3. Aplica impulso explosivo, inercia hacia adelante (sin componente `-Y`) y rotación aleatoria.

**Resumen:** cortás en Blender, guardás el `.blend` (`Ctrl+S`), y Godot actualiza el vuelo, los materiales y las piezas de la explosión sin tocar código.
