class_name StageReachability
extends RefCounted

const MAX_JUMP_UP = 3
const MAX_JUMP_DX = 4
const MAX_FALL = 8
const INVALID = Vector2i(-999, -999)


static func get_reachable_cells(grid, start_cell):
	var reachable = {}
	var queue = [start_cell]
	var head = 0
	reachable[start_cell] = true

	while head < queue.size():
		var current = queue[head]
		head += 1

		for next_cell in _get_moves(grid, current):
			if not reachable.has(next_cell):
				reachable[next_cell] = true
				queue.append(next_cell)

	return reachable


static func is_standable(grid, cell):
	if not grid.is_in_bounds(cell):
		return false

	if grid.is_solid(cell):
		return false

	return grid.is_solid(Vector2i(cell.x, cell.y + 1))


static func _fall(grid, side):
	for i in range(MAX_FALL):
		var c = Vector2i(side.x, side.y + i)

		if grid.is_solid(c):
			return INVALID

		if is_standable(grid, c):
			return c

	return INVALID


static func _row_clear(grid, from_x, to_x, y):
	var step = 1
	if to_x < from_x:
		step = -1

	var x = from_x
	while x != to_x:
		x += step
		if grid.is_solid(Vector2i(x, y)):
			return false

	return true


static func _get_moves(grid, cur):
	var moves = []

	for dir in [-1, 1]:
		var side = Vector2i(cur.x + dir, cur.y)

		if grid.is_solid(side):
			continue

		if is_standable(grid, side):
			moves.append(side)
		else:
			var land = _fall(grid, side)
			if land != INVALID:
				moves.append(land)

	for k in range(0, MAX_JUMP_UP + 1):
		var column_clear = true

		for j in range(1, k + 1):
			if grid.is_solid(Vector2i(cur.x, cur.y - j)):
				column_clear = false

		if not column_clear:
			break

		for dx in range(-MAX_JUMP_DX, MAX_JUMP_DX + 1):
			if dx == 0:
				continue

			if k == 0 and absi(dx) < 2:
				continue

			var target = Vector2i(cur.x + dx, cur.y - k)

			if not is_standable(grid, target):
				continue

			if not _row_clear(grid, cur.x, target.x, target.y):
				continue

			moves.append(target)

	return moves
