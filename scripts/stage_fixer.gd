class_name StageFixer
extends RefCounted


static func ensure_reachable(grid, start_cell, required_cells, max_attempts = 6, width = 3):
	for attempt in range(max_attempts):
		var reachable = StageReachability.get_reachable_cells(grid, start_cell)
		var unreachable = []

		for target in required_cells:
			if grid.is_solid(target):
				grid.set_cell(target, StageGrid.CellType.EMPTY)

			if not reachable.has(target):
				unreachable.append(target)

		if unreachable.is_empty():
			return true

		for target in unreachable:
			build_stairs(grid, start_cell, target, width)

	return false


static func _platform(grid, x, y, width):
	var half = width / 2

	for i in range(-half, half + 1):
		var cell = Vector2i(x + i, y)

		if grid.is_in_bounds(cell) and grid.get_cell(cell) == StageGrid.CellType.EMPTY:
			grid.set_cell(cell, StageGrid.CellType.FLOOR)


static func build_stairs(grid, start_cell, target, width = 3):
	var direction = 1
	if start_cell.x < target.x:
		direction = -1

	var x = target.x
	var y = target.y + 1

	for i in range(10):
		_platform(grid, x, y, width)

		if y >= grid.height - 4:
			break

		y += 3
		x += 2 * direction
		x = clampi(x, 2, grid.width - 3)
