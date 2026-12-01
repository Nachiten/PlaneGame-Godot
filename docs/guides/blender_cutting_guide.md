# Guía Rápida: Cortar y Cerrar Mallas en Blender

Atajos mínimos para separar una pieza del avión en Blender y dejarla lista para Godot.

## Atajos clave
- `Tab`: cambiar entre *Object Mode* y *Edit Mode*.
- `1` / `2` / `3`: seleccionar Vértices (`1`), Bordes (`2`) o Caras (`3`).
- `Z`: cambiar vista (*Wireframe* para seleccionar atravesando el modelo, *Solid* para ver normal).
- `B` / `C` / `L`: selección por caja (`B`), brocha (`C`) o pieza conectada (`L`).
- `P`: separar selección en objeto nuevo (*Selection*).
- `Alt + Click Izq`: seleccionar todo el borde de un agujero (*Edge Loop*).
- `F`: cerrar el agujero con una cara nueva (*Fill*).
- `Ctrl + T`: triangular la cara nueva.
- `Alt + P`: desvincular padre (*Clear and Keep Transformation*).

## Pasos para cortar una pieza
1. **Seleccionar (`Edit Mode`):** seleccioná el objeto → `Tab` → `3` (Caras). Marcá la zona con `B` (caja en *Wireframe*) o `C` (brocha).
2. **Separar:** `P` → **Selection** → `Tab` para volver a *Object Mode*.
3. **Tapar huecos en ambas piezas:** en cada pieza por separado, `Tab` → `2` (Bordes) → `Alt + Click Izq` en el borde abierto → `F` para cerrar la tapa. *(Si es muy irregular o N-Gon, presioná `Ctrl + T` para triangular).*
4. **Ordenar jerarquía y nombre (`Object Mode`):**
   - Si quedó emparentada al objeto original: `Alt + P` → **Clear and Keep Transformation**.
   - *(Opcional)* Click derecho → **Set Origin → Origin to Geometry** (aunque `plane_destruction.gd` igual centra el `center_of_mass` por AABB).
   - Renombrá la pieza en el Outliner siguiendo la convención de `blender_godot_workflow.md` (ej. `SM_Veh_Plane_Stunt_01_Wing_L_01`).

Guardá con `Ctrl + S` y Godot re-importa el `.blend` automáticamente.
