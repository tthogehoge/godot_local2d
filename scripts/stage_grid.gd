class_name StageGrid
extends RefCounted

enum CellType { EMPTY, FLOOR, WALL }

const TILE_SIZE = 64.0

var width = 0
var height = 0
var cells = {}


func _init(p_width, p_height):
	width = p_width
	height = p_height


func is_in_bounds(cell):
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func get_cell(cell):
	if not is_in_bounds(cell):
		return CellType.WALL

	return cells.get(cell, CellType.EMPTY)


func set_cell(cell, cell_type):
	if is_in_bounds(cell):
		cells[cell] = cell_type


func is_solid(cell):
	var cell_type = get_cell(cell)
	return cell_type == CellType.FLOOR or cell_type == CellType.WALL
