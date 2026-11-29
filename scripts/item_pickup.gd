extends Area2D

@export var item_data: Resource

@onready var body_rect = $Body
@onready var label = $Label


func _ready():
	add_to_group("item_pickup")

	body_rect.size = Vector2(28, 28)
	body_rect.position = Vector2(-14, -14)

	if item_data != null:
		body_rect.color = item_data.get("color")
		label.text = item_data.get("display_name")
