extends Node2D

const MAP_SIZE := Vector2(5000.0, 5000.0)
const EDGE_MARGIN := 500.0
const MIN_STAR_DIST := 130.0

const TIERS := [
	{"mass": 300.0, "visual": 35.0, "grav": 175.0},
	{"mass": 500.0, "visual": 55.0, "grav": 260.0},
	{"mass": 800.0, "visual": 80.0, "grav": 370.0},
]

const PLAYER_COLORS := [
	Color.CYAN,
	Color(1.0, 0.5, 0.0),   # orange
	Color(1.0, 0.2, 0.8),   # magenta
]

const SPAWN_POINTS := [
	Vector2(500, 500),
	Vector2(4500, 500),
	Vector2(2500, 4500),
]

@onready var camera: Camera2D = $Camera
@onready var stars_container: Node = $Stars
@onready var asteroids_container: Node = $Asteroids
@onready var players_container: Node2D = $Players

var player_scene: PackedScene = preload("res://scenes/Player.tscn")
var bolt_scene: PackedScene = preload("res://scenes/Bolt.tscn")
var asteroid_field_scene: PackedScene = preload("res://scenes/AsteroidField.tscn")

var _local_player: Node = null

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.star_seed
	_spawn_stars(rng)
	_spawn_asteroids(rng)

	# All machines share GameState.peer_order (synced in lobby before scene change)
	# Every machine spawns ALL players locally — no RPCs needed for initial setup
	if GameState.peer_order.is_empty():
		GameState.peer_order = [1]   # offline fallback
	for i in GameState.peer_order.size():
		_do_spawn_player(GameState.peer_order[i], i)

	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	_find_local_player()
	if _local_player:
		camera.position = _local_player.position

func _on_peer_disconnected(id: int) -> void:
	var node := players_container.get_node_or_null("Player_" + str(id))
	if node:
		node.queue_free()

func _do_spawn_player(pid: int, idx: int) -> void:
	if players_container.has_node("Player_" + str(pid)):
		return
	var player = player_scene.instantiate()
	player.name = "Player_" + str(pid)
	player.peer_id = pid
	player.player_color = PLAYER_COLORS[clamp(idx, 0, PLAYER_COLORS.size() - 1)]
	player.position = SPAWN_POINTS[clamp(idx, 0, SPAWN_POINTS.size() - 1)]
	player.set_multiplayer_authority(1)
	players_container.add_child(player)


func _find_local_player() -> void:
	var my_id := 1 if not multiplayer.has_multiplayer_peer() else multiplayer.get_unique_id()
	_local_player = players_container.get_node_or_null("Player_" + str(my_id))

# ── Bolt spawning (called by player.gd on server) ────────────────────────────

func spawn_bolt(pos: Vector2, dir: Vector2, color: Color, owner_id: int) -> void:
	_rpc_spawn_bolt.rpc(pos, dir, color, owner_id)

@rpc("authority", "call_local", "reliable")
func _rpc_spawn_bolt(pos: Vector2, dir: Vector2, color: Color, owner_id: int) -> void:
	var bolt = bolt_scene.instantiate()
	$Bolts.add_child(bolt)
	bolt.global_position = pos
	bolt.init(dir, color, owner_id)

# ── Star & asteroid generation ────────────────────────────────────────────────

func _spawn_stars(rng: RandomNumberGenerator) -> void:
	var star_scene: PackedScene = preload("res://scenes/Star.tscn")
	var count: int = rng.randi_range(40, 55)
	var placed: Array[Vector2] = []
	var attempts := 0

	while placed.size() < count and attempts < 2000:
		attempts += 1
		var pos := Vector2(
			rng.randf_range(EDGE_MARGIN, MAP_SIZE.x - EDGE_MARGIN),
			rng.randf_range(EDGE_MARGIN, MAP_SIZE.y - EDGE_MARGIN)
		)
		var too_close := false
		for p in placed:
			if pos.distance_to(p) < MIN_STAR_DIST:
				too_close = true
				break
		if too_close:
			continue
		placed.append(pos)

		var roll := rng.randf()
		var tier: Dictionary = TIERS[0] if roll < 0.4 else (TIERS[1] if roll < 0.8 else TIERS[2])
		var s = star_scene.instantiate()
		stars_container.add_child(s)
		s.position = pos
		s.mass = tier["mass"]
		s.visual_radius = tier["visual"]
		s.gravity_radius = tier["grav"]
		s._set_color()
		s._update_collision()
		s.queue_redraw()

func _spawn_asteroids(rng: RandomNumberGenerator) -> void:
	for star in stars_container.get_children():
		var field = asteroid_field_scene.instantiate()
		asteroids_container.add_child(field)
		var orbit_dist: float = star.gravity_radius * rng.randf_range(0.55, 0.85)
		var angle: float = rng.randf_range(0.0, TAU)
		var cluster_center: Vector2 = star.position + Vector2(cos(angle), sin(angle)) * orbit_dist
		field.generate(rng, cluster_center, rng.randi_range(4, 8), 80.0)
	for _i in rng.randi_range(3, 6):
		var pos := Vector2(
			rng.randf_range(EDGE_MARGIN, MAP_SIZE.x - EDGE_MARGIN),
			rng.randf_range(EDGE_MARGIN, MAP_SIZE.y - EDGE_MARGIN)
		)
		var field = asteroid_field_scene.instantiate()
		asteroids_container.add_child(field)
		field.generate(rng, pos, rng.randi_range(3, 6), 60.0)

# ── Camera ────────────────────────────────────────────────────────────────────

func _physics_process(_delta: float) -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	for child in players_container.get_children():
		var p := child as CharacterBody2D
		if p and p.get("peer_id") != null:
			_sync_player.rpc(int(p.get("peer_id")), p.position, p.rotation,
				p.velocity_vec, p._thrusting, p._braking, p._dash_active)

@rpc("authority", "unreliable_ordered")
func _sync_player(pid: int, pos: Vector2, rot: float, vel: Vector2,
		thrusting: bool, braking: bool, dashing: bool) -> void:
	if multiplayer.is_server():
		return
	var player := players_container.get_node_or_null("Player_" + str(pid))
	if player:
		player.position = pos
		player.rotation = rot
		player.velocity_vec = vel
		player._thrusting = thrusting
		player._braking = braking
		player._dash_active = dashing

func _process(_delta: float) -> void:
	if _local_player == null or not is_instance_valid(_local_player):
		_find_local_player()
		return
	var target: Vector2 = _local_player.position
	var cam_pos := camera.position
	if abs(target.x - cam_pos.x) > MAP_SIZE.x * 0.5:
		cam_pos.x = target.x
	if abs(target.y - cam_pos.y) > MAP_SIZE.y * 0.5:
		cam_pos.y = target.y
	camera.position = cam_pos.lerp(target, 0.08)

func _draw() -> void:
	draw_rect(Rect2(0, 0, MAP_SIZE.x, MAP_SIZE.y), Color(1, 1, 1, 0.04), false, 2.0)
