class_name ThrowableData
extends Resource

@export var id: StringName = &""
@export var display_name: String = "Object"
@export var color: Color = Color(0.9, 0.7, 0.2)
@export var size: Vector2 = Vector2(48, 48)
@export var mass: float = 1.0
@export var bounce: float = 0.2
@export var friction: float = 0.8
@export var angular_damp: float = 0.5
@export var throw_power_multiplier: float = 1.0
@export var can_be_thrown: bool = true
@export var is_fragile: bool = false
@export var break_impact_speed: float = 700.0
@export var explosion_power: float = 0.0
@export var creature_type: String = ""
@export var walk_speed: float = 80.0
