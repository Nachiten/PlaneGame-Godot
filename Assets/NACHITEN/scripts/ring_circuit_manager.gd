class_name RingCircuitManager
extends Node

## Gestor del circuito contrarreloj de 20 aros.
## Controla el orden de los checkpoints, el reloj con tiempo bonus,
## el indicador direccional en pantalla, el récord y los estados de fin de partida.

enum GameState { READY, PLAYING, WON, LOST_TIME, LOST_CRASH }

@export_group("Reglas del Circuito")
## Tiempo inicial en segundos al cruzar el Aro 1
@export var initial_time: float = 25.0
## Segundos extra sumados por cada aro atravesado (del Aro 2 al 19)
@export var bonus_time_per_ring: float = 6.5

const SAVE_PATH := "user://circuit_save.cfg"
const RingCheckpointScript := preload("res://Assets/NACHITEN/scripts/ring_checkpoint.gd")

var _state: GameState = GameState.READY
var _rings: Array[RingCheckpointScript] = []
var _current_index: int = 0
var _time_remaining: float = 0.0
var _elapsed_time: float = 0.0
var _best_time: float = -1.0
var _bonus_flash_timer: float = 0.0

var _player: Node3D = null
var _camera: Camera3D = null
var _sfx_player: AudioStreamPlayer = null
var _ring_sfx: AudioStreamWAV = null
var _win_sfx: AudioStreamWAV = null

# UI / HUD
var _hud_layer: CanvasLayer = null
var _rings_label: Label = null
var _timer_label: Label = null
var _elapsed_label: Label = null
var _best_label: Label = null
var _status_hint_label: Label = null
var _bonus_label: Label = null
var _end_panel: PanelContainer = null
var _end_title: Label = null
var _end_desc: Label = null
var _end_hint: Label = null
var _waypoint_container: Control = null
var _waypoint_arrow: Label = null
var _waypoint_dist: Label = null


func _ready() -> void:
	_load_best_time()
	_setup_audio()
	_collect_rings()
	_find_player_and_camera()
	_setup_hud()
	_time_remaining = initial_time
	_update_ring_states()
	_update_hud_labels()


func _collect_rings() -> void:
	_rings.clear()
	var root := get_tree().current_scene if (get_tree() and get_tree().current_scene) else get_parent()
	if not root:
		return

	var rings_parent := root.find_child("Rings", false, false)
	var candidates: Array = rings_parent.get_children() if rings_parent else root.find_children("*Ring*", "MeshInstance3D", true, false)

	for node in candidates:
		if node is RingCheckpointScript:
			_rings.append(node as RingCheckpointScript)

	_rings.sort_custom(func(a: RingCheckpointScript, b: RingCheckpointScript) -> bool:
		return a.name.naturalnocasecmp_to(b.name) < 0
	)

	for i in range(_rings.size()):
		_rings[i].ring_index = i
		_rings[i].ring_passed.connect(_on_ring_passed)


func _find_player_and_camera() -> void:
	var root := get_tree().current_scene if (get_tree() and get_tree().current_scene) else get_parent()
	if not root:
		return
	_player = root.find_child("PlayerPlane", true, false) as Node3D
	if _player and _player.has_signal("crashed"):
		_player.connect("crashed", _on_player_crashed)
	_camera = get_viewport().get_camera_3d()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		get_tree().reload_current_scene()


func _process(delta: float) -> void:

	if _bonus_flash_timer > 0.0:
		_bonus_flash_timer = maxf(0.0, _bonus_flash_timer - delta)
		if _bonus_label:
			_bonus_label.modulate.a = clampf(_bonus_flash_timer / 0.8, 0.0, 1.0)

	if _state == GameState.PLAYING:
		_elapsed_time += delta
		_time_remaining -= delta
		if _time_remaining <= 0.0:
			_time_remaining = 0.0
			_on_time_expired()

	if _state == GameState.READY or _state == GameState.PLAYING:
		_update_hud_labels()
	_update_waypoint_indicator()


func _on_ring_passed(ring_index: int) -> void:
	if _state != GameState.READY and _state != GameState.PLAYING:
		return
	if ring_index != _current_index:
		return

	if _state == GameState.READY:
		_state = GameState.PLAYING
		_elapsed_time = 0.0
		_time_remaining = initial_time
		if _status_hint_label:
			_status_hint_label.visible = false

	var passed_pos: Vector3 = _rings[ring_index].global_position
	var is_final_ring: bool = (_current_index + 1) >= _rings.size()
	_spawn_ring_particles(passed_pos, is_final_ring)

	_current_index += 1

	if _current_index >= _rings.size():
		_on_circuit_completed()
		return

	_play_ring_sfx(ring_index)

	if _player and _player.has_method("on_ring_passed"):
		_player.call("on_ring_passed")

	# Sumar tiempo bonus a partir del segundo aro (el primero arranca el reloj)
	if ring_index > 0:
		_time_remaining += bonus_time_per_ring
		_show_bonus_flash("+%.1fs!" % bonus_time_per_ring)

	_update_ring_states()


func _on_circuit_completed() -> void:
	_state = GameState.WON
	_play_win_sfx()
	_update_ring_states()
	if _waypoint_container:
		_waypoint_container.visible = false
	if _player and _player.has_method("set_controls_enabled"):
		_player.call("set_controls_enabled", false)
	_update_hud_labels()

	var is_new_record := _best_time < 0.0 or _elapsed_time < _best_time
	if is_new_record:
		_best_time = _elapsed_time
		_save_best_time()

	var record_line := "¡NUEVO RÉCORD!" if is_new_record else ("Mejor tiempo: %.2f s" % _best_time)
	_show_end_banner(
		"¡CIRCUITO COMPLETADO!",
		"Tiempo total: %.2f s\n%s" % [_elapsed_time, record_line],
		Color(0.2, 1.0, 0.45),
		Color(0.03, 0.14, 0.06, 0.90)
	)


func _on_time_expired() -> void:
	if _state != GameState.PLAYING:
		return
	_state = GameState.LOST_TIME
	if _waypoint_container:
		_waypoint_container.visible = false
	if _player and _player.has_method("set_controls_enabled"):
		_player.call("set_controls_enabled", false)
	_update_hud_labels()

	_show_end_banner(
		"¡SE ACABÓ EL TIEMPO!",
		"Aros completados: %d / %d" % [_current_index, _rings.size()],
		Color(1.0, 0.45, 0.2),
		Color(0.14, 0.04, 0.02, 0.90)
	)


func _on_player_crashed() -> void:
	# Si ya ganó o ya terminó por tiempo, no pisar el resultado final
	if _state == GameState.WON or _state == GameState.LOST_TIME or _state == GameState.LOST_CRASH:
		return
	_state = GameState.LOST_CRASH
	if _waypoint_container:
		_waypoint_container.visible = false
	if _status_hint_label:
		_status_hint_label.visible = false


func _update_ring_states() -> void:
	for i in range(_rings.size()):
		if i < _current_index:
			_rings[i].set_state(RingCheckpointScript.State.PASSED)
		elif i == _current_index:
			_rings[i].set_state(RingCheckpointScript.State.ACTIVE)
		elif i == _current_index + 1:
			_rings[i].set_state(RingCheckpointScript.State.NEXT)
		else:
			_rings[i].set_state(RingCheckpointScript.State.INACTIVE)


func _show_bonus_flash(text: String) -> void:
	if not _bonus_label:
		return
	_bonus_label.text = text
	_bonus_label.modulate.a = 1.0
	_bonus_flash_timer = 1.0


func _update_hud_labels() -> void:
	if _rings_label:
		_rings_label.text = "AROS: %d / %d" % [_current_index, _rings.size()]

	if _timer_label:
		_timer_label.text = "RESTANTE: %5.1f s" % _time_remaining
		if _state == GameState.PLAYING and _time_remaining <= 5.0:
			_timer_label.add_theme_color_override("font_color", Color(1.0, 0.25, 0.2))
		elif _state == GameState.PLAYING and _time_remaining <= 10.0:
			_timer_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.2))
		else:
			_timer_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))

	if _elapsed_label:
		_elapsed_label.text = "ACTUAL: %5.2f s" % _elapsed_time

	if _best_label:
		if _best_time >= 0.0:
			_best_label.text = "RÉCORD: %.2f s" % _best_time
		else:
			_best_label.text = "RÉCORD: --"


func _update_waypoint_indicator() -> void:
	if not _waypoint_container or not _camera:
		_camera = get_viewport().get_camera_3d()
		return

	if (_state != GameState.READY and _state != GameState.PLAYING) or _current_index >= _rings.size():
		_waypoint_container.visible = false
		return

	var target_ring := _rings[_current_index]
	var target_pos: Vector3 = target_ring.global_position
	var cam_pos: Vector3 = _camera.global_position
	var dist_m: float = cam_pos.distance_to(target_pos)
	if _player:
		dist_m = _player.global_position.distance_to(target_pos)

	_waypoint_container.visible = true
	_waypoint_dist.text = "%d m" % roundi(dist_m)

	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var margin := 48.0
	var is_behind: bool = _camera.is_position_behind(target_pos)
	var screen_pos: Vector2 = _camera.unproject_position(target_pos)

	if is_behind:
		# Invertir respecto al centro para que la flecha apunte hacia donde girar
		var center := vp_size * 0.5
		screen_pos = center - (screen_pos - center)

	var on_screen: bool = (
		not is_behind
		and screen_pos.x >= margin and screen_pos.x <= vp_size.x - margin
		and screen_pos.y >= margin and screen_pos.y <= vp_size.y - margin
	)

	if on_screen:
		_waypoint_arrow.text = "◆"
		_waypoint_arrow.rotation = 0.0
		_waypoint_container.position = screen_pos - _waypoint_container.size * 0.5
	else:
		var center := vp_size * 0.5
		var dir := (screen_pos - center).normalized()
		if dir.length_squared() < 0.001:
			dir = Vector2.UP

		var half_bounds := vp_size * 0.5 - Vector2(margin, margin)
		var tx := absf(half_bounds.x / dir.x) if absf(dir.x) > 0.0001 else INF
		var ty := absf(half_bounds.y / dir.y) if absf(dir.y) > 0.0001 else INF
		var t := minf(tx, ty)
		var clamped_pos := center + dir * t

		_waypoint_arrow.text = "▲"
		_waypoint_arrow.rotation = dir.angle() + PI * 0.5
		_waypoint_container.position = clamped_pos - _waypoint_container.size * 0.5


func _setup_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "CircuitHUD"
	add_child(_hud_layer)

	# Barra superior central con Aros / Tiempo / Récord
	var top_panel := PanelContainer.new()
	top_panel.name = "TopBar"
	top_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_panel.position = Vector2(-300, 12)
	top_panel.custom_minimum_size = Vector2(600, 44)

	var top_style := StyleBoxFlat.new()
	top_style.bg_color = Color(0.05, 0.08, 0.12, 0.72)
	top_style.border_color = Color(1.0, 0.82, 0.2, 0.65)
	top_style.set_border_width_all(1)
	top_style.set_corner_radius_all(8)
	top_style.content_margin_left = 16.0
	top_style.content_margin_right = 16.0
	top_style.content_margin_top = 8.0
	top_style.content_margin_bottom = 8.0
	top_panel.add_theme_stylebox_override("panel", top_style)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 24)

	_rings_label = _make_hud_label("AROS: 0 / 20", 16, Color(1.0, 0.88, 0.35))
	_timer_label = _make_hud_label("RESTANTE:  25.0 s", 18, Color(1.0, 1.0, 1.0))
	_elapsed_label = _make_hud_label("ACTUAL:  0.00 s", 15, Color(0.85, 0.92, 1.0))
	_best_label = _make_hud_label("RÉCORD: --", 14, Color(0.7, 0.9, 1.0))
	hbox.add_child(_rings_label)
	hbox.add_child(_timer_label)
	hbox.add_child(_elapsed_label)
	hbox.add_child(_best_label)
	top_panel.add_child(hbox)
	_hud_layer.add_child(top_panel)

	# Flash de bonus de tiempo
	_bonus_label = _make_hud_label("", 22, Color(0.3, 1.0, 0.5))
	_bonus_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_bonus_label.position = Vector2(-60, 62)
	_bonus_label.custom_minimum_size = Vector2(120, 30)
	_bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bonus_label.modulate.a = 0.0
	_hud_layer.add_child(_bonus_label)

	# Hint inicial
	_status_hint_label = _make_hud_label("Cruzá el Aro 1 para iniciar el reloj  |  [R] Reiniciar", 14, Color(0.95, 0.95, 0.95))
	_status_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_status_hint_label.position = Vector2(-220, -44)
	_status_hint_label.custom_minimum_size = Vector2(440, 28)
	_status_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_layer.add_child(_status_hint_label)

	# Versión del juego en esquina inferior derecha
	var app_version := str(ProjectSettings.get_setting("application/config/version", "1.0.0"))
	var version_label := _make_hud_label("v" + app_version, 12, Color(0.75, 0.8, 0.85, 0.75))
	version_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	version_label.position = Vector2(-72, -28)
	version_label.custom_minimum_size = Vector2(60, 20)
	version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hud_layer.add_child(version_label)

	# Indicador direccional del aro activo
	_waypoint_container = VBoxContainer.new()
	_waypoint_container.name = "WaypointIndicator"
	_waypoint_container.custom_minimum_size = Vector2(64, 48)
	_waypoint_container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_waypoint_arrow = _make_hud_label("◆", 20, Color(1.0, 0.85, 0.2))
	_waypoint_arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_waypoint_arrow.pivot_offset = Vector2(32, 14)
	_waypoint_dist = _make_hud_label("0 m", 12, Color(1.0, 0.95, 0.75))
	_waypoint_dist.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_waypoint_container.add_child(_waypoint_arrow)
	_waypoint_container.add_child(_waypoint_dist)
	_hud_layer.add_child(_waypoint_container)

	# Banner de fin de partida (Victoria / Sin tiempo)
	_end_panel = PanelContainer.new()
	_end_panel.name = "CircuitEndBanner"
	_end_panel.visible = false
	_end_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_end_panel.position = Vector2(-200, 84)
	_end_panel.custom_minimum_size = Vector2(400, 150)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_end_title = _make_hud_label("", 26, Color(1, 1, 1))
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_desc = _make_hud_label("", 15, Color(0.92, 0.95, 0.98))
	_end_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_hint = _make_hud_label("Tocá [ R ] para volver a volar", 15, Color(1.0, 0.9, 0.4))
	_end_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	vbox.add_child(_end_title)
	vbox.add_child(_end_desc)
	vbox.add_child(_end_hint)
	_end_panel.add_child(vbox)
	_hud_layer.add_child(_end_panel)


func _show_end_banner(title_text: String, desc_text: String, accent: Color, bg: Color) -> void:
	if not _end_panel:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	_end_panel.add_theme_stylebox_override("panel", style)

	_end_title.text = title_text
	_end_title.add_theme_color_override("font_color", accent)
	_end_desc.text = desc_text
	_end_panel.visible = true


func _make_hud_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	lbl.add_theme_constant_override("outline_size", 3)
	return lbl


func _load_best_time() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		_best_time = float(cfg.get_value("circuit", "best_time", -1.0))


func _save_best_time() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("circuit", "best_time", _best_time)
	cfg.save(SAVE_PATH)


func _setup_audio() -> void:
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "CircuitSFXPlayer"
	_sfx_player.volume_db = -4.0
	add_child(_sfx_player)

	_ring_sfx = _build_chime_wav([
		{"freq": 587.33, "start": 0.0, "dur": 0.11},
		{"freq": 880.00, "start": 0.06, "dur": 0.22},
	], 0.28)
	_win_sfx = _build_chime_wav([
		{"freq": 523.25, "start": 0.00, "dur": 0.14},
		{"freq": 659.25, "start": 0.09, "dur": 0.14},
		{"freq": 783.99, "start": 0.18, "dur": 0.16},
		{"freq": 1046.50, "start": 0.27, "dur": 0.36},
	], 0.65)


func _play_ring_sfx(ring_index: int) -> void:
	if not _sfx_player or not _ring_sfx:
		return
	_sfx_player.stream = _ring_sfx
	_sfx_player.pitch_scale = 1.0 + float(ring_index) * 0.012
	_sfx_player.play()


func _play_win_sfx() -> void:
	if not _sfx_player or not _win_sfx:
		return
	_sfx_player.stream = _win_sfx
	_sfx_player.pitch_scale = 1.0
	_sfx_player.play()


func _build_chime_wav(notes: Array, total_dur: float) -> AudioStreamWAV:
	const SAMPLE_RATE := 44100
	var num_samples: int = int(total_dur * SAMPLE_RATE)
	var data := PackedByteArray()
	data.resize(num_samples * 2)

	for i in range(num_samples):
		var t: float = float(i) / float(SAMPLE_RATE)
		var sample: float = 0.0
		for note in notes:
			var start: float = float(note["start"])
			var dur: float = float(note["dur"])
			if t >= start and t < start + dur:
				var nt: float = t - start
				var env: float = minf(nt / 0.008, 1.0) * exp(-nt * (5.5 / dur) * 0.6)
				var freq: float = float(note["freq"])
				var tone: float = sin(TAU * freq * nt) * 0.8 + sin(TAU * freq * 2.0 * nt) * 0.2
				sample += tone * env * 0.45

		var clamped: int = clampi(int(sample * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, clamped)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _spawn_ring_particles(world_pos: Vector3, is_final: bool) -> void:
	var scene_root := get_tree().current_scene if (get_tree() and get_tree().current_scene) else get_parent()
	if not scene_root:
		return

	var particles := GPUParticles3D.new()
	particles.name = "RingPassParticles"
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.lifetime = 0.85 if is_final else 0.65
	particles.amount = 64 if is_final else 36

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pmat.emission_ring_radius = 7.5
	pmat.emission_ring_inner_radius = 6.2
	pmat.emission_ring_height = 0.6
	pmat.emission_ring_axis = Vector3.FORWARD
	pmat.direction = Vector3(0, 0.35, 0)
	pmat.spread = 180.0
	pmat.initial_velocity_min = 10.0 if is_final else 7.0
	pmat.initial_velocity_max = 22.0 if is_final else 16.0
	pmat.gravity = Vector3(0, -6.0, 0)
	pmat.scale_min = 0.4
	pmat.scale_max = 0.95
	particles.process_material = pmat

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.65, 0.65, 0.65)
	var mat := StandardMaterial3D.new()
	var burst_color := Color(0.25, 1.0, 0.5) if is_final else Color(1.0, 0.82, 0.18)
	mat.albedo_color = burst_color
	mat.emission_enabled = true
	mat.emission = burst_color
	mat.emission_energy_multiplier = 2.4
	mat.roughness = 0.3
	mesh.material = mat
	particles.draw_pass_1 = mesh

	scene_root.add_child(particles)
	particles.global_position = world_pos
	particles.emitting = true

	get_tree().create_timer(1.5).timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)
