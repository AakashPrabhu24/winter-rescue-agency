class_name ItemCatalog
extends RefCounted

## Complete catalog mapping ALL 30 imported GLB models from
## res://assets/tools_weapons/ to categories, ammo links, physics mass,
## hand orientation (FP & TP grip tables), and gameplay stats.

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
	{"id": "police_shield", "name": "Police Shield", "file": "Police Shield.glb", "cat": Category.SHIELD, "mass": 4.5, "dmg": 18, "rate": 0.58, "durability": 100, "action": "bash", "desc": "Hold RMB to block hazards & blizzard gusts"},
	{"id": "stop_sign_shield", "name": "Stop Sign Shield", "file": "Stop Sign Shield.glb", "cat": Category.SHIELD, "mass": 3.6, "dmg": 20, "rate": 0.62, "durability": 70, "action": "bash", "desc": "Medium improvised riot shield"},
	{"id": "garbage_lid_shield", "name": "Garbage Lid Shield", "file": "Garbage Lid Shield.glb", "cat": Category.SHIELD, "mass": 2.0, "dmg": 14, "rate": 0.48, "durability": 45, "action": "bash", "desc": "Light improvised shield"},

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
	{"id": "revolver", "name": "Revolver", "file": "Revolver.glb", "cat": Category.FIREARM, "mass": 1.4, "dmg": 46, "rate": 0.48, "mag": 6, "ammo": "pistol", "range": 140.0, "spread": 0.6, "recoil": 0.045, "action": "shoot", "desc": "Uses Pistol Ammo"},
	{"id": "shotgun", "name": "Pump Shotgun", "file": "Shotgun.glb", "cat": Category.FIREARM, "mass": 3.4, "dmg": 18, "rate": 0.78, "mag": 6, "ammo": "shotgun", "pellets": 7, "range": 55.0, "spread": 5.2, "recoil": 0.075, "action": "shoot", "desc": "Uses Shotgun Ammo · 7 pellets"},
	{"id": "shotgun_double", "name": "Double-Barrel Shotgun", "file": "Shotgun Double Barrel.glb", "cat": Category.FIREARM, "mass": 3.6, "dmg": 22, "rate": 0.55, "mag": 2, "ammo": "shotgun", "pellets": 8, "range": 48.0, "spread": 6.4, "recoil": 0.095, "action": "shoot", "desc": "Uses Shotgun Ammo · heavy kick"},
	{"id": "shotgun_serrated", "name": "Serrated Shotgun", "file": "Shotgun Serrated.glb", "cat": Category.FIREARM, "mass": 3.5, "dmg": 20, "rate": 0.68, "mag": 5, "ammo": "shotgun", "pellets": 7, "range": 52.0, "spread": 5.6, "recoil": 0.082, "action": "shoot", "desc": "Uses Shotgun Ammo"},
	{"id": "rifle", "name": "Tactical Rifle", "file": "Rifle.glb", "cat": Category.FIREARM, "mass": 3.8, "dmg": 30, "rate": 0.14, "mag": 30, "ammo": "pistol", "range": 200.0, "spread": 1.1, "recoil": 0.025, "auto": true, "action": "shoot", "desc": "Auto/semi carbine"},
	{"id": "rifle_alt", "name": "Assault Carbine", "file": "Rifle-yyW7pc4MG0.glb", "cat": Category.FIREARM, "mass": 3.9, "dmg": 32, "rate": 0.16, "mag": 28, "ammo": "pistol", "range": 210.0, "spread": 0.9, "recoil": 0.028, "auto": true, "action": "shoot", "desc": "Long-barrel assault carbine"},
	{"id": "sniper", "name": "Sniper Rifle", "file": "Sniper.glb", "cat": Category.FIREARM, "mass": 4.9, "dmg": 110, "rate": 1.15, "mag": 5, "ammo": "sniper", "range": 450.0, "spread": 0.08, "recoil": 0.09, "scoped": true, "action": "shoot", "desc": "Uses Sniper Ammo · RMB scope"},

	# --- 6. Ammo Packs (3) ---
	{"id": "pistol_ammo", "name": "Pistol Ammo Box", "file": "Pistol Ammo.glb", "cat": Category.AMMO, "mass": 0.9, "ammo": "pistol", "grant": 30, "action": "ammo", "desc": "Restocks +30 pistol/rifle rounds"},
	{"id": "shotgun_ammo", "name": "Shotgun Shells", "file": "Ammo Shotgun.glb", "cat": Category.AMMO, "mass": 1.1, "ammo": "shotgun", "grant": 14, "action": "ammo", "desc": "Restocks +14 shotgun shells"},
	{"id": "sniper_ammo", "name": "Sniper Ammo Box", "file": "Ammo Sniper.glb", "cat": Category.AMMO, "mass": 1.0, "ammo": "sniper", "grant": 10, "action": "ammo", "desc": "Restocks +10 sniper rounds"},
]

# Default per-category grips (Euler degrees in grip_rot).
# Derived from real GLB AABB inspections: most assets lie flat in XZ (thin along Y),
# so Z=-90 stands side-profiles upright in YZ; shields rotate X=90 to face forward.
const CATEGORY_GRIP_FP: Dictionary = {
	Category.TOOL: {
		"grip_pos": Vector3(0.02, -0.06, -0.05),
		"grip_rot": Vector3(68.0, 0.0, -90.0),
		"grip_scale": 0.90,
	},
	Category.SHIELD: {
		"grip_pos": Vector3(-0.08, -0.06, 0.06),
		"grip_rot": Vector3(90.0, 0.0, 0.0),
		"grip_scale": 0.62,
	},
	Category.MELEE: {
		"grip_pos": Vector3(0.0, -0.05, -0.04),
		"grip_rot": Vector3(64.0, 0.0, -90.0),
		"grip_scale": 0.92,
	},
	Category.THROWABLE: {
		"grip_pos": Vector3(0.0, -0.02, 0.04),
		"grip_rot": Vector3(12.0, -18.0, 0.0),
		"grip_scale": 0.85,
	},
	Category.FIREARM: {
		"grip_pos": Vector3(0.0, -0.02, 0.0),
		"grip_rot": Vector3(0.0, 0.0, -90.0),
		"grip_scale": 0.92,
	},
	Category.AMMO: {
		"grip_pos": Vector3(0.0, -0.02, 0.0),
		"grip_rot": Vector3(0.0, 0.0, 0.0),
		"grip_scale": 0.90,
	},
}

const CATEGORY_GRIP_TP: Dictionary = {
	Category.TOOL: {
		"grip_pos": Vector3(0.0, 0.06, 0.04),
		"grip_rot": Vector3(0.0, 0.0, 0.0),
		"grip_scale": 0.95,
	},
	Category.SHIELD: {
		"grip_pos": Vector3(-0.06, 0.08, -0.10),
		"grip_rot": Vector3(90.0, 90.0, 0.0),
		"grip_scale": 0.72,
	},
	Category.MELEE: {
		"grip_pos": Vector3(0.0, 0.06, 0.02),
		"grip_rot": Vector3(0.0, 0.0, 0.0),
		"grip_scale": 0.95,
	},
	Category.THROWABLE: {
		"grip_pos": Vector3(0.0, 0.05, 0.02),
		"grip_rot": Vector3(0.0, 0.0, 0.0),
		"grip_scale": 0.85,
	},
	Category.FIREARM: {
		"grip_pos": Vector3(0.02, 0.08, -0.06),
		"grip_rot": Vector3(0.0, 180.0, -90.0),
		"grip_scale": 0.95,
	},
	Category.AMMO: {
		"grip_pos": Vector3(0.0, 0.04, 0.0),
		"grip_rot": Vector3(0.0, 0.0, 0.0),
		"grip_scale": 0.90,
	},
}

# Per-item grip overrides for exact handle, blade, and muzzle alignment (all 30 GLBs audited).
const ITEM_GRIP_FP_OVERRIDES: Dictionary = {
	# Tools: +Z head assets flip with Y=180 so blade/head points forward & up away from camera.
	"axe": {"grip_pos": Vector3(0.03, -0.14, 0.08), "grip_rot": Vector3(68.0, 180.0, -90.0), "grip_scale": 0.86},
	"pickaxe": {"grip_pos": Vector3(0.02, -0.14, 0.08), "grip_rot": Vector3(66.0, 180.0, -90.0), "grip_scale": 0.84},
	"sledge_hammer": {"grip_pos": Vector3(0.03, -0.16, 0.12), "grip_rot": Vector3(66.0, 180.0, -90.0), "grip_scale": 0.82},
	"crowbar": {"grip_pos": Vector3(0.02, -0.10, 0.06), "grip_rot": Vector3(62.0, 180.0, -90.0), "grip_scale": 0.88},
	"wrench": {"grip_pos": Vector3(0.01, -0.06, 0.02), "grip_rot": Vector3(58.0, 180.0, -90.0), "grip_scale": 0.92},
	"poker": {"grip_pos": Vector3(0.02, -0.10, 0.06), "grip_rot": Vector3(64.0, 180.0, -90.0), "grip_scale": 0.88},
	# Tools: -Z head/tip assets point forward directly.
	"spade": {"grip_pos": Vector3(0.02, -0.14, -0.04), "grip_rot": Vector3(64.0, 0.0, -90.0), "grip_scale": 0.80},
	"pitchfork": {"grip_pos": Vector3(0.02, -0.14, -0.06), "grip_rot": Vector3(64.0, 0.0, -90.0), "grip_scale": 0.78},
	# Tools: X-axis assets.
	"chainsaw_pole": {"grip_pos": Vector3(0.02, -0.12, -0.16), "grip_rot": Vector3(-8.0, 90.0, 0.0), "grip_scale": 0.76},
	"sickle": {"grip_pos": Vector3(0.04, -0.04, 0.02), "grip_rot": Vector3(18.0, -90.0, 0.0), "grip_scale": 0.72},

	# Shields: broad side facing forward (-Z), kept clear of camera near plane.
	"police_shield": {"grip_pos": Vector3(-0.08, -0.08, 0.06), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.56},
	"stop_sign_shield": {"grip_pos": Vector3(-0.08, -0.04, 0.06), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.58},
	"garbage_lid_shield": {"grip_pos": Vector3(-0.08, -0.04, 0.06), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.56},

	# Melee: -Z tip/blade assets point forward & slightly upright.
	"baseball_bat": {"grip_pos": Vector3(0.02, -0.12, 0.02), "grip_rot": Vector3(64.0, 0.0, -90.0), "grip_scale": 0.90},
	"pipe": {"grip_pos": Vector3(0.02, -0.10, 0.02), "grip_rot": Vector3(62.0, 0.0, -90.0), "grip_scale": 0.88},
	"police_baton": {"grip_pos": Vector3(0.0, -0.06, 0.0), "grip_rot": Vector3(62.0, 0.0, -90.0), "grip_scale": 0.95},
	"dagger": {"grip_pos": Vector3(0.0, -0.03, 0.04), "grip_rot": Vector3(24.0, 0.0, -90.0), "grip_scale": 0.96},
	"hunters_knife": {"grip_pos": Vector3(0.0, -0.03, 0.04), "grip_rot": Vector3(22.0, 0.0, -90.0), "grip_scale": 0.96},
	"machete": {"grip_pos": Vector3(0.02, -0.08, 0.08), "grip_rot": Vector3(48.0, 0.0, -90.0), "grip_scale": 0.90},

	# Throwable: upright along Y.
	"gasoline_bomb": {"grip_pos": Vector3(0.0, -0.04, 0.06), "grip_rot": Vector3(12.0, -18.0, 0.0), "grip_scale": 0.82},

	# Firearms: upright in YZ plane with muzzle along -Z and grip/stock down (-Y).
	"revolver": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.96},
	"shotgun": {"grip_pos": Vector3(0.0, -0.03, -0.04), "grip_rot": Vector3(0.0, 180.0, -90.0), "grip_scale": 0.90},
	"shotgun_double": {"grip_pos": Vector3(0.0, -0.03, -0.04), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.90},
	"shotgun_serrated": {"grip_pos": Vector3(0.0, -0.03, -0.02), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"rifle": {"grip_pos": Vector3(0.0, -0.03, -0.04), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.88},
	"rifle_alt": {"grip_pos": Vector3(0.0, -0.03, -0.04), "grip_rot": Vector3(0.0, 180.0, -90.0), "grip_scale": 0.88},
	"sniper": {"grip_pos": Vector3(0.0, -0.04, -0.08), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.84},

	# Ammo packs
	"pistol_ammo": {"grip_pos": Vector3(0.0, -0.02, 0.02), "grip_rot": Vector3(0.0, 20.0, 0.0), "grip_scale": 0.88},
	"shotgun_ammo": {"grip_pos": Vector3(0.0, -0.02, 0.02), "grip_rot": Vector3(0.0, 20.0, 0.0), "grip_scale": 0.88},
	"sniper_ammo": {"grip_pos": Vector3(0.0, -0.02, 0.02), "grip_rot": Vector3(0.0, 20.0, 0.0), "grip_scale": 0.88},
}

const ITEM_GRIP_TP_OVERRIDES: Dictionary = {
	"axe": {"grip_pos": Vector3(0.0, 0.08, 0.04), "grip_rot": Vector3(90.0, 180.0, 0.0), "grip_scale": 0.94},
	"pickaxe": {"grip_pos": Vector3(0.0, 0.08, 0.04), "grip_rot": Vector3(90.0, 180.0, 0.0), "grip_scale": 0.92},
	"sledge_hammer": {"grip_pos": Vector3(0.0, 0.08, 0.04), "grip_rot": Vector3(90.0, 180.0, 0.0), "grip_scale": 0.92},
	"crowbar": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 180.0, 0.0), "grip_scale": 0.92},
	"wrench": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 180.0, 0.0), "grip_scale": 0.92},
	"poker": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 180.0, 0.0), "grip_scale": 0.92},
	"spade": {"grip_pos": Vector3(0.0, 0.08, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.90},
	"pitchfork": {"grip_pos": Vector3(0.0, 0.08, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.88},
	"chainsaw_pole": {"grip_pos": Vector3(0.02, 0.08, 0.0), "grip_rot": Vector3(0.0, 90.0, 0.0), "grip_scale": 0.86},
	"sickle": {"grip_pos": Vector3(0.02, 0.06, 0.0), "grip_rot": Vector3(0.0, -90.0, 0.0), "grip_scale": 0.82},

	"police_shield": {"grip_pos": Vector3(-0.08, 0.08, -0.10), "grip_rot": Vector3(90.0, 90.0, 0.0), "grip_scale": 0.70},
	"stop_sign_shield": {"grip_pos": Vector3(-0.06, 0.08, -0.10), "grip_rot": Vector3(90.0, 90.0, 0.0), "grip_scale": 0.72},
	"garbage_lid_shield": {"grip_pos": Vector3(-0.06, 0.08, -0.10), "grip_rot": Vector3(90.0, 90.0, 0.0), "grip_scale": 0.70},

	"baseball_bat": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.94},
	"pipe": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.92},
	"police_baton": {"grip_pos": Vector3(0.0, 0.05, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.96},
	"dagger": {"grip_pos": Vector3(0.0, 0.05, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.96},
	"hunters_knife": {"grip_pos": Vector3(0.0, 0.05, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.96},
	"machete": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.94},

	"gasoline_bomb": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.85},

	"revolver": {"grip_pos": Vector3(0.02, 0.08, -0.02), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.98},
	"shotgun": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 180.0, -90.0), "grip_scale": 0.94},
	"shotgun_double": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"shotgun_serrated": {"grip_pos": Vector3(0.02, 0.08, -0.04), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.96},
	"rifle": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"rifle_alt": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 180.0, -90.0), "grip_scale": 0.94},
	"sniper": {"grip_pos": Vector3(0.02, 0.08, -0.08), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.92},

	"pistol_ammo": {"grip_pos": Vector3(0.0, 0.04, 0.0), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.88},
	"shotgun_ammo": {"grip_pos": Vector3(0.0, 0.04, 0.0), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.88},
	"sniper_ammo": {"grip_pos": Vector3(0.0, 0.04, 0.0), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.88},
}

static var _by_id: Dictionary = {}
static var _scene_cache: Dictionary = {}


static func get_item(item_id: String) -> Dictionary:
	if _by_id.is_empty():
		for d: Dictionary in ITEMS:
			_by_id[String(d["id"])] = d
	return _by_id.get(item_id, {})


static func get_all_ids() -> Array[String]:
	var out: Array[String] = []
	for d: Dictionary in ITEMS:
		out.append(String(d["id"]))
	return out


static func get_path_for(item_id: String) -> String:
	var d: Dictionary = get_item(item_id)
	return DIR + String(d.get("file", ""))


static func get_grip_fp(item_id: String) -> Dictionary:
	var d: Dictionary = get_item(item_id)
	var cat: int = int(d.get("cat", Category.TOOL))
	var base: Dictionary = CATEGORY_GRIP_FP.get(cat, {
		"grip_pos": Vector3.ZERO,
		"grip_rot": Vector3.ZERO,
		"grip_scale": 1.0,
	})
	var ovr: Dictionary = ITEM_GRIP_FP_OVERRIDES.get(item_id, {})
	return {
		"grip_pos": ovr.get("grip_pos", base["grip_pos"]) as Vector3,
		"grip_rot": ovr.get("grip_rot", base["grip_rot"]) as Vector3,
		"grip_scale": float(ovr.get("grip_scale", base["grip_scale"])),
	}


static func get_grip_tp(item_id: String) -> Dictionary:
	var d: Dictionary = get_item(item_id)
	var cat: int = int(d.get("cat", Category.TOOL))
	var base: Dictionary = CATEGORY_GRIP_TP.get(cat, {
		"grip_pos": Vector3.ZERO,
		"grip_rot": Vector3.ZERO,
		"grip_scale": 1.0,
	})
	var ovr: Dictionary = ITEM_GRIP_TP_OVERRIDES.get(item_id, {})
	return {
		"grip_pos": ovr.get("grip_pos", base["grip_pos"]) as Vector3,
		"grip_rot": ovr.get("grip_rot", base["grip_rot"]) as Vector3,
		"grip_scale": float(ovr.get("grip_scale", base["grip_scale"])),
	}


static func is_left_hand_item(item_id: String) -> bool:
	var d: Dictionary = get_item(item_id)
	return int(d.get("cat", Category.TOOL)) == Category.SHIELD


static func load_mesh_instance(item_id: String) -> Node3D:
	var path: String = get_path_for(item_id)
	if not ResourceLoader.exists(path):
		push_warning("ItemCatalog: missing " + path)
		return null
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path) as PackedScene
	var packed: PackedScene = _scene_cache[path] as PackedScene
	if packed == null:
		return null
	return packed.instantiate() as Node3D


static func normalize_item_scale(node: Node3D, item_id: String) -> AABB:
	# Compute raw mesh AABB and scale consistently to realistic handheld/world meters
	var aabb: AABB = _compute_aabb(node)
	var max_dim: float = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if max_dim < 0.001:
		return AABB(Vector3(-0.15, -0.15, -0.15), Vector3(0.3, 0.3, 0.3))
	var d: Dictionary = get_item(item_id)
	var cat: int = int(d.get("cat", Category.TOOL))
	var want_len: float = 0.85
	match cat:
		Category.AMMO: want_len = 0.34
		Category.THROWABLE: want_len = 0.32
		Category.SHIELD: want_len = 1.05
		Category.FIREARM:
			var id_s: String = String(d.get("id", ""))
			want_len = 1.18 if id_s == "sniper" else (0.34 if id_s == "revolver" else 0.92)
		Category.MELEE:
			var id_m: String = String(d.get("id", ""))
			want_len = 0.42 if id_m in ["dagger", "hunters_knife"] else 0.82
		Category.TOOL:
			var id_t: String = String(d.get("id", ""))
			want_len = 1.45 if id_t in ["chainsaw_pole", "spade", "pitchfork"] else (0.92 if id_t in ["axe", "pickaxe", "sledge_hammer", "crowbar", "poker"] else 0.52)
	var s: float = want_len / max_dim
	node.scale = Vector3(s, s, s)
	var scaled_aabb: AABB = AABB(aabb.position * s, aabb.size * s)
	return scaled_aabb


static func _compute_aabb(node: Node) -> AABB:
	var out: AABB = AABB()
	var first: bool = true
	for n: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf: Transform3D = Transform3D.IDENTITY
		var cur: Node = mi
		while cur != null and cur != node:
			if cur is Node3D:
				xf = (cur as Node3D).transform * xf
			cur = cur.get_parent()
		var a: AABB = xf * mi.get_aabb()
		out = a if first else out.merge(a)
		first = false
	if node is MeshInstance3D:
		var root_mi: MeshInstance3D = node as MeshInstance3D
		if root_mi.mesh != null:
			var ra: AABB = root_mi.get_aabb()
			out = ra if first else out.merge(ra)
			first = false
	return out
