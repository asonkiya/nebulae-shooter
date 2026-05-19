extends CharacterBody2D

const MAP_SIZE := Vector2(5000.0, 5000.0)
const MAX_GRAVITY: float = 2000.0
const ROTATION_ACCEL: float = 9.0
const ROTATION_MAX: float = 3.5
const ORBIT_ASSIST_ACCEL: float = 6.0
const ANGULAR_DAMPING: float = 0.84
const BASE_THRUST: float = 150.0
const THRUST_CAP: float = 350.0
const BRAKE_FORCE: float = 280.0
const SLINGSHOT_BOOST: float = 600.0
const ORBIT_SUPERCHARGE: float = 180.0
const DRAG: float = 0.9994
const DASH_SPEED: float = 600.0
const DASH_DURATION: float = 0.25
const DASH_COOLDOWN: float = 2.0
const SHOOT_COOLDOWN: float = 0.35

@export var peer_id: int = 1
@export var player_color: Color = Color.CYAN

var velocity_vec: Vector2 = Vector2(80.0, 0.0)
var stars: Array[Node] = []
var bolt_scene: PackedScene = preload("res://scenes/Bolt.tscn")

var dash_ready: bool = true
var shoot_ready: bool = true
var _dash_cooldown_timer: float = 0.0
var _shoot_timer: float = 0.0
var _in_gravity_fields: Array = []
var _thrusting: bool = false
var _braking: bool = false
var _angular_vel: float = 0.0
var _dash_active: bool = false
var _dash_duration_timer: float = 0.0
var _pre_dash_velocity: Vector2 = Vector2.ZERO

# Server-side input state — populated via RPC from clients, or directly for host
var _in: Dictionary = {
	"thrust": false, "brake": false, "steer": 0,
	"orbit": false, "dash": false, "shoot": false, "aim": Vector2.ZERO
}

func _ready() -> void:
	rotation = 0.0
	# Grab stars from the game scene tree
	await get_tree().process_frame
	var stars_node := get_node_or_null("../../Stars")
	if stars_node:
		stars = stars_node.get_children()
	queue_redraw()

func _physics_process(delta: float) -> void:
	var is_authority := not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
	if is_authority:
		if peer_id == 1 or not multiplayer.has_multiplayer_peer():
			_read_local_input()
		_server_tick(delta)
	else:
		if peer_id == multiplayer.get_unique_id():
			_client_send_input()
	queue_redraw()

# ── Client side ──────────────────────────────────────────────────────────────

func _client_send_input() -> void:
	var steer := 0
	if Input.is_action_pressed("steer_left"): steer = -1
	elif Input.is_action_pressed("steer_right"): steer = 1
	_rpc_send_input.rpc_id(1,
		Input.is_action_pressed("thrust"),
		Input.is_action_pressed("brake"),
		steer,
		Input.is_action_pressed("orbit_assist"),
		Input.is_action_just_pressed("dash"),
		Input.is_action_just_pressed("shoot"),
		get_global_mouse_position() - global_position
	)

@rpc("any_peer", "unreliable_ordered")
func _rpc_send_input(thrust: bool, brake: bool, steer: int, orbit: bool,
		dash: bool, shoot: bool, aim_raw: Vector2) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	_in["thrust"] = thrust
	_in["brake"] = brake
	_in["steer"] = steer
	_in["orbit"] = orbit
	if dash: _in["dash"] = true      # latch until consumed
	if shoot: _in["shoot"] = true    # latch until consumed
	_in["aim"] = aim_raw.normalized() if aim_raw.length() > 0 else Vector2.RIGHT

# ── Server side ──────────────────────────────────────────────────────────────

func _read_local_input() -> void:
	var steer := 0
	if Input.is_action_pressed("steer_left"): steer = -1
	elif Input.is_action_pressed("steer_right"): steer = 1
	_in["thrust"] = Input.is_action_pressed("thrust")
	_in["brake"]  = Input.is_action_pressed("brake")
	_in["steer"]  = steer
	_in["orbit"]  = Input.is_action_pressed("orbit_assist")
	if Input.is_action_just_pressed("dash"):  _in["dash"] = true
	if Input.is_action_just_pressed("shoot"): _in["shoot"] = true
	var mouse_rel := get_global_mouse_position() - global_position
	_in["aim"] = mouse_rel.normalized() if mouse_rel.length() > 0 else Vector2.RIGHT

func _server_tick(delta: float) -> void:
	_handle_rotation(delta)
	_handle_orbit_assist(delta)
	_apply_gravity(delta)
	_handle_thrust(delta)
	_handle_actions(delta)
	_update_dash(delta)

	if velocity_vec.length() > 1400.0:
		velocity_vec = velocity_vec.normalized() * 1400.0

	if not _dash_active:
		var drag := DRAG if _in_gravity_fields.is_empty() else 0.992
		velocity_vec *= pow(drag, delta * 60.0)

	position += velocity_vec * delta
	_wrap_position()
	_update_timers(delta)

	pass  # position sync handled by game.gd

func _handle_rotation(delta: float) -> void:
	_angular_vel += _in["steer"] * ROTATION_ACCEL * delta
	_angular_vel = clamp(_angular_vel, -ROTATION_MAX, ROTATION_MAX)
	_angular_vel *= pow(ANGULAR_DAMPING, delta * 60.0)
	rotation += _angular_vel * delta

func _handle_orbit_assist(delta: float) -> void:
	if not _in["orbit"]:
		return
	var nearest := _nearest_star()
	if nearest == null:
		return
	var radial: Vector2 = (position - nearest.position).normalized()
	var tangent := Vector2(-radial.y, radial.x)
	if velocity_vec.dot(tangent) < 0:
		tangent = -tangent
	var diff: float = wrapf(tangent.angle() - rotation, -PI, PI)
	_angular_vel += diff * ORBIT_ASSIST_ACCEL * delta

func _apply_gravity(delta: float) -> void:
	_in_gravity_fields.clear()
	for star in stars:
		if not is_instance_valid(star):
			continue
		var diff: Vector2 = star.position - position
		var dist: float = diff.length()
		if dist < star.gravity_radius:
			_in_gravity_fields.append(star)
			if dist < star.visual_radius:
				_die()
				return
			var strength: float = star.mass / max(dist * dist, 1.0)
			velocity_vec += diff.normalized() * clamp(strength, 0.0, MAX_GRAVITY) * delta

func _handle_thrust(delta: float) -> void:
	_thrusting = _in["thrust"]
	_braking = _in["brake"]

	if _dash_active:
		return

	if _thrusting and velocity_vec.length() < THRUST_CAP:
		var facing := Vector2(cos(rotation), sin(rotation))
		velocity_vec += facing * BASE_THRUST * delta
		if velocity_vec.length() > THRUST_CAP:
			velocity_vec = velocity_vec.normalized() * THRUST_CAP

	if _braking and velocity_vec.length() > 5.0:
		var brake_amount := BRAKE_FORCE * delta
		if brake_amount >= velocity_vec.length():
			velocity_vec = Vector2.ZERO
		else:
			velocity_vec += -velocity_vec.normalized() * brake_amount

	# Slingshot / orbit boost
	if not _in_gravity_fields.is_empty():
		var nearest := _nearest_star()
		if nearest != null:
			var radial: Vector2 = (position - nearest.position).normalized()
			var tangent_cw  := Vector2(-radial.y,  radial.x)
			var tangent_ccw := Vector2( radial.y, -radial.x)
			if _in["steer"] == -1:
				velocity_vec += tangent_ccw * SLINGSHOT_BOOST * delta
			elif _in["steer"] == 1:
				velocity_vec += tangent_cw * SLINGSHOT_BOOST * delta

			# Orbit supercharge — facing + velocity must align with tangent
			if velocity_vec.length() > 50.0:
				var tangent_s := tangent_cw if velocity_vec.dot(tangent_cw) >= 0 else tangent_ccw
				var facing := Vector2(cos(rotation), sin(rotation))
				var fa: float = maxf(facing.dot(tangent_s), 0.0)
				var oq: float = maxf(velocity_vec.normalized().dot(tangent_s), 0.0)
				velocity_vec += tangent_s * pow(fa, 2.0) * pow(oq, 3.0) * ORBIT_SUPERCHARGE * delta

func _handle_actions(_delta: float) -> void:
	if _in["dash"] and dash_ready and not _dash_active:
		_pre_dash_velocity = velocity_vec
		velocity_vec = Vector2(cos(rotation), sin(rotation)) * DASH_SPEED
		_dash_active = true
		_dash_duration_timer = DASH_DURATION
		dash_ready = false
		_dash_cooldown_timer = DASH_COOLDOWN
	_in["dash"] = false  # consume

	if _in["shoot"] and shoot_ready:
		_fire_bolt()
		shoot_ready = false
		_shoot_timer = SHOOT_COOLDOWN
	_in["shoot"] = false  # consume

func _update_dash(delta: float) -> void:
	if _dash_active:
		_dash_duration_timer -= delta
		if _dash_duration_timer <= 0.0:
			velocity_vec = _pre_dash_velocity
			_dash_active = false

func _fire_bolt() -> void:
	var game_node := get_node("../..")
	game_node.spawn_bolt($BoltSpawn.global_position, _in["aim"], player_color, peer_id)

func _nearest_star() -> Node:
	var best: Node = null
	var best_dist := INF
	for star in _in_gravity_fields:
		if not is_instance_valid(star):
			continue
		var d := position.distance_to(star.position)
		if d < best_dist:
			best_dist = d
			best = star
	return best

func _wrap_position() -> void:
	if position.x < 0: position.x += MAP_SIZE.x
	elif position.x > MAP_SIZE.x: position.x -= MAP_SIZE.x
	if position.y < 0: position.y += MAP_SIZE.y
	elif position.y > MAP_SIZE.y: position.y -= MAP_SIZE.y

func _update_timers(delta: float) -> void:
	if not dash_ready:
		_dash_cooldown_timer -= delta
		if _dash_cooldown_timer <= 0.0:
			dash_ready = true
	if not shoot_ready:
		_shoot_timer -= delta
		if _shoot_timer <= 0.0:
			shoot_ready = true

func _die() -> void:
	_respawn()

func _respawn() -> void:
	var idx := GameState.peer_order.find(peer_id)
	const SPAWNS := [Vector2(500, 500), Vector2(4500, 500), Vector2(2500, 4500)]
	position = SPAWNS[clamp(idx, 0, SPAWNS.size() - 1)]
	velocity_vec = Vector2(80.0, 0.0)
	rotation = 0.0
	_dash_active = false
	_angular_vel = 0.0

func _draw() -> void:
	var pts := PackedVector2Array([
		Vector2(28, 0), Vector2(-18, 17), Vector2(-11, 0), Vector2(-18, -17),
	])
	draw_colored_polygon(pts, player_color)

	var glow_color := player_color
	var glow_alpha := 0.3
	if _dash_active:
		glow_alpha = 0.9
	elif _braking:
		glow_color = Color(1.0, 0.5, 0.1)
		glow_alpha = 0.85
	elif _thrusting:
		glow_alpha = 0.8
	draw_circle(Vector2(-13, 0), 7.0, Color(glow_color.r, glow_color.g, glow_color.b, glow_alpha))

	if not _in_gravity_fields.is_empty():
		draw_arc(Vector2.ZERO, 32.0, 0, TAU, 32, Color(1, 1, 1, 0.25), 1.5)

	if _dash_active:
		draw_arc(Vector2.ZERO, 30.0, 0, TAU, 32, Color(1, 1, 0.3, 0.7), 2.5)

	if not dash_ready and not _dash_active:
		var frac := _dash_cooldown_timer / DASH_COOLDOWN
		draw_arc(Vector2(-13, 0), 15.0, -PI/2.0, -PI/2.0 + TAU * (1.0 - frac), 24, Color(1, 1, 0, 0.65), 2.0)
