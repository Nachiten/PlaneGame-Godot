extends Control

## Menú principal minimalista: elige Singleplayer u Online (Host/Join + Lobby).

var _status_label: Label = null
var _nickname_input: LineEdit = null
var _ip_input: LineEdit = null
var _port_input: LineEdit = null
var _main_box: VBoxContainer = null
var _lobby_box: VBoxContainer = null
var _players_list: Label = null
var _start_btn: Button = null


func _ready() -> void:
	_build_ui()
	NetSession.players_updated.connect(_refresh_lobby)
	NetSession.connected_ok.connect(_on_connected_ok)
	NetSession.connection_failed.connect(_on_connection_failed)
	NetSession.server_disconnected.connect(_on_server_disconnected)
	_show_main()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.08, 0.11, 0.16, 1.0)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 0)
	center.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	panel.add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 12)
	margin.add_child(root_vbox)

	var title := Label.new()
	title.text = "PlaneGame"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	root_vbox.add_child(title)

	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 10)
	root_vbox.add_child(_main_box)

	var sp_btn := Button.new()
	sp_btn.text = "Singleplayer (Contrarreloj)"
	sp_btn.pressed.connect(_on_singleplayer_pressed)
	_main_box.add_child(sp_btn)

	_main_box.add_child(HSeparator.new())

	_nickname_input = LineEdit.new()
	_nickname_input.placeholder_text = "Nombre (opcional, ej. Player1234)"
	_main_box.add_child(_nickname_input)

	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 8)
	_main_box.add_child(addr_row)

	_ip_input = LineEdit.new()
	_ip_input.text = "127.0.0.1"
	_ip_input.placeholder_text = "IP"
	_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	addr_row.add_child(_ip_input)

	_port_input = LineEdit.new()
	_port_input.text = str(NetSession.DEFAULT_PORT)
	_port_input.placeholder_text = "Puerto"
	_port_input.custom_minimum_size = Vector2(84, 0)
	addr_row.add_child(_port_input)

	var net_row := HBoxContainer.new()
	net_row.add_theme_constant_override("separation", 8)
	_main_box.add_child(net_row)

	var host_btn := Button.new()
	host_btn.text = "Crear Partida (Host)"
	host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_btn.pressed.connect(_on_host_pressed)
	net_row.add_child(host_btn)

	var join_btn := Button.new()
	join_btn.text = "Unirse"
	join_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_btn.pressed.connect(_on_join_pressed)
	net_row.add_child(join_btn)

	_lobby_box = VBoxContainer.new()
	_lobby_box.add_theme_constant_override("separation", 10)
	_lobby_box.visible = false
	root_vbox.add_child(_lobby_box)

	var lobby_title := Label.new()
	lobby_title.text = "Lobby Online (máx. 6 jugadores)"
	lobby_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_box.add_child(lobby_title)

	_players_list = Label.new()
	_players_list.text = ""
	_lobby_box.add_child(_players_list)

	_start_btn = Button.new()
	_start_btn.text = "Iniciar Carrera"
	_start_btn.pressed.connect(_on_start_pressed)
	_lobby_box.add_child(_start_btn)

	var leave_btn := Button.new()
	leave_btn.text = "Salir del Lobby"
	leave_btn.pressed.connect(_on_leave_pressed)
	_lobby_box.add_child(leave_btn)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_vbox.add_child(_status_label)


func _parsed_port() -> int:
	var p := _port_input.text.to_int()
	return p if (p > 0 and p <= 65535) else NetSession.DEFAULT_PORT


func _show_main() -> void:
	_main_box.visible = true
	_lobby_box.visible = false


func _show_lobby() -> void:
	_main_box.visible = false
	_lobby_box.visible = true
	_start_btn.visible = NetSession.is_host()
	_refresh_lobby()


func _refresh_lobby() -> void:
	var lines: PackedStringArray = []
	var ids := NetSession.players.keys()
	ids.sort()
	for id in ids:
		var tag := " (Host)" if id == 1 else ""
		lines.append("• %s%s" % [NetSession.players[id], tag])
	_players_list.text = "\n".join(lines) if not lines.is_empty() else "Esperando jugadores..."


func _on_singleplayer_pressed() -> void:
	NetSession.leave()
	get_tree().change_scene_to_file(NetSession.GAME_SCENE_PATH)


func _on_host_pressed() -> void:
	var err := NetSession.host(_parsed_port(), _nickname_input.text)
	if err != OK:
		_status_label.text = "Error al crear servidor (%s)" % error_string(err)
		return
	_status_label.text = "Servidor escuchando en puerto %d" % _parsed_port()
	_show_lobby()


func _on_join_pressed() -> void:
	var err := NetSession.join(_ip_input.text, _parsed_port(), _nickname_input.text)
	if err != OK:
		_status_label.text = "Error al conectar (%s)" % error_string(err)
		return
	_status_label.text = "Conectando a %s:%d..." % [_ip_input.text, _parsed_port()]


func _on_start_pressed() -> void:
	NetSession.request_start_match()


func _on_leave_pressed() -> void:
	NetSession.leave()
	_status_label.text = ""
	_show_main()


func _on_connected_ok() -> void:
	_status_label.text = "Conectado al lobby"
	_show_lobby()


func _on_connection_failed() -> void:
	_status_label.text = "No se pudo conectar al servidor"
	_show_main()


func _on_server_disconnected() -> void:
	_status_label.text = "El host cerró la partida"
	_show_main()
