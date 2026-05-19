extends Control

@onready var player_list: VBoxContainer = $Center/VBox/PlayerList
@onready var start_btn: Button = $Center/VBox/StartBtn
@onready var status_label: Label = $Center/VBox/Status

func _ready() -> void:
	if multiplayer.is_server():
		multiplayer.peer_connected.connect(_on_peer_connected)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		start_btn.visible = true
		status_label.text = "Waiting for players... (%d/3)" % (GameState.peer_order.size())
		_refresh_list()
	else:
		start_btn.visible = false
		status_label.text = "Waiting for host to start..."
		_add_row("You are connected. Waiting...")

func _on_peer_connected(id: int) -> void:
	GameState.peer_order.append(id)
	status_label.text = "Waiting for players... (%d/3)" % (GameState.peer_order.size())
	_refresh_list()
	# Notify all clients of updated peer list
	_sync_peers.rpc(GameState.peer_order)

func _on_peer_disconnected(id: int) -> void:
	GameState.peer_order.erase(id)
	_refresh_list()
	_sync_peers.rpc(GameState.peer_order)

func _refresh_list() -> void:
	for child in player_list.get_children():
		child.queue_free()
	for i in GameState.peer_order.size():
		var pid := GameState.peer_order[i]
		var label := "Player %d — Host" % (i + 1) if pid == 1 else "Player %d — Connected" % (i + 1)
		_add_row(label)
	start_btn.disabled = GameState.peer_order.size() < 2

func _add_row(text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	player_list.add_child(lbl)

@rpc("authority", "call_remote", "reliable")
func _sync_peers(peers: Array) -> void:
	GameState.peer_order.clear()
	for p in peers:
		GameState.peer_order.append(int(p))
	for child in player_list.get_children():
		child.queue_free()
	for i in GameState.peer_order.size():
		var pid := GameState.peer_order[i]
		var label := "Player %d — Host" % (i + 1) if pid == 1 else "Player %d — Connected" % (i + 1)
		_add_row(label)

func _on_start_pressed() -> void:
	if not multiplayer.is_server():
		return
	GameState.star_seed = randi()
	_do_start.rpc(GameState.star_seed, GameState.peer_order)

@rpc("authority", "call_local", "reliable")
func _do_start(seed: int, peers: Array) -> void:
	GameState.star_seed = seed
	GameState.peer_order.clear()
	for p in peers:
		GameState.peer_order.append(int(p))
	get_tree().change_scene_to_file("res://scenes/Game.tscn")
