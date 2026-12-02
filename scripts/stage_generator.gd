extends Node2D

signal stage_generated(start_pos, goal_pos)

const TILE = 64
const ROOM_W = 20
const ROOM_H = 12

const FLOOR_TEXTURE = preload("res://assets/sprites/grassMid.png")
const WALL_TEXTURE = preload("res://assets/sprites/stoneWall.png")
const DOOR_TEXTURE = preload("res://assets/sprites/door_closedMid.png")
const LOCK_TEXTURE = preload("res://assets/sprites/lock_red.png")
const BUTTON_BLUE_TEXTURE = preload("res://assets/sprites/buttonBlue_pressed.png")
const BREAKABLE_TEXTURE = preload("res://assets/sprites/boxExplosive.png")
const GOAL_FLAG_TEXTURE = preload("res://assets/sprites/flagGreen2.png")

const CREATURE_SPECIES = ["boar", "bunny", "deer", "bear", "fox", "wolf"]
const FLYER_SPECIES = ["bird"]

@export var room_count = 6

var spawn_throwable_cb = Callable()
var rng = RandomNumberGenerator.new()
var grid = null
var stage_root = null
var start_position = Vector2.ZERO
var goal_position = Vector2.ZERO
var gate_type = "door"
var item_requests = []
var throwable_requests = []
var stage_number = 1


func generate(seed_value, is_server):
	var old = get_node_or_null("GeneratedStage")

	if old != null:
		old.name = "OldStage"
		old.queue_free()

	rng.seed = seed_value
	grid = StageGrid.new(room_count * ROOM_W, ROOM_H)
	item_requests = []
	throwable_requests = []
	gate_type = ["door", "machine", "breakable"][rng.randi_range(0, 2)]

	stage_root = Node2D.new()
	stage_root.name = "GeneratedStage"
	add_child(stage_root)

	_create_ceiling()

	for x in range(grid.width):
		grid.set_cell(Vector2i(x, ROOM_H - 1), StageGrid.CellType.FLOOR)

	for y in range(ROOM_H - 1):
		grid.set_cell(Vector2i(0, y), StageGrid.CellType.WALL)
		grid.set_cell(Vector2i(grid.width - 1, y), StageGrid.CellType.WALL)

	for room_index in range(room_count):
		_generate_room(room_index)

	if gate_type == "door":
		_add_item("red_key", Vector2i(ROOM_W + 9, 10))
	elif gate_type == "machine":
		_add_item("battery", Vector2i(ROOM_W + 5, 10))
		_add_item("battery", Vector2i(ROOM_W * 2 + 9, 10))
	elif gate_type == "breakable":
		_add_item("bomb", Vector2i(ROOM_W + 9, 10))
		_add_throwable("explosive_barrel", Vector2i(ROOM_W * 2 + 9, 9))

	var start_cell = Vector2i(2, ROOM_H - 2)
	var goal_cell = Vector2i((room_count - 1) * ROOM_W + 17, ROOM_H - 2)

	var required = [goal_cell]

	for request in item_requests:
		required.append(request[1])

	var ok = StageFixer.ensure_reachable(grid, start_cell, required)

	if not ok:
		BruteForceFixer.guarantee_completion(grid, start_cell, goal_cell, required)

	start_position = _center(start_cell)
	goal_position = _center(goal_cell)

	_apply_grid()
	_create_goal_marker()
	_create_gate()

	if is_server and spawn_throwable_cb.is_valid():
		for request in item_requests:
			spawn_throwable_cb.call("item:" + request[0], _center(request[1]))

		for request in throwable_requests:
			spawn_throwable_cb.call(request[0], request[1])

	stage_generated.emit(start_position, goal_position)


func _center(cell):
	return Vector2(cell.x * TILE + TILE * 0.5, cell.y * TILE + TILE * 0.5)


func _platform(x, y, width):
	for i in range(width):
		var cell = Vector2i(x + i, y)

		if grid.is_in_bounds(cell):
			grid.set_cell(cell, StageGrid.CellType.FLOOR)


func _add_throwable(id, cell):
	throwable_requests.append([id, _center(cell)])


func _add_item(id, cell):
	item_requests.append([id, cell])


func _generate_room(room_index):
	var r0 = room_index * ROOM_W
	var kind = "normal"

	if room_index == 0:
		kind = "start"
	elif room_index == room_count - 1:
		kind = "goal"
	else:
		var types = ["crates", "switches", "gap", "explosive", "battery", "platforms"]
		kind = types[rng.randi_range(0, types.size() - 1)]

	if kind == "start":
		_platform(r0 + 7, 8, 5)
		_add_throwable("crate", Vector2i(r0 + 5, 9))

	elif kind == "goal":
		_add_throwable("crate", Vector2i(r0 + 6, 9))
		_add_throwable("heavy_block", Vector2i(r0 + 10, 9))

	elif kind == "crates":
		var count = rng.randi_range(2, 4)

		for i in range(count):
			var id = "crate"
			if i % 2 == 1:
				id = "barrel"

			var x = rng.randi_range(3, 16)
			var y = rng.randi_range(5, 9)
			_add_throwable(id, Vector2i(r0 + x, y))

	elif kind == "switches":
		_platform(r0 + 4, 8, 3)
		_platform(r0 + 12, 8, 3)
		_add_item("red_key", Vector2i(r0 + 13, 7))
		_add_throwable("crate", Vector2i(r0 + 9, 9))

	elif kind == "gap":
		_platform(r0 + 5, 8, 3)
		_platform(r0 + 11, 6, 3)
		_add_throwable("crate", Vector2i(r0 + 3, 9))

	elif kind == "explosive":
		_add_throwable("explosive_barrel", Vector2i(r0 + 6, 9))
		_add_item("bomb", Vector2i(r0 + 10, 10))

	elif kind == "battery":
		_add_item("battery", Vector2i(r0 + 4, 10))
		_add_item("battery", Vector2i(r0 + 15, 10))
		_platform(r0 + 8, 8, 4)

	elif kind == "platforms":
		var count = rng.randi_range(2, 4)

		for i in range(count):
			var x = rng.randi_range(2, 14)
			var y = rng.randi_range(6, 9)
			var w = rng.randi_range(2, 4)
			_platform(r0 + x, y, w)

		if rng.randf() < 0.6:
			var hx = rng.randi_range(4, 15)
			_add_throwable("heavy_block", Vector2i(r0 + hx, 9))

	if kind != "start" and rng.randf() < 0.6:
		var species = CREATURE_SPECIES[rng.randi_range(0, CREATURE_SPECIES.size() - 1)]
		_add_throwable(species, Vector2i(r0 + rng.randi_range(3, 16), 9))

	if kind != "start" and rng.randf() < 0.35:
		_add_throwable(FLYER_SPECIES[rng.randi_range(0, FLYER_SPECIES.size() - 1)], Vector2i(r0 + rng.randi_range(4, 15), 4))


func _apply_grid():
	for cell in grid.cells:
		var cell_type = grid.cells[cell]

		if cell_type == StageGrid.CellType.EMPTY:
			continue

		var body = StaticBody2D.new()
		body.position = _center(cell)
		body.collision_layer = 2
		body.collision_mask = 0

		var shape_node = CollisionShape2D.new()
		var rect = RectangleShape2D.new()
		rect.size = Vector2(TILE, TILE)
		shape_node.shape = rect
		body.add_child(shape_node)

		var visual = Sprite2D.new()
		var texture = WALL_TEXTURE if cell_type == StageGrid.CellType.WALL else FLOOR_TEXTURE

		visual.texture = texture
		visual.scale = Vector2.ONE * (float(TILE) / texture.get_width())

		body.add_child(visual)
		stage_root.add_child(body)


func _create_ceiling():
	var width = room_count * ROOM_W * TILE + 8 * TILE

	var ceiling = StaticBody2D.new()
	ceiling.name = "StageCeiling"
	ceiling.position = Vector2(width * 0.5 - 4 * TILE, -2 * TILE)
	ceiling.collision_layer = 2
	ceiling.collision_mask = 0

	var shape_node = CollisionShape2D.new()
	var rect = RectangleShape2D.new()
	rect.size = Vector2(width, 4 * TILE)
	shape_node.shape = rect
	ceiling.add_child(shape_node)

	# Ceiling visuals: a visible roof row so the upper boundary is not an invisible wall.
	var roof_columns = int(width / TILE)
	for col in roof_columns:
		var tile = Sprite2D.new()
		tile.texture = WALL_TEXTURE
		tile.scale = Vector2.ONE * (float(TILE) / WALL_TEXTURE.get_width())
		tile.position = Vector2(-width * 0.5 + col * TILE + TILE * 0.5, 1.5 * TILE)
		ceiling.add_child(tile)

	stage_root.add_child(ceiling)


func _create_gate():
	var gate_x = (room_count - 1) * ROOM_W
	var gate_top_offset = 12 * TILE
	var gate_rows = ROOM_H + 12
	var gate_height = gate_rows * TILE

	var gate_body = StaticBody2D.new()
	gate_body.name = "GoalGate"
	gate_body.position = Vector2(gate_x * TILE + TILE * 0.5, gate_height * 0.5 - gate_top_offset)
	gate_body.collision_layer = 2
	gate_body.collision_mask = 0
	gate_body.add_to_group("goal_gate")
	stage_root.add_child(gate_body)

	var shape_node = CollisionShape2D.new()
	var rect = RectangleShape2D.new()
	rect.size = Vector2(TILE, gate_height)
	shape_node.shape = rect
	gate_body.add_child(shape_node)

	if gate_type == "machine":
		var panel = Polygon2D.new()
		panel.polygon = PackedVector2Array([
			Vector2(-TILE * 0.5, -gate_height * 0.5),
			Vector2(TILE * 0.5, -gate_height * 0.5),
			Vector2(TILE * 0.5, gate_height * 0.5),
			Vector2(-TILE * 0.5, gate_height * 0.5),
		])
		panel.color = Color(0.06, 0.28, 0.72)
		gate_body.add_child(panel)

		for row in range(0, gate_rows, 3):
			var seam = Line2D.new()
			var y = -gate_height * 0.5 + row * TILE
			seam.points = PackedVector2Array([Vector2(-TILE * 0.5, y), Vector2(TILE * 0.5, y)])
			seam.width = 3.0
			seam.default_color = Color(0.25, 0.62, 1.0)
			gate_body.add_child(seam)

		var button = Sprite2D.new()
		button.texture = BUTTON_BLUE_TEXTURE
		button.scale = Vector2.ONE * (TILE * 0.8 / BUTTON_BLUE_TEXTURE.get_width())
		gate_body.add_child(button)
	else:
		var texture = DOOR_TEXTURE if gate_type == "door" else BREAKABLE_TEXTURE

		for row in range(gate_rows):
			var segment = Sprite2D.new()
			segment.texture = texture
			segment.scale = Vector2.ONE * (float(TILE) / texture.get_width())
			segment.position = Vector2(0.0, -gate_height * 0.5 + row * TILE + TILE * 0.5)

			if gate_type == "door":
				segment.modulate = Color(1.0, 0.6, 0.6)

			gate_body.add_child(segment)

	if gate_type == "door":
		var lock_count = clampi(7 - stage_number, 1, 6)
		var top_y = 160.0
		var bottom_y = 608.0
		var spacing = (bottom_y - top_y) / maxf(float(lock_count) - 1.0, 1.0)

		for i in lock_count:
			var lock = Sprite2D.new()
			lock.name = "GateLock" + str(i)
			lock.add_to_group("gate_lock")
			lock.texture = LOCK_TEXTURE
			lock.scale = Vector2.ONE * (float(TILE) * 0.8 / LOCK_TEXTURE.get_width())
			lock.position = Vector2(0.0, top_y + i * spacing - gate_body.position.y)
			gate_body.add_child(lock)

	var label = Label.new()
	label.name = "GateLabel"

	if gate_type == "door":
		label.text = "赤い鍵が必要"
	elif gate_type == "machine":
		label.text = "バッテリー 0/2"
	else:
		label.text = "破壊可能"

	label.position = Vector2(-TILE * 0.5, -gate_height * 0.5 + gate_top_offset - 30)
	gate_body.add_child(label)


func _create_goal_marker():
	var area = Area2D.new()
	area.name = "GoalArea"
	area.position = goal_position
	area.collision_layer = 0
	area.collision_mask = 1
	stage_root.add_child(area)

	var shape_node = CollisionShape2D.new()
	var rect = RectangleShape2D.new()
	rect.size = Vector2(TILE, TILE * 2)
	shape_node.shape = rect
	shape_node.position = Vector2(0, -TILE * 0.5)
	area.add_child(shape_node)

	var flag = Sprite2D.new()
	flag.texture = GOAL_FLAG_TEXTURE
	flag.scale = Vector2.ONE * (float(TILE) * 2.0 / flag.texture.get_height())
	flag.position = Vector2(0.0, -TILE * 0.5)
	area.add_child(flag)

	var label = Label.new()
	label.text = "GOAL"
	label.position = Vector2(-TILE * 0.5, -TILE * 2.0 - 30)
	area.add_child(label)
