extends CharacterBody3D

signal crashed

## Casual Flight Controller
## Controles:
##   W / Flecha Arriba  → Inclinar hacia abajo (Pitch down / picar)
##   S / Flecha Abajo   → Inclinar hacia arriba (Pitch up / subir)
##   A / Flecha Izq     → Girar a la izquierda (Yaw left)
##   D / Flecha Der     → Girar a la derecha (Yaw right)
##   Shift / Espacio    → Acelerar (Boost)
##   Ctrl               → Frenar (Brake)

# -- Velocidades --
## Velocidad crucero normal (unidades/seg)
@export var base_speed: float = 35.0
## Velocidad máxima acelerando
@export var max_speed: float = 65.0
## Velocidad mínima frenando
@export var min_speed: float = 22.0
## Suavizado de aceleración/frenado
@export var speed_lerp: float = 2.5

# -- Boost / Stamina --
@export_group("Boost")
## Capacidad máxima de la barra de boost
@export var boost_max: float = 100.0
## Consumo por segundo al acelerar
@export var boost_drain_rate: float = 28.0
## Recarga pasiva por segundo cuando no se acelera
@export var boost_regen_rate: float = 16.0
## Demora (seg) antes de empezar a recargar tras soltar el boost
@export var boost_regen_delay: float = 0.8
## Mínimo (%) necesario para reactivar el boost si se agotó por completo
@export var boost_exhausted_threshold: float = 25.0
## Cantidad de boost recuperada al atravesar un aro
@export var boost_ring_bump: float = 35.0
@export_group("")

# -- Maniobrabilidad --
## Velocidad de cabeceo (grados/seg)
@export var pitch_speed: float = 60.0
## Velocidad de viraje (grados/seg)
@export var yaw_speed: float = 50.0
## Suavizado de entrada de rotación
@export var rotation_lerp: float = 4.0
## Invertir controles verticales (Pitch)
@export var invert_pitch: bool = false
## Ángulo máximo de cabeceo (grados arriba/abajo) para evitar volteretas
@export var max_pitch_angle: float = 80.0

# -- Visuales --
## Ángulo máximo de inclinación al girar (Roll / Banking en grados)
@export var max_bank_angle: float = 28.0
## Suavizado de inclinación de alas
@export var bank_lerp: float = 5.0
## Velocidad de giro de la hélice (grados/seg)
@export var propeller_spin_speed: float = 1800.0

# -- Debug --
@export_group("Debug")
## Mostrar texto de telemetría / debug en pantalla (F3)
@export var show_debug_hud: bool = false
## Mostrar caja de controles arriba a la derecha (F4)
@export var show_controls_hud: bool = true

# -- Límites del Mapa --
@export_group("Límites del Mapa")
## Activar advertencia y destrucción al salir de los límites del terreno
@export var enforce_map_bounds: bool = true
## Coordenadas mínimas permitidas (X, Y, Z)
@export var bounds_min: Vector3 = Vector3(-850.0, -50.0, -350.0)
## Coordenadas máximas permitidas (X, Y, Z)
@export var bounds_max: Vector3 = Vector3(1350.0, 600.0, 3750.0)
## Distancia al borde donde aparece la advertencia
@export var bounds_warning_margin: float = 160.0
@export_group("")

# -- Referencias internas --
var _visual_mesh: Node3D = null
var _propeller: Node3D = null
var _debug_label: Label = null
var _debug_hud_layer: CanvasLayer = null
var _controls_hud_layer: CanvasLayer = null
var _boost_hud_layer: CanvasLayer = null
var _boost_bar: ProgressBar = null
var _boost_fill_style: StyleBoxFlat = null
var _boost_label: Label = null
var _bounds_warning_label: Label = null
var _destruction: PlaneDestruction = null
var _engine_player: AudioStreamPlayer = null

# Estado interno
var _current_speed: float = 0.0
var _boost: float = 0.0
var _boost_regen_cooldown: float = 0.0
var _boost_exhausted: bool = false
var _is_boosting: bool = false
var _smooth_pitch: float = 0.0
var _smooth_yaw: float = 0.0
var _current_bank: float = 0.0
var _is_destroyed: bool = false
var _controls_enabled: bool = true


func _ready() -> void:
	_current_speed = base_speed
	_boost = boost_max
	_setup_input_actions()
	_setup_debug_hud()
	_setup_controls_hud()
	_setup_boost_hud()
	_setup_engine_audio()

	# Inicializar script de desmembramiento físico y explosión
	_destruction = find_child("PlaneDestruction", false, false) as PlaneDestruction
	if not _destruction:
		_destruction = PlaneDestruction.new()
		_destruction.name = "PlaneDestruction"
		add_child(_destruction)

	# Buscar nodo visual y hélice
	_visual_mesh = find_child("SM_Veh_Plane_Stunt_01", true, false) as Node3D
	_propeller = find_child("SM_Veh_Plane_Stunt_01_Prop", true, false) as Node3D
	if _visual_mesh:
		var plane_mat := preload("res://Assets/Synty/PolygonStarter/Materials/Plane/PolygonStarter_Mat_Plane_01_mat.tres")
		for child in _visual_mesh.get_children():
			if child is MeshInstance3D and not child.get_surface_override_material(0):
				child.set_surface_override_material(0, plane_mat)

	# Desactivar colisión interna del modelo para evitar que el avión choque contra sí mismo
	var internal_collider := find_child("MeshCollider", true, false) as CollisionObject3D
	if internal_collider:
		internal_collider.collision_layer = 0
		internal_collider.collision_mask = 0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F3 and _debug_hud_layer:
			_debug_hud_layer.visible = not _debug_hud_layer.visible
		elif event.physical_keycode == KEY_F4 and _controls_hud_layer:
			_controls_hud_layer.visible = not _controls_hud_layer.visible


func _physics_process(delta: float) -> void:
	if _is_destroyed:
		if Input.is_physical_key_pressed(KEY_R):
			get_tree().reload_current_scene()
		return
	if not _controls_enabled:
		return

	_process_speed(delta)
	_process_steering(delta)
	_process_movement(delta)
	_check_map_bounds()
	_process_visuals(delta)
	_update_engine_audio(delta)
	_update_boost_hud()
	_update_debug_hud()


func _setup_input_actions() -> void:
	_ensure_action("pitch_down", KEY_W, KEY_UP)
	_ensure_action("pitch_up", KEY_S, KEY_DOWN)
	_ensure_action("yaw_left", KEY_A, KEY_LEFT)
	_ensure_action("yaw_right", KEY_D, KEY_RIGHT)
	_ensure_action("accelerate", KEY_SHIFT, KEY_SPACE)
	_ensure_action("brake", KEY_CTRL)


func _ensure_action(action_name: String, key1: Key, key2: Key = KEY_NONE) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
		var ev1 := InputEventKey.new()
		ev1.physical_keycode = key1
		InputMap.action_add_event(action_name, ev1)
		if key2 != KEY_NONE:
			var ev2 := InputEventKey.new()
			ev2.physical_keycode = key2
			InputMap.action_add_event(action_name, ev2)


func _process_speed(delta: float) -> void:
	var target_speed: float = base_speed

	var is_accel: bool = Input.is_action_pressed("accelerate") or Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_physical_key_pressed(KEY_SPACE)
	var is_brake: bool = Input.is_action_pressed("brake") or Input.is_physical_key_pressed(KEY_CTRL)
	var wants_boost: bool = is_accel and not is_brake

	_is_boosting = false
	if wants_boost and not _boost_exhausted and _boost > 0.0:
		_is_boosting = true
		_boost = maxf(0.0, _boost - boost_drain_rate * delta)
		_boost_regen_cooldown = boost_regen_delay
		if _boost <= 0.0:
			_boost_exhausted = true
		target_speed = max_speed
	else:
		if _boost_regen_cooldown > 0.0:
			_boost_regen_cooldown = maxf(0.0, _boost_regen_cooldown - delta)
		elif _boost < boost_max:
			_boost = minf(boost_max, _boost + boost_regen_rate * delta)
			if _boost_exhausted and _boost >= boost_exhausted_threshold:
				_boost_exhausted = false

		if is_brake and not is_accel:
			target_speed = min_speed

	_current_speed = lerp(_current_speed, target_speed, 1.0 - exp(-speed_lerp * delta))


## Recarga boost (usado al atravesar aros u otros eventos)
func add_boost(amount: float) -> void:
	if amount <= 0.0 or boost_max <= 0.0:
		return
	_boost = minf(boost_max, _boost + amount)
	_boost_regen_cooldown = 0.0
	if _boost_exhausted and _boost >= boost_exhausted_threshold:
		_boost_exhausted = false
	_update_boost_hud()


func on_ring_passed() -> void:
	add_boost(boost_ring_bump)


func _process_steering(delta: float) -> void:
	# Pitch: W/Arriba = +1 (bajar nariz), S/Abajo = -1 (subir nariz)
	var target_pitch: float = 0.0
	if Input.is_action_pressed("pitch_down") or Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		target_pitch += 1.0
	if Input.is_action_pressed("pitch_up") or Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		target_pitch -= 1.0

	if invert_pitch:
		target_pitch = -target_pitch

	# Yaw: D/Der = +1 (girar derecha), A/Izq = -1 (girar izquierda)
	var target_yaw: float = 0.0
	if Input.is_action_pressed("yaw_right") or Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		target_yaw += 1.0
	if Input.is_action_pressed("yaw_left") or Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		target_yaw -= 1.0

	# Suavizado de controles
	_smooth_pitch = lerp(_smooth_pitch, target_pitch, 1.0 - exp(-rotation_lerp * delta))
	_smooth_yaw = lerp(_smooth_yaw, target_yaw, 1.0 - exp(-rotation_lerp * delta))

	# 1. Cabeceo local (Pitch)
	var pitch_amount: float = _smooth_pitch * deg_to_rad(pitch_speed) * delta
	rotate_object_local(Vector3.RIGHT, pitch_amount)

	# Limitar cabeceo máximo para evitar que el avión se invierta verticalmente
	if max_pitch_angle > 0.0 and max_pitch_angle < 90.0:
		var max_y: float = sin(deg_to_rad(max_pitch_angle))
		var fwd: Vector3 = global_transform.basis.z
		if absf(fwd.y) > max_y:
			fwd.y = clampf(fwd.y, -max_y, max_y)
			var horiz_len: float = sqrt(maxf(0.0, 1.0 - fwd.y * fwd.y))
			var horiz_dir: Vector2 = Vector2(fwd.x, fwd.z).normalized() * horiz_len
			fwd.x = horiz_dir.x
			fwd.z = horiz_dir.y
			global_transform.basis.z = fwd.normalized()

	# 2. Viraje sobre el eje vertical del mundo (evita inducir roll por inclinación de cabeceo)
	var yaw_amount: float = -_smooth_yaw * deg_to_rad(yaw_speed) * delta
	rotate_y(yaw_amount)

	# 3. Auto-leveling de horizonte: mantiene las alas del fuselaje perfectamente horizontales con el mundo (Roll = 0°)
	var forward: Vector3 = global_transform.basis.z.normalized()
	if absf(forward.y) < 0.999:
		var left: Vector3 = Vector3.UP.cross(forward).normalized()
		var up: Vector3 = forward.cross(left).normalized()
		global_transform.basis = Basis(left, up, forward)


func _process_movement(_delta: float) -> void:
	# El modelo del avión mira hacia +Z (hélice en +Z, cola en -Z)
	var forward_direction: Vector3 = global_transform.basis.z.normalized()
	velocity = forward_direction * _current_speed
	var impact_vel: Vector3 = velocity

	move_and_slide()

	# Detección de colisiones contra el suelo o terreno
	if not _is_destroyed:
		if get_slide_collision_count() > 0:
			var col := get_slide_collision(0)
			_on_crash(col.get_position(), impact_vel)
		elif global_position.y <= 0.4:
			# Resguardo por si roza el piso infinito a nivel Y=0
			_on_crash(Vector3(global_position.x, 0.0, global_position.z), impact_vel)


## Disparado inmediatamente al detectar una colisión con el piso o terreno
func _on_crash(contact_point: Vector3, impact_vel: Vector3) -> void:
	if _is_destroyed:
		return
	_is_destroyed = true
	_current_speed = 0.0
	velocity = Vector3.ZERO
	if _engine_player:
		_engine_player.stop()

	# Ejecutar desmembramiento físico y shader de explosión
	var fuselage_debris: RigidBody3D = null
	if _destruction:
		fuselage_debris = _destruction.explode(self, impact_vel, contact_point)

	# Notificar a la cámara suave para que siga los restos en tercera persona
	var cam := get_viewport().get_camera_3d()
	if cam and cam.has_method("on_target_destroyed"):
		cam.on_target_destroyed(fuselage_debris if fuselage_debris else self)

	crashed.emit()

	if _boost_hud_layer:
		_boost_hud_layer.visible = false

	# Mostrar pantalla de impacto en el HUD
	_show_crash_hud()


func set_controls_enabled(enabled: bool) -> void:
	_controls_enabled = enabled
	if not enabled:
		_current_speed = 0.0
		velocity = Vector3.ZERO
		if _engine_player:
			_engine_player.stop()


func _show_crash_hud() -> void:
	var crash_layer := CanvasLayer.new()
	crash_layer.name = "CrashHUD"
	add_child(crash_layer)

	# Panel central de Game Over
	var panel := PanelContainer.new()
	panel.name = "CrashBanner"
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.position = Vector2(-180, 24)
	panel.custom_minimum_size = Vector2(360, 140)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.02, 0.02, 0.88)
	style.border_color = Color(1.0, 0.25, 0.1, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)

	var title := Label.new()
	title.text = "¡TE LA PUSISTE!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(1.0, 0.3, 0.15))
	vbox.add_child(title)

	var desc := Label.new()
	desc.text = "El avión quedó hecho pelota."
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	vbox.add_child(desc)

	var hint := Label.new()
	hint.text = "Tocá [ R ] para volver a volar"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(1.0, 0.9, 0.4))
	vbox.add_child(hint)

	panel.add_child(vbox)
	crash_layer.add_child(panel)



func _process_visuals(delta: float) -> void:
	# Giro de la hélice
	if _propeller:
		_propeller.rotate_z(deg_to_rad(propeller_spin_speed * delta))

	# Inclinación visual de las alas (banking) al virar
	if _visual_mesh:
		var target_bank: float = _smooth_yaw * deg_to_rad(max_bank_angle)
		_current_bank = lerp(_current_bank, target_bank, 1.0 - exp(-bank_lerp * delta))
		_visual_mesh.rotation.z = _current_bank


func _setup_debug_hud() -> void:
	_debug_hud_layer = CanvasLayer.new()
	_debug_hud_layer.name = "PlaneDebugHUD"
	_debug_hud_layer.visible = show_debug_hud
	add_child(_debug_hud_layer)

	# Fondo semitransparente para legibilidad
	var bg := ColorRect.new()
	bg.name = "Background"
	bg.color = Color(0.04, 0.06, 0.08, 0.6)
	bg.position = Vector2(12, 12)
	bg.size = Vector2(330, 72)
	_debug_hud_layer.add_child(bg)

	_debug_label = Label.new()
	_debug_label.name = "TelemetryText"
	_debug_label.position = Vector2(18, 16)
	_debug_label.add_theme_font_size_override("font_size", 12)
	_debug_label.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0, 1.0))
	_debug_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_debug_label.add_theme_constant_override("outline_size", 3)
	_debug_hud_layer.add_child(_debug_label)


func _update_debug_hud() -> void:
	if not _debug_label or not _debug_hud_layer or not _debug_hud_layer.visible:
		return

	var pos: Vector3 = global_position
	var rot: Vector3 = global_rotation_degrees
	_debug_label.text = "WORLD POS:  X: %7.1f | Y: %6.1f | Z: %7.1f\nROTATION:   Pitch: %5.1f° | Yaw: %5.1f° | Roll: %5.1f°\nSPEED:      %4.1f u/s" % [
		pos.x, pos.y, pos.z,
		rot.x, rot.y, rot.z,
		_current_speed
	]


func _setup_controls_hud() -> void:
	_controls_hud_layer = CanvasLayer.new()
	_controls_hud_layer.name = "ControlsHUD"
	_controls_hud_layer.visible = show_controls_hud
	add_child(_controls_hud_layer)

	var panel := PanelContainer.new()
	panel.name = "ControlsPanel"
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.position = Vector2(-196, 12)
	panel.custom_minimum_size = Vector2(184, 0)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.12, 0.70)
	style.border_color = Color(0.7, 0.85, 1.0, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)

	var label := Label.new()
	label.text = "CONTROLES  [F4]\nW / S     Cabeceo\nA / D     Virar\nShift     Boost\nCtrl      Frenar\nR         Reiniciar\nF3        Debug"
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.9, 0.95, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("outline_size", 2)
	panel.add_child(label)

	_controls_hud_layer.add_child(panel)


func _setup_boost_hud() -> void:
	_boost_hud_layer = CanvasLayer.new()
	_boost_hud_layer.name = "BoostHUD"
	add_child(_boost_hud_layer)

	var container := PanelContainer.new()
	container.name = "BoostPanel"
	container.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	container.position = Vector2(-130, -82)
	container.custom_minimum_size = Vector2(260, 30)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.05, 0.08, 0.12, 0.72)
	panel_style.border_color = Color(0.35, 0.75, 1.0, 0.55)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(6)
	panel_style.content_margin_left = 10.0
	panel_style.content_margin_right = 10.0
	panel_style.content_margin_top = 6.0
	panel_style.content_margin_bottom = 6.0
	container.add_theme_stylebox_override("panel", panel_style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)

	_boost_label = Label.new()
	_boost_label.text = "BOOST"
	_boost_label.add_theme_font_size_override("font_size", 12)
	_boost_label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))
	hbox.add_child(_boost_label)

	_boost_bar = ProgressBar.new()
	_boost_bar.min_value = 0.0
	_boost_bar.max_value = boost_max
	_boost_bar.value = _boost
	_boost_bar.show_percentage = false
	_boost_bar.custom_minimum_size = Vector2(180, 12)
	_boost_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.12, 0.16, 0.22, 0.9)
	bg_style.set_corner_radius_all(4)
	_boost_bar.add_theme_stylebox_override("background", bg_style)

	_boost_fill_style = StyleBoxFlat.new()
	_boost_fill_style.bg_color = Color(0.2, 0.82, 1.0)
	_boost_fill_style.set_corner_radius_all(4)
	_boost_bar.add_theme_stylebox_override("fill", _boost_fill_style)

	hbox.add_child(_boost_bar)
	container.add_child(hbox)
	_boost_hud_layer.add_child(container)

	_bounds_warning_label = Label.new()
	_bounds_warning_label.name = "BoundsWarningLabel"
	_bounds_warning_label.text = "¡VOLVÉ AL CAÑÓN! LÍMITE DEL MAPA"
	_bounds_warning_label.visible = false
	_bounds_warning_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_bounds_warning_label.position = Vector2(-200, 96)
	_bounds_warning_label.custom_minimum_size = Vector2(400, 32)
	_bounds_warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bounds_warning_label.add_theme_font_size_override("font_size", 20)
	_bounds_warning_label.add_theme_color_override("font_color", Color(1.0, 0.28, 0.2))
	_bounds_warning_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_bounds_warning_label.add_theme_constant_override("outline_size", 4)
	_boost_hud_layer.add_child(_bounds_warning_label)


func _check_map_bounds() -> void:
	if not enforce_map_bounds or _is_destroyed:
		return
	var p: Vector3 = global_position
	var out_of_bounds: bool = (
		p.x < bounds_min.x or p.x > bounds_max.x
		or p.y < bounds_min.y or p.y > bounds_max.y
		or p.z < bounds_min.z or p.z > bounds_max.z
	)
	if out_of_bounds:
		if _bounds_warning_label:
			_bounds_warning_label.visible = false
		_on_crash(p, velocity)
		return

	var dist_to_edge: float = minf(
		minf(p.x - bounds_min.x, bounds_max.x - p.x),
		minf(p.z - bounds_min.z, bounds_max.z - p.z)
	)
	dist_to_edge = minf(dist_to_edge, bounds_max.y - p.y)
	if _bounds_warning_label:
		_bounds_warning_label.visible = dist_to_edge < bounds_warning_margin


func _update_boost_hud() -> void:
	if not _boost_bar or not _boost_fill_style:
		return
	_boost_bar.max_value = boost_max
	_boost_bar.value = _boost

	if _boost_exhausted:
		_boost_fill_style.bg_color = Color(1.0, 0.32, 0.25)
		if _boost_label:
			_boost_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	elif _is_boosting:
		_boost_fill_style.bg_color = Color(1.0, 0.72, 0.15)
		if _boost_label:
			_boost_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.4))
	else:
		_boost_fill_style.bg_color = Color(0.2, 0.82, 1.0)
		if _boost_label:
			_boost_label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0))


func _setup_engine_audio() -> void:
	const SAMPLE_RATE := 44100
	const NUM_SAMPLES := 44100 # 1.0s exacto -> ciclos enteros de 55/110/165 Hz (loop sin cortes)
	var data := PackedByteArray()
	data.resize(NUM_SAMPLES * 2)

	for i in range(NUM_SAMPLES):
		var t: float = float(i) / float(SAMPLE_RATE)
		var hum: float = (
			sin(TAU * 55.0 * t) * 0.55
			+ sin(TAU * 110.0 * t) * 0.30
			+ sin(TAU * 165.0 * t) * 0.12
		)
		var clamped: int = clampi(int(hum * 0.35 * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, clamped)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = NUM_SAMPLES
	wav.data = data

	_engine_player = AudioStreamPlayer.new()
	_engine_player.name = "EngineHumPlayer"
	_engine_player.stream = wav
	_engine_player.volume_db = -18.0
	add_child(_engine_player)
	_engine_player.play()


func _update_engine_audio(delta: float) -> void:
	if not _engine_player:
		return
	var target_pitch: float = 1.0
	var target_vol: float = -18.0
	if _current_speed >= base_speed and max_speed > base_speed:
		var t: float = clampf((_current_speed - base_speed) / (max_speed - base_speed), 0.0, 1.0)
		target_pitch = lerpf(1.0, 1.32, t)
		target_vol = lerpf(-18.0, -13.5, t)
	elif _current_speed < base_speed and base_speed > min_speed:
		var t: float = clampf((_current_speed - min_speed) / (base_speed - min_speed), 0.0, 1.0)
		target_pitch = lerpf(0.78, 1.0, t)
		target_vol = lerpf(-22.0, -18.0, t)

	var factor: float = 1.0 - exp(-6.0 * delta)
	_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, target_pitch, factor)
	_engine_player.volume_db = lerpf(_engine_player.volume_db, target_vol, factor)
