extends Node3D

const CHARACTER_MODELS := {
	"reception": "res://assets/models/characters/Business Man.glb",
	"fire_brigade": "res://assets/models/characters/FireBrigade.glb",
	"police": "res://assets/models/characters/Swat.glb",
	"medic": "res://assets/models/characters/Medic.glb",
	"npc_beach": "res://assets/models/characters/Beach Character.glb",
	"npc_farmer": "res://assets/models/characters/Farmer.glb",
	"npc_hoodie": "res://assets/models/characters/Hoodie Character.glb",
	"npc_punk": "res://assets/models/characters/Punk.glb",
}

var selected_role: String = "None"
var can_handle_all_weaponry: bool = false

var _hud_label: Label
var _pedestals: Array[Dictionary] = []
var _player: CharacterBody3D


func _ready() -> void:
	_build_hud()
	_spawn_reception()
	_spawn_character_select_room()
	_spawn_npcs()
	_spawn_player()


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(20, 20)
	canvas.add_child(panel)

	_hud_label = Label.new()
	_hud_label.text = "TUTORIAL ROOM - CHARACTER SELECT\nPress [1] Fire Brigade | [2] Police (All Weaponry) | [3] Medic | [4] Reception\nSelected Role: None"
	panel.add_child(_hud_label)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_1:
				_select_role("Fire Brigade", false, CHARACTER_MODELS["fire_brigade"])
			KEY_2:
				_select_role("Police", true, CHARACTER_MODELS["police"])
			KEY_3:
				_select_role("Medic", false, CHARACTER_MODELS["medic"])
			KEY_4:
				_select_role("Reception", false, CHARACTER_MODELS["reception"])
			KEY_ESCAPE:
				get_tree().change_scene_to_file("res://scenes/main.tscn")


func _select_role(role_name: String, all_weapons: bool, model_path: String) -> void:
	selected_role = role_name
	can_handle_all_weaponry = all_weapons
	# Save to GameState singleton
	GameState.set_character(role_name, all_weapons, model_path)
	if _player and _player.has_method("set_character_model"):
		_player.set_character_model(model_path)
	var weapon_note := " | Weaponry: ALL WEAPONS UNLOCKED" if all_weapons else " | Weaponry: Standard"
	_hud_label.text = "TUTORIAL ROOM - CHARACTER SELECT\nPress [1] Fire Brigade | [2] Police (All Weaponry) | [3] Medic | [4] Reception\nSelected Role: %s%s" % [selected_role, weapon_note]


func _spawn_model(path: String, pos: Vector3, rot_y: float, label_text: String) -> Node3D:
	var container := Node3D.new()
	container.position = pos
	container.rotation.y = rot_y
	add_child(container)

	if ResourceLoader.exists(path):
		var scene := load(path) as PackedScene
		if scene:
			var inst := scene.instantiate()
			container.add_child(inst)

	var lbl := Label3D.new()
	lbl.text = label_text
	lbl.position = Vector3(0, 2.3, 0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 42
	container.add_child(lbl)
	return container


func _apply_tint(node: Node, color: Color) -> void:
	if node is MeshInstance3D:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.7
		node.material_override = mat
	for child in node.get_children():
		_apply_tint(child, color)


func _spawn_reception() -> void:
	# Reception desk + Business Man named Reception
	var desk := MeshInstance3D.new()
	var desk_mesh := BoxMesh.new()
	desk_mesh.size = Vector3(3.2, 1.0, 1.0)
	desk.mesh = desk_mesh
	desk.position = Vector3(0, 0.5, -6.0)
	add_child(desk)

	_spawn_model(CHARACTER_MODELS["reception"], Vector3(0, 0, -7.2), 0.0, "Reception (NPC)")


func _spawn_character_select_room() -> void:
	# 1. Fire Brigade (FireBrigade.glb from Blender)
	_spawn_model(CHARACTER_MODELS["fire_brigade"], Vector3(-4.0, 0, -11.0), 0.0, "[1] Fire Brigade")

	# 2. Police (Swat - handles all weaponry)
	_spawn_model(CHARACTER_MODELS["police"], Vector3(0.0, 0, -11.0), 0.0, "[2] Police (All Weaponry)")

	# 3. Medic (Medic.glb from Blender)
	_spawn_model(CHARACTER_MODELS["medic"], Vector3(4.0, 0, -11.0), 0.0, "[3] Medic")


func _spawn_npcs() -> void:
	_spawn_model(CHARACTER_MODELS["npc_beach"], Vector3(-7.0, 0, -3.0), 1.2, "NPC")
	_spawn_model(CHARACTER_MODELS["npc_farmer"], Vector3(7.0, 0, -3.0), -1.2, "NPC")
	_spawn_model(CHARACTER_MODELS["npc_hoodie"], Vector3(-7.0, 0, -9.0), 0.8, "NPC")
	_spawn_model(CHARACTER_MODELS["npc_punk"], Vector3(7.0, 0, -9.0), -0.8, "NPC")


func _spawn_player() -> void:
	var player_scene := preload("res://scenes/fps_player.tscn")
	_player = player_scene.instantiate()
	_player.position = Vector3(0, 0.5, 2.0)
	add_child(_player)

	# Apply saved character selection if any
	if GameState.selected_role != "None":
		_select_role(GameState.selected_role, GameState.can_handle_all_weaponry, GameState.selected_character_model)
