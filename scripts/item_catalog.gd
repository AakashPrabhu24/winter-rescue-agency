class_name ItemCatalog
extends RefCounted

## Complete catalog mapping ALL 30 imported GLB models from
## res://assets/tools_weapons/ to categories, ammo links, physics mass,
## hand orientation, and gameplay stats.

enum Category { TOOL, SHIELD, MELEE, THROWABLE, FIREARM, AMMO }

const DIR := "res://assets/tools_weapons/"

const ITEMS: Array[Dictionary] = [
	# --- 1. Rescue, Clearing & Utility Tools (10) ---
	{"id": "axe", "name": "Fire Axe", "file": "Axe.glb", "cat": Category.TOOL, "mass": 2.4, "dmg": 34, "rate": 0.65, "action": "chop", "desc": "Chops fallen trees, branches & wooden barricades"},
	{"id": "chainsaw_pole", "name": "Chainsaw Pole", "file": "Chainsaw pole.glb", "cat": Category.TOOL, "mass": 5.2, "dmg": 22, "rate": 0.16, "action": "saw", "desc": "Hold LMB to saw timber & barricades · R to rev"},
	{"id": "spade", "name": "Snow Spade", "file": "Spade.glb", "cat": Category.TOOL, "mass": 2.1, "dmg": 20, "rate": 0.58, "action": "dig", "desc": "Clears snowdrifts blocking roads & doors"},
	{"id": "pickaxe", "name": "Ice Pickaxe", "file": "Pickaxe.glb", "cat": Category.TOOL, "mass": 2.8, "dmg": 42, "rate": 0.72, "action": "break", "desc": "Shatters thick ice walls & frozen locks"},
	{"id": "sledge_hammer", "name": "Sledge Hammer", "file": "Sledge Hammer.glb", "cat": Category.TOOL, "mass": 4.8, "dmg": 58, "rate": 0.92, "action": "smash", "desc": "Breaks concrete debris & heavy rubble"},
	{"id": "crowbar", "name": "Crowbar", "file": "Crowbar.glb", "cat": Category.TOOL, "mass": 2.2, "dmg": 28, "rate": 0.50, "action": "pry", "desc": "Pries open jammed doors & supply caches"},
	{"id": "wrench", "name": "Repair Wrench", "file": "Wrench.glb", "cat": Category.TOOL, "mass": 1.6, "dmg": 24, "rate": 0.45, "action": "repair", "desc": "Repairs the Kia pickup & substation gear"},
	{"id": "pitchfork", "name": "Pitchfork", "file": "Pitchfork.glb", "cat": Category.TOOL, "mass": 2.3, "dmg": 26, "rate": 0.55, "action": "thrust", "desc": "Clears brush, hay & light snow cover"},
	{"id": "poker", "name": "Fire Poker", "file": "Poker.glb", "cat": Category.TOOL, "mass": 1.4, "dmg": 22, "rate": 0.44, "action": "thrust", "desc": "Tends cabin fireplaces & light clearing"},
	{"id": "sickle", "name": "Sickle", "file": "Sickle.glb", "cat": Category.TOOL, "mass": 0.9, "dmg": 24, "rate": 0.36, "action": "slash", "desc": "Cuts snowy shrubs, ropes & brush"},

	# --- 2. Defensive Shields (3) ---
	{"id": "police_shield", "name": "Police Shield", "file": "Police Shield.glb", "cat": Category.SHIELD, "mass": 4.5, "dmg": 18, "rate": 0.58, "durability": 100, "desc": "Hold RMB to block hazards & blizzard gusts"},
	{"id": "stop_sign_shield", "name": "Stop Sign Shield", "file": "Stop Sign Shield.glb", "cat": Category.SHIELD, "mass": 3.6, "dmg": 20, "rate": 0.62, "durability": 70, "desc": "Medium improvised riot shield"},
	{"id": "garbage_lid_shield", "name": "Garbage Lid Shield", "file": "Garbage Lid Shield.glb", "cat": Category.SHIELD, "mass": 2.0, "dmg": 14, "rate": 0.48, "durability": 45, "desc": "Light improvised shield"},

	# --- 3. Melee & Close-Range (6) ---
	{"id": "baseball_bat", "name": "Baseball Bat", "file": "Baseball Bat.glb", "cat": Category.MELEE, "mass": 1.5, "dmg": 30, "rate": 0.52, "action": "blunt", "desc": "Blunt knockback swing"},
	{"id": "pipe", "name": "Steel Pipe", "file": "Pipe.glb", "cat": Category.MELEE, "mass": 2.2, "dmg": 32, "rate": 0.54, "action": "blunt", "desc": "Heavy metal bash"},
	{"id": "police_baton", "name": "Police Baton", "file": "Police Baton.glb", "cat": Category.MELEE, "mass": 1.0, "dmg": 24, "rate": 0.38, "action": "blunt", "desc": "Fast tactical baton strike"},
	{"id": "dagger", "name": "Dagger", "file": "Dagger.glb", "cat": Category.MELEE, "mass": 0.6, "dmg": 22, "rate": 0.30, "action": "slash", "desc": "Quick close-range blade"},
	{"id": "hunters_knife", "name": "Hunter's Knife", "file": "Hunters Knife.glb", "cat": Category.MELEE, "mass": 0.7, "dmg": 26, "rate": 0.32, "action": "slash", "desc": "Cuts ropes, tarps & ice straps"},
	{"id": "machete", "name": "Machete", "file": "Machete.glb", "cat": Category.MELEE, "mass": 1.3, "dmg": 36, "rate": 0.44, "action": "slash", "desc": "Heavy clearing blade"},

	# --- 4. Throwable / Heat (1) ---
	{"id": "gasoline_bomb", "name": "Gasoline Bomb", "file": "Gasoline Bomb.glb", "cat": Category.THROWABLE, "mass": 0.8, "dmg": 65, "rate": 0.90, "action": "throw_fire", "desc": "Throw to create a timed heat/fire melt zone"},

	# --- 5. Firearms (7) ---
	{"id": "revolver", "name": "Revolver", "file": "Revolver.glb", "cat": Category.FIREARM, "mass": 1.4, "dmg": 46, "rate": 0.48, "mag": 6, "ammo": "pistol", "range": 140.0, "spread": 0.6, "recoil": 0.045, "desc": "Uses Pistol Ammo"},
	{"id": "shotgun", "name": "Pump Shotgun", "file": "Shotgun.glb", "cat": Category.FIREARM, "mass": 3.4, "dmg": 18, "rate": 0.78, "mag": 6, "ammo": "shotgun", "pellets": 7, "range": 55.0, "spread": 5.2, "recoil": 0.075, "desc": "Uses Shotgun Ammo · 7 pellets"},
	{"id": "shotgun_double", "name": "Double-Barrel Shotgun", "file": "Shotgun Double Barrel.glb", "cat": Category.FIREARM, "mass": 3.6, "dmg": 22, "rate": 0.55, "mag": 2, "ammo": "shotgun", "pellets": 8, "range": 48.0, "spread": 6.4, "recoil": 0.095, "desc": "Uses Shotgun Ammo · heavy kick"},
	{"id": "shotgun_serrated", "name": "Serrated Shotgun", "file": "Shotgun Serrated.glb", "cat": Category.FIREARM, "mass": 3.5, "dmg": 20, "rate": 0.68, "mag": 5, "ammo": "shotgun", "pellets": 7, "range": 52.0, "spread": 5.6, "recoil": 0.082, "desc": "Uses Shotgun Ammo"},
	{"id": "rifle", "name": "Tactical Rifle", "file": "Rifle.glb", "cat": Category.FIREARM, "mass": 3.8, "dmg": 30, "rate": 0.14, "mag": 30, "ammo": "pistol", "range": 200.0, "spread": 1.1, "recoil": 0.025, "auto": true, "desc": "Auto/semi carbine"},
	{"id": "rifle_alt", "name": "Assault Carbine", "file": "Rifle-yyW7pc4MG0.glb", "cat": Category.FIREARM, "mass": 3.9, "dmg": 32, "rate": 0.16, "mag": 28, "ammo": "pistol", "range": 210.0, "spread": 0.9, "recoil": 0.028, "auto": true, "desc": "Long-barrel assault carbine"},
	{"id": "sniper", "name": "Sniper Rifle", "file": "Sniper.glb", "cat": Category.FIREARM, "mass": 4.9, "dmg": 110, "rate": 1.15, "mag": 5, "ammo": "sniper", "range": 450.0, "spread": 0.08, "recoil": 0.09, "scoped": true, "desc": "Uses Sniper Ammo · RMB scope"},

	# --- 6. Ammo Packs (3) ---
	{"id": "pistol_ammo", "name": "Pistol Ammo Box", "file": "Pistol Ammo.glb", "cat": Category.AMMO, "mass": 0.9, "ammo": "pistol", "grant": 30, "desc": "Restocks +30 pistol/rifle rounds"},
	{"id": "shotgun_ammo", "name": "Shotgun Shells", "file": "Ammo Shotgun.glb", "cat": Category.AMMO, "mass": 1.1, "ammo": "shotgun", "grant": 14, "desc": "Restocks +14 shotgun shells"},
	{"id": "sniper_ammo", "name": "Sniper Ammo Box", "file": "Ammo Sniper.glb", "cat": Category.AMMO, "mass": 1.0, "ammo": "sniper", "grant": 10, "desc": "Restocks +10 sniper rounds"},
]

static var _by_id: Dictionary = {}
static var _scene_cache: Dictionary = {}


static func get_item(item_id: String) -> Dictionary:
	if _by_id.is_empty():
		for d in ITEMS:
			_by_id[String(d["id"])] = d
	return _by_id.get(item_id, {})


static func get_all_ids() -> Array[String]:
	var out: Array[String] = []
	for d in ITEMS:
		out.append(String(d["id"]))
	return out


static func get_path_for(item_id: String) -> String:
	var d := get_item(item_id)
	return DIR + String(d.get("file", ""))


static func load_mesh_instance(item_id: String) -> Node3D:
	var path := get_path_for(item_id)
	if not ResourceLoader.exists(path):
		push_warning("ItemCatalog: missing " + path)
		return null
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path) as PackedScene
	var packed := _scene_cache[path] as PackedScene
	if packed == null:
		return null
	return packed.instantiate() as Node3D


static func normalize_item_scale(node: Node3D, item_id: String) -> AABB:
	# Compute raw mesh AABB and scale consistently to realistic handheld/world meters
	var aabb := _compute_aabb(node)
	var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if max_dim < 0.001:
		return AABB(Vector3(-0.15, -0.15, -0.15), Vector3(0.3, 0.3, 0.3))
	var d := get_item(item_id)
	var cat := int(d.get("cat", Category.TOOL))
	var want_len := 0.85
	match cat:
		Category.AMMO: want_len = 0.34
		Category.THROWABLE: want_len = 0.32
		Category.SHIELD: want_len = 1.05
		Category.FIREARM:
			var id_s := String(d.get("id", ""))
			want_len = 1.18 if id_s == "sniper" else (0.34 if id_s == "revolver" else 0.92)
		Category.MELEE:
			var id_m := String(d.get("id", ""))
			want_len = 0.42 if id_m in ["dagger", "hunters_knife"] else 0.82
		Category.TOOL:
			var id_t := String(d.get("id", ""))
			want_len = 1.45 if id_t in ["chainsaw_pole", "spade", "pitchfork"] else (0.92 if id_t in ["axe", "pickaxe", "sledge_hammer", "crowbar", "poker"] else 0.52)
	var s := want_len / max_dim
	node.scale = Vector3(s, s, s)
	var scaled_aabb := AABB(aabb.position * s, aabb.size * s)
	return scaled_aabb


static func _compute_aabb(node: Node) -> AABB:
	var out := AABB()
	var first := true
	for n in node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != node:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var a := xf * mi.get_aabb()
		out = a if first else out.merge(a)
		first = false
	if node is MeshInstance3D:
		var root_mi := node as MeshInstance3D
		if root_mi.mesh != null:
			var ra := root_mi.get_aabb()
			out = ra if first else out.merge(ra)
			first = false
	return out
