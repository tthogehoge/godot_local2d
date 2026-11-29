extends Node2D

const TILE_SIZE = 64.0
const ROOM_WIDTH = 20
const ROOM_COUNT = 6
const SKY_TOP = -768.0
const SKY_BOTTOM = 900.0

var world_width = 0.0


func _ready():
	world_width = ROOM_WIDTH * ROOM_COUNT * TILE_SIZE + 8.0 * TILE_SIZE
	var generator = get_parent().get_node_or_null("StageGenerator")

	if generator != null:
		world_width = ROOM_WIDTH * generator.room_count * TILE_SIZE + 8.0 * TILE_SIZE

	queue_redraw()


func _draw():
	var top_color = Color(0.435, 0.663, 0.839)
	var horizon_color = Color(0.784, 0.867, 0.918)
	var strips = 32
	var strip_height = (SKY_BOTTOM - SKY_TOP) / strips

	for i in range(strips):
		var t = float(i) / float(strips - 1)
		var rect = Rect2(-512.0, SKY_TOP + i * strip_height, world_width + 1024.0, strip_height + 2.0)
		draw_rect(rect, top_color.lerp(horizon_color, t))

	draw_circle(Vector2(world_width * 0.78, 110.0), 54.0, Color(1.0, 0.91, 0.58, 0.95))

	var cloud_positions = [
		Vector2(420.0, 170.0), Vector2(1180.0, 390.0), Vector2(2050.0, 135.0),
		Vector2(2860.0, 320.0), Vector2(3690.0, 175.0), Vector2(4520.0, 410.0),
		Vector2(5350.0, 150.0), Vector2(6200.0, 340.0), Vector2(7050.0, 180.0),
	]

	for i in range(cloud_positions.size()):
		_draw_cloud(cloud_positions[i], 0.8 if i % 2 == 0 else 1.0)


func _draw_cloud(center, size_scale):
	var cloud_color = Color(1.0, 1.0, 1.0, 0.78)
	draw_circle(center + Vector2(-36.0, 6.0) * size_scale, 24.0 * size_scale, cloud_color)
	draw_circle(center + Vector2(-8.0, -6.0) * size_scale, 32.0 * size_scale, cloud_color)
	draw_circle(center + Vector2(25.0, 4.0) * size_scale, 25.0 * size_scale, cloud_color)
	draw_rect(Rect2(center + Vector2(-36.0, 4.0) * size_scale, Vector2(62.0, 25.0) * size_scale), cloud_color)
