class_name MissionGenerator
extends RefCounted

## Endless, escalating 10-mission RNG generator ported 1:1 from missionGenerator.ts
## and anchored to real 3D coordinates & scenarios from data/missions_manifest.json.
##
## Features:
##   - Fisher-Yates non-repeating deck (zero repeats until all 10 are cleared)
##   - Anti-repeat across wave boundaries (lastMissionId never starts next wave)
##   - Continuous difficulty scaling (LVL 1 -> infinity, capped safely)
##   - Wave 2+ paired mission combos (Mission A x Mission B)
##   - All 8 modifiers with Wave 3+ guaranteed DOUBLE_SIGNAL 2-victim chain rescues
##   - Persistent save/load in user://mission_progress.json

const MANIFEST_PATH := "res://data/missions_manifest.json"
const SAVE_PATH := "user://mission_progress.json"

const BASE_MISSIONS: Array[Dictionary] = [
	{
		"id": "M01", "title": "Silent Signal", "clue_area": "Pine Valley",
		"victim_coords": Vector2(52.0, -40.0), "base_reward": 15000,
		"scenario": "A lost trekker with 5% phone battery is sheltering below the lower pine trail before nightfall.",
		"fallback_caller": "Rohan",
		"fallback_message": "Please hurry, I am lost near the lower pines in Pine Valley and my phone is almost dead!",
	},
	{
		"id": "M02", "title": "Frostbite Camp", "clue_area": "Pine Valley",
		"victim_coords": Vector2(68.0, -62.0), "base_reward": 15500,
		"scenario": "An injured camper is pinned under a collapsed tent at the high timberline.",
		"fallback_caller": "Meera",
		"fallback_message": "Our tent collapsed under heavy snow at Pine Valley timberline, my leg is hurt, send rescue!",
	},
	{
		"id": "M03", "title": "Glacier Overlook", "clue_area": "North Ridge",
		"victim_coords": Vector2(-32.0, -55.0), "base_reward": 16500,
		"scenario": "A hiker slipped off the switchback above North Ridge with a fractured ankle.",
		"fallback_caller": "Kabir",
		"fallback_message": "I slipped above the North Ridge switchback and cannot walk. Wind is picking up fast!",
	},
	{
		"id": "M04", "title": "Whiteout Slide", "clue_area": "North Ridge",
		"victim_coords": Vector2(-48.0, -74.0), "base_reward": 17500,
		"scenario": "A mountain photographer is wedged behind a boulder as fresh snow slides overhead.",
		"fallback_caller": "Ananya",
		"fallback_message": "Snow is cracking right above North Ridge! I am pinned behind a boulder, send help immediately!",
	},
	{
		"id": "M05", "title": "Cracked Shore", "clue_area": "Frozen Lake",
		"victim_coords": Vector2(-55.0, 34.0), "base_reward": 16000,
		"scenario": "A stranded fisherman cannot cross back over weakening ice near the south shore.",
		"fallback_caller": "Devendra",
		"fallback_message": "The ice cracked behind me at Frozen Lake shore! I cannot move without breaking through!",
	},
	{
		"id": "M06", "title": "Thin Ice Courier", "clue_area": "Frozen Lake",
		"victim_coords": Vector2(-72.0, 48.0), "base_reward": 17500,
		"scenario": "A village courier is isolated on the far bank in dense freezing lake mist.",
		"fallback_caller": "Tenzing",
		"fallback_message": "Visibility is zero across Frozen Lake far bank. I am losing feeling in my hands, please locate me!",
	},
	{
		"id": "M07", "title": "Relay Outage", "clue_area": "East Pass",
		"victim_coords": Vector2(50.0, 38.0), "base_reward": 18000,
		"scenario": "A telecom engineer is stranded inside a freezing hilltop relay station.",
		"fallback_caller": "Vikram",
		"fallback_message": "Power died at the East Pass relay tower and the snow drifted across the door. Please send a truck!",
	},
	{
		"id": "M08", "title": "Skid Off Turn", "clue_area": "East Pass",
		"victim_coords": Vector2(64.0, 52.0), "base_reward": 18500,
		"scenario": "A rural medical van slid off the icy hairpin curve into a deep snowbank.",
		"fallback_caller": "Dr. Naina",
		"fallback_message": "Our medical van skidded off the East Pass hairpin turn! We are stuck in a deep drift with no heat!",
	},
	{
		"id": "M09", "title": "Avalanche Shelter", "clue_area": "North Ridge",
		"victim_coords": Vector2(-62.0, -68.0), "base_reward": 19500,
		"scenario": "A geologist is sealed inside a half-buried timber shelter near the upper ridge.",
		"fallback_caller": "Arjun",
		"fallback_message": "A slide blocked our timber shelter on North Ridge! Air is dropping, need immediate extraction!",
	},
	{
		"id": "M10", "title": "East Pass Convoy", "clue_area": "East Pass",
		"victim_coords": Vector2(76.0, 62.0), "base_reward": 21000,
		"scenario": "A supply-truck driver lost his engine at the highest ridge pass during a severe blizzard.",
		"fallback_caller": "Harsh",
		"fallback_message": "Mayday! Supply truck engine froze dead at upper East Pass. Blizzard conditions, send emergency team!",
	},
]

const MODIFIER_POOL: Array[Dictionary] = [
	{"code": "BLIZZARD", "min_wave": 1, "min_step": 4, "desc": "dense fog and heavy wind"},
	{"code": "AVALANCHE_AMBUSH", "min_wave": 1, "min_step": 5, "desc": "unstable slope threatening an ambush slide"},
	{"code": "RADIO_BLACKOUT", "min_wave": 1, "min_step": 6, "desc": "broken radio static obscuring exact landmarks"},
	{"code": "NIGHT_SQUALL", "min_wave": 1, "min_step": 7, "desc": "pitch-dark storm visibility"},
	{"code": "THERMAL_GLITCH", "min_wave": 1, "min_step": 8, "desc": "signal interference distorting thermal drones"},
	{"code": "BLACK_ICE", "min_wave": 1, "min_step": 9, "desc": "sheet ice across the mountain road"},
	{"code": "FREEZING_TIMER", "min_wave": 2, "min_step": 1, "desc": "plummeting sub-zero temperatures cutting extraction time"},
	{"code": "DOUBLE_SIGNAL", "min_wave": 2, "min_step": 1, "desc": "a second distress beacon detected in another sector"},
]

static var _manifest_cache: Dictionary = {}


static func blender_to_godot(b: Array) -> Vector3:
	# Blender Z-up (x, y, z) -> Godot Y-up (x, z, -y)
	return Vector3(float(b[0]), float(b[2]), -float(b[1]))


static func get_manifest_entry(mission_id: String) -> Dictionary:
	if _manifest_cache.is_empty() and FileAccess.file_exists(MANIFEST_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			var list: Array = (parsed as Dictionary).get("missions", [])
			for item in list:
				if typeof(item) == TYPE_DICTIONARY:
					var d: Dictionary = item
					_manifest_cache[String(d.get("id", ""))] = d
	return _manifest_cache.get(mission_id, {})


static func get_template(mission_id: String) -> Dictionary:
	for m in BASE_MISSIONS:
		if String(m["id"]) == mission_id:
			return m
	return BASE_MISSIONS[0]


static func _shuffle_strings(items: Array[String], rng: RandomNumberGenerator) -> Array[String]:
	var arr: Array[String] = items.duplicate()
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr


static func _shuffle_dicts(items: Array[Dictionary], rng: RandomNumberGenerator) -> Array[Dictionary]:
	var arr: Array[Dictionary] = items.duplicate()
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr


static func generate_next_mission(state: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var completed := maxi(0, int(state.get("completed_missions", 0)))
	var wave := int(floor(float(completed) / float(BASE_MISSIONS.size()))) + 1
	var step_in_wave := (completed % BASE_MISSIONS.size()) + 1
	var difficulty_level := completed + 1

	# 1. Fisher-Yates non-repeating deck
	var deck: Array[String] = []
	var raw_deck: Variant = state.get("mission_deck", [])
	if raw_deck is Array and (raw_deck as Array).size() > 0:
		for x in (raw_deck as Array):
			deck.append(String(x))
	else:
		var all_ids: Array[String] = []
		for m in BASE_MISSIONS:
			all_ids.append(String(m["id"]))
		deck = _shuffle_strings(all_ids, rng)

	# Avoid immediately repeating the final mission of the previous wave
	var last_id := String(state.get("last_mission_id", ""))
	if deck.size() == BASE_MISSIONS.size() and last_id != "" and deck[0] == last_id:
		var swap_tmp := deck[0]
		deck[0] = deck[deck.size() - 1]
		deck[deck.size() - 1] = swap_tmp

	var primary_id := deck[0]
	var next_deck: Array[String] = []
	for i in range(1, deck.size()):
		next_deck.append(deck[i])

	var primary := get_template(primary_id)
	var p_manifest := get_manifest_entry(primary_id)

	# 2. Modifier count from wave + step progression
	var modifier_count := 0
	if wave == 1:
		if step_in_wave >= 8:
			modifier_count = 2
		elif step_in_wave >= 4:
			modifier_count = 1
	elif wave == 2:
		modifier_count = 2
	else:
		modifier_count = mini(4, 2 + int(floor(float(wave - 1) / 2.0)))

	var eligible: Array[Dictionary] = []
	for m in MODIFIER_POOL:
		var mw := int(m["min_wave"])
		var ms := int(m["min_step"])
		if wave > mw or (wave == mw and step_in_wave >= ms):
			eligible.append(m)

	var picked_mods: Array[String] = []
	if wave >= 3:
		picked_mods.append("DOUBLE_SIGNAL")

	for mod in _shuffle_dicts(eligible, rng):
		if picked_mods.size() >= modifier_count:
			break
		var code := String(mod["code"])
		if not picked_mods.has(code):
			picked_mods.append(code)

	# 3. Wave 2+ ALWAYS pairs with a distinct secondary mission twist
	var secondary: Dictionary = {}
	var s_manifest: Dictionary = {}
	if wave >= 2 or picked_mods.has("DOUBLE_SIGNAL"):
		var candidates: Array[Dictionary] = []
		for m in BASE_MISSIONS:
			if String(m["id"]) != String(primary["id"]):
				candidates.append(m)
		secondary = candidates[rng.randi_range(0, candidates.size() - 1)]
		s_manifest = get_manifest_entry(String(secondary["id"]))

	var has_blizzard := picked_mods.has("BLIZZARD")
	var has_ambush := picked_mods.has("AVALANCHE_AMBUSH")
	var has_timer_cut := picked_mods.has("FREEZING_TIMER")
	var has_double_signal := picked_mods.has("DOUBLE_SIGNAL")

	# 4. Escalating difficulty curves (capped safely for endless playability)
	var fog_mult := snappedf(minf(2.4, 0.85 + float(difficulty_level - 1) * 0.08 + (0.25 if has_blizzard else 0.0)), 0.01)
	var wind_strength := snappedf(minf(2.5, 0.6 + float(difficulty_level - 1) * 0.07 + (0.35 if has_blizzard else 0.0)), 0.01)
	var avalanche_chance := 0.0
	if has_ambush:
		avalanche_chance = 1.0
	elif difficulty_level <= 2:
		avalanche_chance = 0.0
	elif wave == 1:
		avalanche_chance = snappedf(minf(0.75, 0.15 + float(step_in_wave - 2) * 0.08), 0.01)
	else:
		avalanche_chance = snappedf(minf(0.95, 0.65 + float(wave - 1) * 0.1), 0.01)

	var avalanche_trigger: float = -1.0
	if rng.randf() < avalanche_chance:
		avalanche_trigger = snappedf(0.45 + rng.randf() * 0.2, 0.01)

	var time_limit_sec := maxi(
		75,
		240 - (difficulty_level - 1) * 6 - (30 if has_timer_cut else 0) + (45 if has_double_signal else 0)
	)
	var reward_mult := 1.0 + float(difficulty_level - 1) * 0.15 + (0.3 if has_double_signal else 0.0)
	var reward_amount := int(round((float(primary["base_reward"]) * reward_mult) / 500.0)) * 500

	# 5. Godot 3D world anchors from Blender manifest
	var p_world := blender_to_godot(p_manifest.get("blender_world_xyz", [215.0, 305.0, 15.5]))
	var p_anchors: Dictionary = p_manifest.get("anchors", {})
	var p_victim := blender_to_godot(p_anchors.get("victim", [215.0, 305.0, 16.2]))
	var p_truck_stop := blender_to_godot(p_anchors.get("truck_stop", [208.3, 295.6, 15.3]))
	var p_drone := blender_to_godot(p_anchors.get("drone_hover", [215.0, 305.0, 47.5]))
	var p_avalanche := Vector3.ZERO
	var has_avalanche_anchor := p_anchors.has("avalanche_zone")
	if has_avalanche_anchor:
		p_avalanche = blender_to_godot(p_anchors["avalanche_zone"])

	# 6. Chain victim #2 when DOUBLE_SIGNAL is active
	var remaining_victims: Array[Dictionary] = []
	if has_double_signal and not secondary.is_empty():
		var s_world := blender_to_godot(s_manifest.get("blender_world_xyz", [500.0, 600.0, 50.0]))
		var s_anchors: Dictionary = s_manifest.get("anchors", {})
		var s_victim := blender_to_godot(s_anchors.get("victim", [500.0, 600.0, 50.8]))
		var s_truck_stop := blender_to_godot(s_anchors.get("truck_stop", [492.0, 591.0, 48.0]))
		remaining_victims.append({
			"id": String(secondary["id"]),
			"title": String(secondary["title"]),
			"clue_area": String(secondary["clue_area"]),
			"scenario": String(secondary["scenario"]),
			"caller": String(secondary["fallback_caller"]),
			"message": String(secondary["fallback_message"]),
			"victim_coords": secondary["victim_coords"],
			"world_pos": s_world,
			"victim_pos": s_victim,
			"truck_stop_pos": s_truck_stop,
		})

	var title := "%s × %s" % [primary["title"], secondary["title"]] if not secondary.is_empty() else String(primary["title"])
	var mission_key := "W%d-S%d-%s%s" % [wave, step_in_wave, primary_id, ("x" + String(secondary["id"])) if not secondary.is_empty() else ""]

	var fallback_msg := String(primary["fallback_message"])
	if picked_mods.has("RADIO_BLACKOUT"):
		fallback_msg = fallback_msg.replace(" and ", " [static] ")
	if not secondary.is_empty():
		if has_double_signal:
			fallback_msg += " Warning: a second signal just lit up near %s!" % String(secondary["clue_area"])
		else:
			fallback_msg += " Conditions are getting brutal!"

	var raw_tools: Variant = p_manifest.get("recommended_tools", ["spade", "pickaxe", "sledge_hammer", "crowbar"])
	var rec_tools: Array[String] = []
	if raw_tools is Array:
		for rt in (raw_tools as Array):
			rec_tools.append(String(rt))
	if rec_tools.is_empty():
		rec_tools = ["spade", "pickaxe", "crowbar"]

	var call_transcript: String = String(p_manifest.get("call_transcript", fallback_msg))
	var snow_hits_req: int = mini(10, 5 + int(floor(float(difficulty_level - 1) * 0.4)))
	var ice_hits_req: int = mini(9, 4 + int(floor(float(difficulty_level - 1) * 0.35)))

	return {
		"mission_key": mission_key,
		"event_type": "AVALANCHE_RESCUE",
		"wave": wave,
		"step_in_wave": step_in_wave,
		"difficulty_level": difficulty_level,
		"title": title,
		"primary_id": primary_id,
		"secondary_id": String(secondary.get("id", "")),
		"clue_area": String(primary["clue_area"]),
		"scenario": String(primary["scenario"]),
		"call_transcript": call_transcript,
		"recommended_tools": rec_tools,
		"snow_hits_required": snow_hits_req,
		"ice_hits_required": ice_hits_req,
		"victim_coords": primary["victim_coords"],
		"world_pos": p_world,
		"victim_pos": p_victim,
		"truck_stop_pos": p_truck_stop,
		"drone_pos": p_drone,
		"has_avalanche_anchor": has_avalanche_anchor,
		"avalanche_pos": p_avalanche,
		"remaining_victims": remaining_victims,
		"modifiers": picked_mods,
		"fog_multiplier": fog_mult,
		"wind_strength": wind_strength,
		"avalanche_chance": avalanche_chance,
		"avalanche_trigger_progress": avalanche_trigger,
		"time_limit_sec": time_limit_sec,
		"reward_amount": reward_amount,
		"fallback_caller": String(primary["fallback_caller"]),
		"fallback_message": fallback_msg,
		"next_deck": next_deck,
		"last_mission_id": primary_id,
	}


static func get_next_event_interval(completed_missions: int) -> float:
	# Tightens auto-escalating avalanche intervals as completed_missions climbs
	var base: float = 34.0 - float(maxi(0, completed_missions)) * 2.2
	return maxf(14.0, base)


static func generate_avalanche_mission(state: Dictionary) -> Dictionary:
	var m: Dictionary = generate_next_mission(state)
	m["event_type"] = "AVALANCHE_RESCUE"
	if not m.has("recommended_tools"):
		var fallback_tools: Array[String] = ["spade", "pickaxe", "sledge_hammer", "crowbar"]
		m["recommended_tools"] = fallback_tools
	if not m.has("call_transcript"):
		m["call_transcript"] = String(m.get("fallback_message", "Mayday! Buried in snow — need extraction!"))
	return m


static func generate_bridge_rescue_mission(state: Dictionary) -> Dictionary:
	var completed := maxi(0, int(state.get("completed_missions", 0)))
	var wave := int(floor(float(completed) / float(BASE_MISSIONS.size()))) + 1
	var step_in_wave := (completed % BASE_MISSIONS.size()) + 1
	var difficulty_level := completed + 1
	# Exact measured BridgeDetail_Bridge_NorthHQ deck/railing & Water_LowerRiver surface coords
	var bridge_pos := Vector3(-226.0, 22.65, 211.2)
	var truck_stop := Vector3(-205.0, 22.35, 202.0)
	var river_pos := Vector3(-226.0, 1.75, 218.5)
	var reward_mult := 1.0 + float(difficulty_level - 1) * 0.15
	var reward_amount := int(round((22500.0 * reward_mult) / 500.0)) * 500
	var time_limit_sec := maxi(150, 270 - (difficulty_level - 1) * 6)
	var caller := "Sonia"
	var transcript := "EMERGENCY CALL: A distressed civilian is standing on the outer railing of the North HQ Bridge above the river! All 3 field rescuers must deploy in the rescue vehicle immediately — be ready to launch the Rescue Helicopter winch rope if they jump into the river!"
	return {
		"mission_key": "W%d-S%d-BRIDGE" % [wave, step_in_wave],
		"event_type": "BRIDGE_RESCUE",
		"wave": wave,
		"step_in_wave": step_in_wave,
		"difficulty_level": difficulty_level,
		"title": "Bridge Jumper — River Extraction",
		"primary_id": "M_BRIDGE",
		"secondary_id": "",
		"clue_area": "North HQ Bridge",
		"scenario": "A distressed civilian is on the North HQ Bridge railing. Drive the full rescue team there in the car, then extract them from the river using the helicopter winch rope and deliver them to Agency HQ.",
		"call_transcript": transcript,
		"recommended_tools": ["rescue_car", "rescue_helicopter", "winch_rope"],
		"requires_team_in_car": true,
		"snow_hits_required": 1,
		"ice_hits_required": 1,
		"victim_coords": Vector2(bridge_pos.x, bridge_pos.z),
		"world_pos": bridge_pos,
		"victim_pos": bridge_pos,
		"river_pos": river_pos,
		"truck_stop_pos": truck_stop,
		"drone_pos": bridge_pos + Vector3(0.0, 32.0, 0.0),
		"has_avalanche_anchor": false,
		"avalanche_pos": Vector3.ZERO,
		"remaining_victims": [],
		"modifiers": [],
		"fog_multiplier": 1.08,
		"wind_strength": 1.15,
		"avalanche_chance": 0.0,
		"avalanche_trigger_progress": -1.0,
		"time_limit_sec": time_limit_sec,
		"reward_amount": reward_amount,
		"fallback_caller": caller,
		"fallback_message": transcript,
		"next_deck": state.get("mission_deck", []),
		"last_mission_id": String(state.get("last_mission_id", "")),
	}


static func format_inr(amount: int) -> String:
	var s := str(amount)
	if s.length() <= 3:
		return "₹" + s
	var last3 := s.substr(s.length() - 3, 3)
	var rest := s.substr(0, s.length() - 3)
	var parts: Array[String] = []
	while rest.length() > 2:
		parts.push_front(rest.substr(rest.length() - 2, 2))
		rest = rest.substr(0, rest.length() - 2)
	if rest.length() > 0:
		parts.push_front(rest)
	return "₹" + ",".join(parts) + "," + last3


static func load_progress() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {
			"completed_missions": 0,
			"total_earnings": 0,
			"mission_deck": [],
			"last_mission_id": "",
		}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {
			"completed_missions": 0,
			"total_earnings": 0,
			"mission_deck": [],
			"last_mission_id": "",
		}
	return parsed as Dictionary


static func save_progress(progress: Dictionary) -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(progress, "\t"))
		f.close()
