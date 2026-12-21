extends Node

const MODEL_RECEPTIONIST := "res://assets/models/characters/Business Man.glb"
const MODEL_RESCUER := "res://assets/models/characters/Swat.glb"
const SOLO_CHARACTER_OPTIONS: Array[Dictionary] = [
	{"name": "SWAT RESPONDER", "path": MODEL_RESCUER},
	{"name": "BUSINESS MAN", "path": MODEL_RECEPTIONIST},
	{"name": "CASUAL CHARACTER", "path": "res://assets/models/characters/Casual Character.glb"},
	{"name": "HOODIE CHARACTER", "path": "res://assets/models/characters/Hoodie Character.glb"},
	{"name": "WORKER", "path": "res://assets/models/characters/Worker.glb"},
	{"name": "FARMER", "path": "res://assets/models/characters/Farmer.glb"},
	{"name": "PUNK", "path": "res://assets/models/characters/Punk.glb"},
	{"name": "BEACH CHARACTER", "path": "res://assets/models/characters/Beach Character.glb"},
]
const DEFAULT_WS_ENDPOINT := "ws://127.0.0.1:8765"
const AWS_WS_ENDPOINT := "wss://rcvc7fi4j0.execute-api.ap-southeast-2.amazonaws.com/prod"
const SETTINGS_PATH := "user://network_settings.cfg"
const GRAPHICS_PRESETS: Array[String] = ["low", "medium", "high"]

# Legacy singleton game state preserved for backwards compatibility
var selected_role: String = "None"
var can_handle_all_weaponry: bool = false
var selected_character_model: String = MODEL_RESCUER
var solo_character_model: String = MODEL_RESCUER

# Multiplayer session & lobby-locked role state
var multiplayer_active: bool = false
var is_host: bool = false
var room_code: String = ""
var display_name: String = "Responder"
var player_role: String = "rescuer" # strictly "receptionist" or "rescuer"
var player_id: String = ""
var lobby_players: Dictionary = {} # player_id -> {player_id, name, role, slot, is_host}
var ws_endpoint: String = DEFAULT_WS_ENDPOINT
var graphics_preset: String = ("low" if OS.has_feature("web") else "medium")


func _ready() -> void:
	load_ws_endpoint()
	load_graphics_preset()

func _exit_tree() -> void:
	CarPackFactory.release_cache()


func set_character(role_name: String, all_weapons: bool, model_path: String) -> void:
	selected_role = role_name
	can_handle_all_weaponry = all_weapons
	selected_character_model = model_path


func clear_character() -> void:
	selected_role = "None"
	can_handle_all_weaponry = false
	selected_character_model = MODEL_RESCUER


func get_solo_character_options() -> Array[Dictionary]:
	return SOLO_CHARACTER_OPTIONS.duplicate(true)


func set_solo_character(model_path: String) -> bool:
	if multiplayer_active:
		return false
	for option in SOLO_CHARACTER_OPTIONS:
		if String(option.get("path", "")) == model_path and ResourceLoader.exists(model_path):
			solo_character_model = model_path
			selected_character_model = model_path
			return true
	return false


func get_locked_model_path(role_override: String = "") -> String:
	if not multiplayer_active and role_override.is_empty():
		return solo_character_model
	var r: String = (role_override if role_override != "" else player_role).strip_edges().to_lower()
	if r == "receptionist":
		return MODEL_RECEPTIONIST
	return MODEL_RESCUER


func set_multiplayer_role(role: String) -> void:
	var r: String = "receptionist" if role.strip_edges().to_lower() == "receptionist" else "rescuer"
	player_role = r
	selected_role = ("Receptionist" if player_role == "receptionist" else "Rescuer")
	selected_character_model = get_locked_model_path(player_role) if multiplayer_active else solo_character_model
	can_handle_all_weaponry = (player_role == "rescuer")


func reset_multiplayer_session() -> void:
	multiplayer_active = false
	is_host = false
	room_code = ""
	player_id = ""
	lobby_players.clear()
	set_multiplayer_role("rescuer")


func save_ws_endpoint(url: String) -> void:
	var clean: String = url.strip_edges()
	if clean.is_empty():
		clean = get_default_ws_endpoint()
	ws_endpoint = clean
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("network", "ws_endpoint", ws_endpoint)
	cfg.save(SETTINGS_PATH)

func get_default_ws_endpoint() -> String:
	# Windows releases can be configured alongside the executable without repacking.
	if OS.has_feature("windows") and not OS.has_feature("editor"):
		var release_cfg := ConfigFile.new()
		var release_path := OS.get_executable_path().get_base_dir().path_join("multiplayer.cfg")
		if release_cfg.load(release_path) == OK:
			var endpoint := str(release_cfg.get_value("network", "ws_endpoint", "")).strip_edges()
			if endpoint.begins_with("wss://") and endpoint.length() > 6:
				return endpoint
		return AWS_WS_ENDPOINT
	if OS.has_feature("web"):
		return AWS_WS_ENDPOINT
	return DEFAULT_WS_ENDPOINT


func load_ws_endpoint() -> String:
	var cfg := ConfigFile.new()
	var fallback := get_default_ws_endpoint()
	if cfg.load(SETTINGS_PATH) == OK:
		var val: String = str(cfg.get_value("network", "ws_endpoint", fallback)).strip_edges()
		# Older Windows installs may have saved the local development default.
		if val == DEFAULT_WS_ENDPOINT and fallback.begins_with("wss://"):
			val = fallback
		ws_endpoint = val if not val.is_empty() else fallback
	else:
		ws_endpoint = fallback
	return ws_endpoint


func save_graphics_preset(preset: String) -> String:
	var clean := preset.strip_edges().to_lower()
	if not (clean in GRAPHICS_PRESETS):
		clean = "low" if OS.has_feature("web") else "medium"
	# WebGL is the constrained target. Don't let an old high preset saved by
	# another build silently restore the heavy desktop settings in Firefox.
	if OS.has_feature("web"):
		clean = "low"
	graphics_preset = clean
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("graphics", "preset", graphics_preset)
	cfg.save(SETTINGS_PATH)
	return graphics_preset


func load_graphics_preset() -> String:
	var fallback := "low" if OS.has_feature("web") else "medium"
	if OS.has_feature("web"):
		graphics_preset = "low"
		return graphics_preset
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var val: String = str(cfg.get_value("graphics", "preset", fallback)).strip_edges().to_lower()
		graphics_preset = val if (val in GRAPHICS_PRESETS) else fallback
	else:
		graphics_preset = fallback
	return graphics_preset

