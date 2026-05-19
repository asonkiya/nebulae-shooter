extends Control

const PORT := 7777
const MAX_CLIENTS := 2

var _joining := false
var _join_timeout := 0.0

@onready var ip_input: LineEdit = $Center/VBox/JoinRow/IPInput
@onready var status_label: Label = $Center/VBox/Status

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)

func _process(delta: float) -> void:
	if _joining:
		_join_timeout -= delta
		if _join_timeout <= 0.0:
			_on_connection_failed()

func _on_host_pressed() -> void:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_CLIENTS)
	if err != OK:
		status_label.text = "Failed to host: " + str(err)
		return
	multiplayer.multiplayer_peer = peer
	GameState.peer_order = [1]
	get_tree().change_scene_to_file("res://scenes/Lobby.tscn")

func _on_join_pressed() -> void:
	var ip := ip_input.text.strip_edges()
	if ip.is_empty():
		status_label.text = "Enter the host's IP address."
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, PORT)
	if err != OK:
		status_label.text = "Failed to connect: " + str(err)
		return
	multiplayer.multiplayer_peer = peer
	_joining = true
	_join_timeout = 5.0
	status_label.text = "Connecting to " + ip + "..."

func _on_connected() -> void:
	_joining = false
	get_tree().change_scene_to_file("res://scenes/Lobby.tscn")

func _on_connection_failed() -> void:
	_joining = false
	multiplayer.multiplayer_peer = null
	status_label.text = "Connection failed. Check IP and try again."
