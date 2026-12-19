extends Node3D

var _player: CharacterBody3D
var _hud: CanvasLayer
var _role_label: Label
var _help_label: Label
var _objective_label: Label

# Character models from tutorial room
const CHARACTER_MODELS := {
	"fire_brigade": "res://assets/models/characters/FireBrigade.glb",
	"police": "res://assets/models/characters/Swat.glb",
	"medic": "res://assets/models/characters/Medic.glb",
	"reception": "res://assets/models/characters/Business Man.glb",
}

# Playtest teleport landmarks (Godot Y-up coords converted from Blender X,Y,Z -> X,Z,-Y)
const TELEPORTS := {
	KEY_F1: ["HQ Rescue Base", Vector3(15.0, 31.5, -24.0)],
	KEY_F2: ["Valley Neighbourhood", Vector3(160.0, 13.5, 421.0)],
	KEY_F3: ["Mountain Highway Pass", Vector3(795.0, 194.0, -790.0)],
	KEY_F4: ["Lower Waterfall View", Vector3(-445.0, 32.0, -155.0)],
	KEY_F5: ["Power Plant Factory", Vector3(395.0, 26.5, 10.0)],
	KEY_F6: ["North HQ Bridge", Vector3(-165.0, 24.5, 224.0)],
}


func _ready() -> void:
	_player = $Player
	_build_hud()
	$World.scale = Vector3(1.0, 1.0, 1.0)
	# Disable duplicate blinding DirectionalLight3D(s) exported from Blender glTF (e.g. AlpineSun)
	# and clamp overly bright imported lights (glTF exports Blender physical units way too high for GL Compatibility).
	_sanitize_imported_lights($World)
	print("Game World loaded (upgraded map + SkySphere + colliders). World scale: ", $World.scale)

	await get_tree().process_frame
	await get_tree().process_frame

	if GameState.selected_role != "None":
		if _player and _player.has_method("set_character_model"):
			_player.set_character_model(GameState.selected_character_model)
	_update_hud()

	if _player and _player.has_method("set_third_person"):
		_player.set_third_person(false)

	# Spawn safely on the HQ Compound Pad facing the rescue trucks, helicopters, and WINTER RESCUE HQ sign!
	_teleport_to("HQ Rescue Base", Vector3(15.0, 31.5, -24.0))


func _sanitize_imported_lights(node: Node) -> void:
	if node is DirectionalLight3D:
		print("Disabled imported GLB DirectionalLight3D: ", node.name, " (was energy=", node.light_energy, ")")
		node.visible = false
		node.queue_free()
		return
	elif node is Light3D and not String(node.name).begins_with("Omni_Light_"):
		if node.light_energy > 6.0:
			node.light_energy = 3.0
	for ch in node.get_children():
		_sanitize_imported_lights(ch)


func _teleport_to(label_name: String, pos: Vector3) -> void:
	if not _player:
		return
	_player.velocity = Vector3.ZERO
	_player.global_position = pos
	if _objective_label:
		_objective_label.text = "Zone: %s  |  [F1]HQ [F2]Town [F3]Pass [F4]Waterfall [F5]Factory [F6]Bridge" % label_name
	print("Player spawned/teleported to %s: %s" % [label_name, str(pos)])


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	var panel := PanelContainer.new()
	panel.position = Vector2(20, 20)
	panel.custom_minimum_size = Vector2(440, 0)
	_hud.add_child(panel)

	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	_role_label = Label.new()
	_role_label.text = "Role: None | Weapons: Standard"
	vbox.add_child(_role_label)

	_help_label = Label.new()
	_help_label.text = "[1] Fire Brigade | [2] Police | [3] Medic | [4] Reception | [Tab] 1P/3P | [Esc] Menu"
	_help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_help_label)

	_objective_label = Label.new()
	_objective_label.text = "Zone: HQ Rescue Base | [F1]HQ [F2]Town [F3]Pass [F4]Waterfall [F5]Factory [F6]Bridge"
	_objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_objective_label)


func _update_hud() -> void:
	var weapon_note := " | Weapons: ALL UNLOCKED" if GameState.can_handle_all_weaponry else " | Weapons: Standard"
	_role_label.text = "Role: %s%s" % [GameState.selected_role, weapon_note]


func set_character_role(role_name: String, all_weapons: bool, model_path: String) -> void:
	GameState.set_character(role_name, all_weapons, model_path)
	if _player and _player.has_method("set_character_model"):
		_player.set_character_model(model_path)
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			get_tree().change_scene_to_file("res://scenes/main.tscn")
		elif event.keycode == KEY_1:
			set_character_role("Fire Brigade", false, CHARACTER_MODELS["fire_brigade"])
		elif event.keycode == KEY_2:
			set_character_role("Police", true, CHARACTER_MODELS["police"])
		elif event.keycode == KEY_3:
			set_character_role("Medic", false, CHARACTER_MODELS["medic"])
		elif event.keycode == KEY_4:
			set_character_role("Reception", false, CHARACTER_MODELS["reception"])
		elif event.keycode == KEY_TAB:
			if _player and _player.has_method("toggle_perspective"):
				_player.toggle_perspective()
		elif TELEPORTS.has(event.keycode):
			var tp: Array = TELEPORTS[event.keycode]
			_teleport_to(tp[0], tp[1])
