extends Node

## Sesión de red desacoplada sobre ENet.
## Es el único script que instancia ENetMultiplayerPeer; el resto usa MultiplayerAPI estándar.

signal players_updated
signal connected_ok
signal connection_failed
signal server_disconnected

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 6
const GAME_SCENE_PATH := "res://scenes/plane_scene.tscn"

var local_nickname: String = ""
var players: Dictionary = {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func resolve_nickname(raw: String) -> String:
	var clean := raw.strip_edges()
	if clean.is_empty():
		return "Player%04d" % randi_range(1000, 9999)
	return clean.substr(0, 20)


func is_online() -> bool:
	return multiplayer.multiplayer_peer != null and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)


func is_host() -> bool:
	return is_online() and multiplayer.is_server()


func host(port: int = DEFAULT_PORT, nickname: String = "") -> Error:
	leave()
	local_nickname = resolve_nickname(nickname)
	var peer := ENetMultiplayerPeer.new()
	# max_clients excluye al host, por eso MAX_PLAYERS - 1
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	players[1] = local_nickname
	players_updated.emit()
	return OK


func join(ip: String, port: int = DEFAULT_PORT, nickname: String = "") -> Error:
	leave()
	local_nickname = resolve_nickname(nickname)
	var clean_ip := ip.strip_edges()
	if clean_ip.is_empty():
		clean_ip = "127.0.0.1"
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(clean_ip, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK


func leave() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	players.clear()
	players_updated.emit()


func request_start_match() -> void:
	if not is_host():
		return
	start_match.rpc()


@rpc("authority", "call_local", "reliable")
func start_match() -> void:
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_peer_connected(_id: int) -> void:
	pass


func _on_peer_disconnected(id: int) -> void:
	players.erase(id)
	if is_host():
		_sync_players.rpc(players)
	else:
		players_updated.emit()


func _on_connected_to_server() -> void:
	_register_player.rpc_id(1, local_nickname)
	connected_ok.emit()


func _on_connection_failed() -> void:
	leave()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	leave()
	server_disconnected.emit()


@rpc("any_peer", "reliable")
func _register_player(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	players[sender_id] = resolve_nickname(player_name)
	_sync_players.rpc(players)


@rpc("authority", "call_local", "reliable")
func _sync_players(synced_players: Dictionary) -> void:
	players = synced_players.duplicate()
	players_updated.emit()
