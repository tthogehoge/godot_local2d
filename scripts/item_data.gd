class_name ItemData
extends Resource

@export var id: StringName = &""
@export var display_name: String = "Item"
@export_multiline var description: String = ""
@export var color: Color = Color.WHITE
@export var max_stack: int = 1
@export var heal_amount: int = 0
@export var revive_amount: int = 0
@export var unlocks_door_id: StringName = &""
@export var activates_machine_id: StringName = &""
@export var explosion_power: float = 0.0
