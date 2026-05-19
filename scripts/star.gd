extends Area2D

@export var mass: float = 140.0
@export var gravity_radius: float = 240.0
@export var visual_radius: float = 60.0

var star_color: Color = Color.WHITE

func _ready() -> void:
	_set_color()
	_update_collision()
	queue_redraw()

func _set_color() -> void:
	if mass <= 80:
		star_color = Color(0.7, 0.85, 1.0)    # small: blue-white
	elif mass <= 140:
		star_color = Color(1.0, 0.95, 0.7)    # medium: yellow-white
	else:
		star_color = Color(1.0, 0.6, 0.2)     # large: orange-red

func _update_collision() -> void:
	var shape_node = $CollisionShape2D
	if shape_node and shape_node.shape:
		(shape_node.shape as CircleShape2D).radius = gravity_radius

func _draw() -> void:
	# Faint gravity radius ring
	draw_arc(Vector2.ZERO, gravity_radius, 0, TAU, 80, Color(1, 1, 1, 0.07), 1.5)
	# Outer glow layers
	draw_circle(Vector2.ZERO, visual_radius * 1.8, Color(star_color.r, star_color.g, star_color.b, 0.08))
	draw_circle(Vector2.ZERO, visual_radius * 1.3, Color(star_color.r, star_color.g, star_color.b, 0.20))
	draw_circle(Vector2.ZERO, visual_radius, star_color)
	# Bright core
	draw_circle(Vector2.ZERO, visual_radius * 0.45, Color(1.0, 1.0, 1.0, 0.95))
