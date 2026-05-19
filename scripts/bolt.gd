extends Area2D

const SPEED: float = 900.0
const LIFESPAN: float = 0.5
const GRACE_PERIOD: float = 0.08   # ignore collisions briefly after spawn
const MAP_SIZE := Vector2(5000.0, 5000.0)

var bolt_velocity: Vector2 = Vector2.ZERO
var bolt_color: Color = Color.CYAN
var owner_peer: int = 1

var _age: float = 0.0

func _ready() -> void:
	monitoring = false   # disabled until grace period passes
	# Hit detection only runs on server
	if multiplayer.is_server():
		body_entered.connect(_on_body_entered)
	queue_redraw()

func init(dir: Vector2, color: Color, peer_id: int) -> void:
	bolt_velocity = dir.normalized() * SPEED
	bolt_color = color
	owner_peer = peer_id
	queue_redraw()

func _physics_process(delta: float) -> void:
	position += bolt_velocity * delta
	_age += delta
	if _age >= LIFESPAN:
		queue_free()
		return
	if not monitoring and _age >= GRACE_PERIOD:
		monitoring = true
	_wrap_position()

func _wrap_position() -> void:
	if position.x < 0:
		position.x += MAP_SIZE.x
	elif position.x > MAP_SIZE.x:
		position.x -= MAP_SIZE.x
	if position.y < 0:
		position.y += MAP_SIZE.y
	elif position.y > MAP_SIZE.y:
		position.y -= MAP_SIZE.y

func _on_body_entered(body: Node) -> void:
	if not multiplayer.is_server():
		return
	if body.has_method("_die") and body.get("peer_id") != owner_peer:
		body._die()
	queue_free()

func _draw() -> void:
	draw_circle(Vector2.ZERO, 4.0, bolt_color)
	var trail_dir := -bolt_velocity.normalized() if bolt_velocity.length() > 0 else Vector2.LEFT
	draw_line(Vector2.ZERO, trail_dir * 16.0, Color(bolt_color.r, bolt_color.g, bolt_color.b, 0.4), 2.5)
