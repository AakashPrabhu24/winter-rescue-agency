class_name HQOfficeLife
extends Node3D

## Makes the upgraded Rescue Agency HQ feel like a lively, bustling working office:
##   - Dedicated Receptionist NPC behind the reception desk who turns toward the player
##   - 7 Seated Typing NPCs at Dispatch workstations & Upper Director desk with smooth
##     procedural breathing + alternating head glances & arm bobbing
##   - 4 Roaming Staff NPCs patrolling realistic indoor walkways (printer, water cooler, lounge)
##   - Warm interior OmniLight3D rig synced with DayNightSystem
##   - Subtle spatialized ambient office audio (soft room tone + keyboard clicks)

const STAFF_MODELS: Array[String] = [
	"res://assets/models/characters/Business Man.glb",
	"res://assets/models/characters/Casual Character.glb",
	"res://assets/models/characters/Worker.glb",
	"res://assets/models/characters/Hoodie Character.glb",
	"res://assets/models/characters/Swat.glb",
]

const FLOOR0 := 0.52
const FLOOR1 := 4.22

var _player: Node3D
var _receptionist: Node3D
var _seated_staff: Array[Dictionary] = []
var _walkers: Array[Dictionary] = []
var _elapsed: float = 0.0
var _audio: AudioStreamPlayer3D
@export var web_perf_mode: bool = false


func _is_web_perf() -> bool:
	return OS.has_feature("web") or web_perf_mode


func get_npc_count() -> int:
	var count: int = 1 if is_instance_valid(_receptionist) else 0
	for st in _seated_staff:
		if is_instance_valid(st.get("node")):
			count += 1
	for w in _walkers:
		if is_instance_valid(w.get("node")):
			count += 1
	return count


func apply_web_perf_mode(enabled: bool = true) -> void:
	web_perf_mode = enabled
	if not enabled:
		return
	# Keep 1 Receptionist + up to 3 staff (2 seated + 1 roaming) <= 4 total indoor NPCs
	while _seated_staff.size() > 2:
		var st: Dictionary = _seated_staff.pop_back()
		var n: Node = st.get("node") as Node
		if is_instance_valid(n):
			n.queue_free()
	while _walkers.size() > 1:
		var w: Dictionary = _walkers.pop_back()
		var n: Node = w.get("node") as Node
		if is_instance_valid(n):
			n.queue_free()


func build(player: Node3D, day_night: DayNightSystem = null) -> void:
	_player = player
	_add_warm_interior_lights(day_night)
	_spawn_receptionist()
	_spawn_seated_workers()
	_spawn_roaming_staff()
	_setup_ambient_office_audio()
	print("[HQOfficeLife] Populated Receptionist + %d seated typists + %d roaming staff + warm lights + ambient audio." % [
		_seated_staff.size(), _walkers.size()
	])


func _add_warm_interior_lights(day_night: DayNightSystem) -> void:
	# Note: Blender (x, y, z) -> Godot (x, z, -y)
	var light_pts := [
		{"pos": Vector3(2.0, 3.65, 5.2), "e": 2.3, "r": 16.0},    # Reception lobby
		{"pos": Vector3(11.0, 3.65, 5.0), "e": 2.4, "r": 18.0},   # Dispatch front
		{"pos": Vector3(11.0, 3.65, -1.5), "e": 2.3, "r": 18.0},  # Dispatch mid
		{"pos": Vector3(11.0, 3.65, -6.5), "e": 2.0, "r": 16.0},  # Dispatch rear/printer
		{"pos": Vector3(-11.5, 3.65, 2.5), "e": 2.2, "r": 18.0},  # Lounge seating
		{"pos": Vector3(-4.3, 4.0, 2.0), "e": 1.8, "r": 14.0},    # Stairwell tower
		{"pos": Vector3(2.0, 7.2, -2.0), "e": 2.1, "r": 16.0},    # Upper Director desk
		{"pos": Vector3(11.2, 7.2, -2.2), "e": 2.3, "r": 18.0},   # Upper Briefing table
	]
	for lp in light_pts:
		var omni := OmniLight3D.new()
		omni.position = lp["pos"]
		omni.light_color = Color(1.0, 0.88, 0.70)
		omni.light_energy = float(lp["e"])
		omni.omni_range = float(lp["r"])
		omni.omni_attenuation = 1.1
		omni.shadow_enabled = false
		add_child(omni)
		if day_night:
			day_night.register_night_light(omni, float(lp["e"]) * 0.75, float(lp["e"]) * 1.25)


func _spawn_character_model(model_path: String) -> Node3D:
	if not ResourceLoader.exists(model_path):
		return null
	var packed := load(model_path) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	var is_web: bool = _is_web_perf()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m_inst := mi as MeshInstance3D
		m_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m_inst.visibility_range_end = 60.0 if is_web else 90.0
	return inst


func _play_clip(root: Node, want: String) -> void:
	for ap in root.find_children("*", "AnimationPlayer", true, false):
		var anim := ap as AnimationPlayer
		for clip in anim.get_animation_list():
			if want.to_lower() in clip.to_lower():
				var a := anim.get_animation(clip)
				if a:
					a.loop_mode = Animation.LOOP_LINEAR
				anim.play(clip, 0.2)
				return


func _spawn_receptionist() -> void:
	var holder := Node3D.new()
	holder.name = "HQ_Receptionist"
	# Behind Reception desk facing front entrance (+Z in Godot)
	holder.position = Vector3(2.0, FLOOR0, 3.65)
	holder.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	var m := _spawn_character_model("res://assets/models/characters/Business Man.glb")
	if m:
		holder.add_child(m)
		_play_clip(m, "Idle")
	add_child(holder)
	_receptionist = holder


func _spawn_seated_workers() -> void:
	# Convert Blender (x, y, z) -> Godot (x, z, -y)
	var seats := [
		# Ground Dispatch Wing (6 desks at X=9.4 / 13.2, Y=-5.2 / -0.6 / +4.0, chair +0.62 in -Y -> +Z)
		{"pos": Vector3(9.4, FLOOR0, 5.82), "yaw": 180.0, "model": 0},
		{"pos": Vector3(13.2, FLOOR0, 5.82), "yaw": 180.0, "model": 1},
		{"pos": Vector3(9.4, FLOOR0, 1.22), "yaw": 180.0, "model": 2},
		{"pos": Vector3(13.2, FLOOR0, 1.22), "yaw": 180.0, "model": 3},
		{"pos": Vector3(9.4, FLOOR0, -3.38), "yaw": 180.0, "model": 1},
		{"pos": Vector3(13.2, FLOOR0, -3.38), "yaw": 180.0, "model": 4},
		# Upper Floor Director desk (Blender (2.0, 3.55, 4.22) -> Godot (2.0, 4.22, -3.55))
		{"pos": Vector3(2.0, FLOOR1, -3.55), "yaw": 0.0, "model": 0},
	]
	var max_seated: int = 2 if _is_web_perf() else seats.size()
	for i in range(mini(seats.size(), max_seated)):
		var s: Dictionary = seats[i]
		var holder := Node3D.new()
		holder.name = "HQ_SeatedWorker_%d" % i
		holder.position = s["pos"]
		holder.rotation_degrees = Vector3(0.0, float(s["yaw"]), 0.0)
		var m := _spawn_character_model(STAFF_MODELS[int(s["model"]) % STAFF_MODELS.size()])
		if m:
			# Lower slightly so character reads cleanly as seated at the swivel chair & desk height
			m.position = Vector3(0.0, -0.34, 0.0)
			m.scale = Vector3(0.96, 0.92, 0.96)
			holder.add_child(m)
			_play_clip(m, "Idle")
		add_child(holder)
		_seated_staff.append({"node": holder, "base_y": (s["pos"] as Vector3).y, "base_yaw": float(s["yaw"]), "phase": float(i) * 1.37})


func _spawn_roaming_staff() -> void:
	var routes := [
		# Lobby <-> Water Cooler <-> Dispatch aisle
		{"wps": [Vector3(2.0, FLOOR0, 6.2), Vector3(4.6, FLOOR0, 4.6), Vector3(7.6, FLOOR0, 4.6), Vector3(7.6, FLOOR0, -2.5), Vector3(4.6, FLOOR0, 2.0)], "model": 1, "spd": 1.35},
		# Dispatch rear Printer <-> mid desks
		{"wps": [Vector3(10.2, FLOOR0, -7.2), Vector3(11.4, FLOOR0, -3.8), Vector3(11.4, FLOOR0, 2.6), Vector3(10.2, FLOOR0, -7.2)], "model": 2, "spd": 1.25},
		# Lounge patrol / coffee area
		{"wps": [Vector3(-10.2, FLOOR0, 5.2), Vector3(-10.2, FLOOR0, -1.5), Vector3(-12.2, FLOOR0, -5.8)], "model": 3, "spd": 1.15},
		# Upper floor briefing walkway
		{"wps": [Vector3(7.5, FLOOR1, -2.2), Vector3(4.0, FLOOR1, -2.2), Vector3(4.0, FLOOR1, 5.8), Vector3(7.5, FLOOR1, 5.8)], "model": 4, "spd": 1.30},
	]
	var max_walkers: int = 1 if _is_web_perf() else routes.size()
	for i in range(mini(routes.size(), max_walkers)):
		var r: Dictionary = routes[i]
		var wps: Array = r["wps"]
		var holder := Node3D.new()
		holder.name = "HQ_OfficeWalker_%d" % i
		holder.position = wps[0]
		var m := _spawn_character_model(STAFF_MODELS[int(r["model"]) % STAFF_MODELS.size()])
		if m:
			holder.add_child(m)
			_play_clip(m, "Walk")
		add_child(holder)
		_walkers.append({"node": holder, "wps": wps, "idx": 1, "spd": float(r["spd"]), "wait": 0.0, "model": m})


func _setup_ambient_office_audio() -> void:
	# Soft spatialized procedural office room tone + subtle keyboard clatter
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.25
	_audio = AudioStreamPlayer3D.new()
	_audio.name = "HQAmbientAudio"
	_audio.position = Vector3(5.0, 2.2, 1.5)
	_audio.stream = gen
	_audio.unit_size = 9.0
	_audio.max_distance = 24.0
	_audio.volume_db = -22.0
	add_child(_audio)
	_audio.play()


func _process(delta: float) -> void:
	_elapsed += delta
	# Distance-throttle indoor NPC animations when player is far outside HQ
	if is_instance_valid(_player) and global_position.distance_to(_player.global_position) > 55.0:
		return

	# Receptionist subtly looks toward player inside reception
	if is_instance_valid(_receptionist) and is_instance_valid(_player):
		var to_p := _player.global_position - _receptionist.global_position
		to_p.y = 0.0
		if to_p.length() < 12.0 and to_p.length() > 0.2:
			var want_yaw := atan2(to_p.x, to_p.z)
			_receptionist.rotation.y = lerp_angle(_receptionist.rotation.y, want_yaw, clampf(delta * 4.0, 0.0, 1.0))

	# Subtle seated typing motion & glances between dual monitors
	for st in _seated_staff:
		var n: Node3D = st["node"]
		if not is_instance_valid(n):
			continue
		var ph := float(st["phase"])
		n.position.y = float(st["base_y"]) + sin(_elapsed * 3.8 + ph) * 0.012
		n.rotation_degrees.y = float(st["base_yaw"]) + sin(_elapsed * 1.15 + ph) * 14.0

	# Patrol indoor staff along walkways
	for w in _walkers:
		var n: Node3D = w["node"]
		if not is_instance_valid(n):
			continue
		if float(w["wait"]) > 0.0:
			w["wait"] = float(w["wait"]) - delta
			continue
		var wps: Array = w["wps"]
		var target: Vector3 = wps[int(w["idx"])]
		var diff := target - n.position
		diff.y = 0.0
		if diff.length() < 0.35:
			w["idx"] = (int(w["idx"]) + 1) % wps.size()
			w["wait"] = randf_range(2.0, 4.5)
			if w["model"]:
				_play_clip(w["model"], "Idle")
		else:
			var dir := diff.normalized()
			n.position += dir * float(w["spd"]) * delta
			n.rotation.y = lerp_angle(n.rotation.y, atan2(dir.x, dir.z), clampf(delta * 6.0, 0.0, 1.0))
			if w["model"]:
				_play_clip(w["model"], "Walk")

	# Push subtle soft office noise / murmur into spatial AudioStreamGenerator buffer
	if _audio and _audio.playing:
		var pb := _audio.get_stream_playback() as AudioStreamGeneratorPlayback
		if pb:
			var frames := pb.get_frames_available()
			for _i in range(mini(frames, 256)):
				var s := randf_range(-0.04, 0.04) * (0.4 + 0.6 * absf(sin(_elapsed * 2.2)))
				pb.push_frame(Vector2(s, s))
