extends Node2D

# A cluster of asteroids around a center point.
# Each rock is an Area2D child with CollisionPolygon2D + drawn visually.

const ROCK_COLOR_BASE := Color(0.45, 0.42, 0.38)

var rocks: Array = []   # [{pos, verts, radius}]

func generate(rng: RandomNumberGenerator, center: Vector2, count: int, spread: float) -> void:
	for i in count:
		var offset := Vector2(
			rng.randf_range(-spread, spread),
			rng.randf_range(-spread, spread)
		)
		var pos: Vector2 = center + offset
		var radius: float = rng.randf_range(14.0, 38.0)
		var verts := _make_rock_verts(rng, radius)
		rocks.append({"pos": pos, "verts": verts, "radius": radius})
		_add_collision(pos, verts)
	queue_redraw()

func _make_rock_verts(rng: RandomNumberGenerator, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var sides := rng.randi_range(6, 10)
	for i in sides:
		var angle := TAU * i / sides + rng.randf_range(-0.25, 0.25)
		var r := radius * rng.randf_range(0.65, 1.0)
		pts.append(Vector2(cos(angle) * r, sin(angle) * r))
	return pts

func _add_collision(pos: Vector2, verts: PackedVector2Array) -> void:
	var area := Area2D.new()
	area.position = pos
	area.collision_layer = 8   # layer 4 (bit 8) — asteroids
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true

	var shape := CollisionPolygon2D.new()
	shape.polygon = verts
	area.add_child(shape)
	add_child(area)

func _draw() -> void:
	for rock in rocks:
		var pos: Vector2 = rock["pos"]
		var verts: PackedVector2Array = rock["verts"]
		# Offset verts to world position for drawing (we draw in local space, pos is local)
		var shifted := PackedVector2Array()
		for v in verts:
			shifted.append(v + pos)
		# Shadow / depth
		draw_colored_polygon(shifted, Color(0.2, 0.18, 0.16))
		# Main rock face (slightly inset)
		var inner := PackedVector2Array()
		for v in verts:
			inner.append(v * 0.82 + pos)
		draw_colored_polygon(inner, ROCK_COLOR_BASE)
		# Highlight edge
		draw_polyline(shifted + PackedVector2Array([shifted[0]]), Color(0.65, 0.62, 0.55, 0.5), 1.2)
