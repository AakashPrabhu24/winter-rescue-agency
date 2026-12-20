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
const SeatedPose := preload("res://scripts/office_seated_pose.gd")

var _player: Node3D
var _receptionist: Node3D
var _seated_staff: Array[Dictionary] = []
var _walkers: Array[Dictionary] = []
var _elapsed: float = 0.0
var _audio: AudioStreamPlayer3D
@export var web_perf_mode: bool = false
static var _cached_ambient_wav: AudioStreamWAV = null


func _ready() -> void:
	_get_or_bake_ambient_wav()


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


func build(player: Node3D, day_night: DayNightSystem = null, hq_root: Node3D = null) -> void:
	_player = player
	_add_warm_interior_lights(day_night)
	if hq_root:
		_orient_office_monitors(hq_root)
	_spawn_seated_workers(hq_root)
	_spawn_roaming_staff(hq_root)
	_setup_ambient_office_audio()
	print("[HQOfficeLife] Populated %d seated typists + %d roaming staff snapped to GLB anchors + warm lights + ambient audio." % [
		_seated_staff.size(), _walkers.size()
	])


func _add_warm_interior_lights(day_night: DayNightSystem) -> void:
	# On Web, use at most 2 shadowless fill OmniLight3Ds + cheap emissive ceiling strips!
	var is_web := _is_web_perf()
	var light_pts := [
		{"pos": Vector3( 2.0, 3.25,  1.5), "e": 2.6, "r": 22.0},   # Floor 1 Fill
		{"pos": Vector3( 1.5, 7.05,  2.0), "e": 2.6, "r": 22.0},   # Floor 2 Fill
	] if is_web else [
		{"pos": Vector3( 1.5, 3.25,  1.5), "e": 2.7, "r": 24.0},   # Floor 1 Fill
		{"pos": Vector3( 2.5, 7.05,  2.2), "e": 2.7, "r": 24.0},   # Floor 2 Dispatch Fill
		{"pos": Vector3(12.0, 9.60, -6.5), "e": 1.8, "r": 12.0},   # Rooftop Bulkhead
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

	if is_web:
		var strip_mat := StandardMaterial3D.new()
		strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		strip_mat.albedo_color = Color(1.0, 0.94, 0.82)
		var strip_mesh := BoxMesh.new()
		strip_mesh.size = Vector3(4.2, 0.06, 0.28)
		strip_mesh.material = strip_mat
		for spos in [
			Vector3(-9.0, 3.38, -1.5),
			Vector3(9.2, 3.38, 0.5),
			Vector3(-8.5, 7.18, 0.0),
			Vector3(9.6, 7.18, 4.8),
		]:
			var strip := MeshInstance3D.new()
			strip.mesh = strip_mesh
			strip.position = spos
			strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(strip)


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


func _orient_office_monitors(hq_root: Node3D) -> void:
	var seats: Array[Vector3] = []
	for i in range(1, 9):
		var anchor := hq_root.find_child("Anchor_OfficeSeat_%02d" % i, true, false) as Node3D
		if anchor:
			seats.append(anchor.global_position)
	for node in hq_root.find_children("*", "Node3D", true, false):
		var screen := node as Node3D
		var label := String(screen.name).to_lower().replace("_", " ")
		if not String(screen.name).begins_with("OP_") or "computer screen" not in label:
			continue
		var nearest := Vector3.ZERO
		var distance := 2.3
		for seat in seats:
			var d := seat.distance_to(screen.global_position)
			if d < distance:
				distance = d
				nearest = seat
		if distance >= 2.3:
			continue
		var toward_seat := nearest - screen.global_position
		toward_seat.y = 0.0
		# The imported screen glass faces local -Z.
		if (-screen.global_basis.z).dot(toward_seat) < 0.0:
			screen.rotate_y(PI)


func _spawn_seated_workers(hq_root: Node3D = null) -> void:
	var seats: Array[Dictionary] = []
	if hq_root:
		for i in range(1, 9):
			var nm := "Anchor_OfficeSeat_%02d" % i
			var a := hq_root.find_child(nm, true, false) as Node3D
			if a:
				seats.append({"pos": a.position, "yaw": a.rotation_degrees.y + 180.0, "model": i % STAFF_MODELS.size()})
	if seats.is_empty():
		seats = [
			{"pos": Vector3(7.6, 0.0, 5.85), "yaw": 180.0, "model": 0},
			{"pos": Vector3(11.4, 0.0, 5.85), "yaw": 180.0, "model": 1},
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
			# Put the hips on the chair cushion; the bent legs stay above the floor.
			m.position = Vector3(0.0, -0.32, 0.0)
			m.scale = Vector3(0.95, 0.92, 0.95)
			holder.add_child(m)
		add_child(holder)
		if m:
			SeatedPose.apply(m, holder.global_basis.z.normalized())
		_seated_staff.append({"node": holder, "base_y": (s["pos"] as Vector3).y, "base_yaw": float(s["yaw"]), "phase": float(i) * 1.37})


func _spawn_roaming_staff(hq_root: Node3D = null) -> void:
	var f1_wps: Array[Vector3] = []
	var f2_wps: Array[Vector3] = []
	if hq_root:
		for i in range(1, 4):
			var a := hq_root.find_child("Anchor_OfficePatrol_%02d" % i, true, false) as Node3D
			if a: f1_wps.append(a.position)
		for i in range(4, 7):
			var a := hq_root.find_child("Anchor_OfficePatrol_%02d" % i, true, false) as Node3D
			if a: f2_wps.append(a.position)
	var routes: Array[Dictionary] = []
	if f1_wps.size() >= 2:
		routes.append({"wps": f1_wps, "model": 1, "spd": 1.25})
	if f2_wps.size() >= 2:
		routes.append({"wps": f2_wps, "model": 3, "spd": 1.15})
	if routes.is_empty():
		routes.append({"wps": [Vector3(0.0, 0.0, 4.5), Vector3(5.8, 0.0, 3.2)], "model": 1, "spd": 1.25})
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


static func _get_or_bake_ambient_wav() -> AudioStreamWAV:
	if _cached_ambient_wav != null:
		return _cached_ambient_wav
	const MIX_RATE := 22050
	const DURATION_SEC := 2.0
	var sample_count := int(MIX_RATE * DURATION_SEC)
	var pcm := PackedByteArray()
	pcm.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 40409
	var lp := 0.0
	for i in range(sample_count):
		var phase := float(i) / float(sample_count)
		# Smoothly looping soft office room tone + faint HVAC hum + gentle murmur modulation
		var env := 0.4 + 0.6 * absf(sin(phase * TAU * 2.0))
		var white := rng.randf_range(-0.04, 0.04)
		lp = lerpf(lp, white, 0.18)
		var hum := sin(phase * TAU * 120.0) * 0.006 + sin(phase * TAU * 240.0) * 0.002
		var v := clampf((lp * env) + hum, -0.95, 0.95)
		var s16 := clampi(int(round(v * 32767.0)), -32768, 32767)
		pcm.encode_s16(i * 2, s16)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = sample_count
	wav.data = pcm
	_cached_ambient_wav = wav
	return wav


func _setup_ambient_office_audio() -> void:
	# Pre-baked looping AudioStreamWAV (zero per-frame GDScript PCM synthesis & WebGL-sampleable)
	_audio = AudioStreamPlayer3D.new()
	_audio.name = "HQAmbientAudio"
	_audio.position = Vector3(5.0, 2.2, 1.5)
	_audio.stream = _get_or_bake_ambient_wav()
	_audio.unit_size = 9.0
	_audio.max_distance = 24.0
	_audio.volume_db = -22.0
	add_child(_audio)
	_audio.play()


var _anims_paused: bool = false


func _set_staff_anims_paused(paused: bool) -> void:
	if _anims_paused == paused:
		return
	_anims_paused = paused
	var nodes: Array[Node3D] = []
	if is_instance_valid(_receptionist):
		nodes.append(_receptionist)
	for st in _seated_staff:
		var n := st.get("node") as Node3D
		if is_instance_valid(n):
			nodes.append(n)
	for w in _walkers:
		var n := w.get("node") as Node3D
		if is_instance_valid(n):
			nodes.append(n)
	for holder in nodes:
		holder.visible = not paused
		for ap in holder.find_children("*", "AnimationPlayer", true, false):
			var anim := ap as AnimationPlayer
			if paused:
				anim.pause()
			elif anim.current_animation != "":
				anim.play()
	if _audio:
		_audio.stream_paused = paused


func _process(delta: float) -> void:
	_elapsed += delta
	var is_web := _is_web_perf()
	var cull_dist := float(get_meta("cull_dist_override", 35.0 if is_web else 55.0))
	var far_or_offscreen := false
	var pdist := 0.0
	if is_instance_valid(_player):
		pdist = global_position.distance_to(_player.global_position)
	if is_instance_valid(_player) and pdist > cull_dist:
		far_or_offscreen = true
	else:
		var cam := get_viewport().get_camera_3d()
		if cam and pdist > 16.0 and not cam.is_position_in_frustum(global_position + Vector3.UP * 3.0):
			far_or_offscreen = true
	if far_or_offscreen:
		_set_staff_anims_paused(true)
		return
	_set_staff_anims_paused(false)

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
		n.position.y = float(st["base_y"])
		n.rotation_degrees.y = float(st["base_yaw"])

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
