# Cómo probar PlaneGame con 2 instancias en local

Esta guía explica cómo abrir dos ventanas del juego en tu PC para probar el flujo **Host + Cliente** en `127.0.0.1` (sin abrir puertos ni usar otra PC).

---

## Opción A — Desde el Editor de Godot (la más rápida)

1. Abrí el proyecto en **Godot 4.7**.
2. En la barra superior del editor, abrí el menú **Depurar (Debug)** → **Personalizar instancias de ejecución...** (*Customize Run Instances...*).
3. Activá **Habilitar múltiples instancias** (*Enable Multiple Instances*) y poné **2** (o más, hasta 6).
4. Dale **Play (F5)** normalmente: Godot abre **2 ventanas** del juego al mismo tiempo.

---

## Opción B — Desde PowerShell (sin abrir el Editor)

Ejecutá dos veces el binario de Godot apuntando al proyecto (el segundo en segundo plano):

```powershell
cd "C:\Repos Godot\PlaneGame"
Start-Process "C:\Program Files\Godot\Godot_v4.7.2-stable_win64.exe" -ArgumentList "--path", "."
Start-Process "C:\Program Files\Godot\Godot_v4.7.2-stable_win64.exe" -ArgumentList "--path", "."
```

*(Si ya exportaste el `.exe` en `build/windows/PlaneGame.exe`, también podés abrirlo dos veces con doble clic.)*

---

## Cómo probar la conexión (Fase 1 actual)

1. **Ventana 1 (Host):**
   - Escribí un nombre (o dejalo vacío para que genere `PlayerXXXX`).
   - Dejá el puerto en `7777`.
   - Tocá **Crear Partida (Host)**. Vas a pasar al Lobby viendo tu nombre con `(Host)`.
2. **Ventana 2 (Cliente):**
   - Escribí otro nombre (o dejalo vacío).
   - Dejá IP en `127.0.0.1` y puerto en `7777`.
   - Tocá **Unirse**.
3. **Verificación:**
   - En ambas ventanas deberían aparecer los **2 jugadores** en la lista del Lobby.
   - Si cerrás el cliente, desaparece de la lista del Host. Si el Host toca **Salir del Lobby**, el cliente vuelve al menú con `"El host cerró la partida"`.
   - Al tocar **Iniciar Carrera** (solo visible para el Host), ambas ventanas cargan `plane_scene.tscn`.

> **Nota sobre el estado actual (Fase 1):** hoy la conexión y el lobby ya funcionan entre instancias, pero al iniciar la carrera todavía cada ventana vuela su propio avión local sin ver al otro jugador (eso se conecta en la **Fase 2**).

---

## Troubleshooting rápido

- **Windows Defender Firewall:** la primera vez que tocás **Crear Partida (Host)**, Windows puede pedir permiso de red. Aceptá al menos para redes privadas.
- **No conecta en `127.0.0.1`:** revisá que la Ventana 1 ya esté en el Lobby antes de tocar **Unirse** en la Ventana 2, y que ambas tengan el mismo puerto (`7777`).
- **Para probar Singleplayer:** tocá **Singleplayer (Contrarreloj)** en el menú principal; funciona exactamente igual que antes.
