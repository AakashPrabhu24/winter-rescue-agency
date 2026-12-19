extends Node

# Singleton game state shared across scenes
var selected_role: String = "None"
var can_handle_all_weaponry: bool = false
var selected_character_model: String = "res://assets/models/characters/Swat.glb"  # Default Swat (Police)


func set_character(role_name: String, all_weapons: bool, model_path: String) -> void:
	selected_role = role_name
	can_handle_all_weaponry = all_weapons
	selected_character_model = model_path


func clear_character() -> void:
	selected_role = "None"
	can_handle_all_weaponry = false
	selected_character_model = "res://assets/models/characters/Swat.glb"
