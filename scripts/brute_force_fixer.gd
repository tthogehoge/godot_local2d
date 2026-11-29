class_name BruteForceFixer
extends RefCounted


static func guarantee_completion(grid, start_cell, goal_cell, required_cells):
	var ground_y = grid.height - 1

	for x in range(1, grid.width - 1):
		grid.set_cell(Vector2i(x, ground_y), StageGrid.CellType.FLOOR)

	grid.set_cell(goal_cell, StageGrid.CellType.EMPTY)
	grid.set_cell(Vector2i(goal_cell.x, goal_cell.y + 1), StageGrid.CellType.FLOOR)

	StageFixer.ensure_reachable(grid, start_cell, required_cells, 4, 5)
