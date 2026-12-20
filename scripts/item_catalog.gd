class_name ItemCatalog
extends RefCounted

## Complete catalog mapping ALL 30 imported GLB models from
## res://assets/tools_weapons/ to categories, ammo links, physics mass,
## hand orientation (FP & TP grip tables), and gameplay stats.

enum Category { TOOL, SHIELD, MELEE, THROWABLE, FIREARM, AMMO }

const DIR := "res://assets/tools_weapons/"

const ITEMS: Array[Dictionary] = [
	# --- 1. Curated Rescue, Clearing & Utility Tools (7) ---
	{"id": "spade", "name": "Snow Spade", "file": "Spade.glb", "cat": Category.TOOL, "mass": 2.1, "dmg": 20, "rate": 0.58, "action": "dig", "desc": "Clears snowdrifts & avalanche mounds"},
	{"id": "pickaxe", "name": "Ice Pickaxe", "file": "Pickaxe.glb", "cat": Category.TOOL, "mass": 2.8, "dmg": 42, "rate": 0.72, "action": "break", "desc": "Shatters thick ice walls & debris"},
	{"id": "sledge_hammer", "name": "Sledge Hammer", "file": "Sledge Hammer.glb", "cat": Category.TOOL, "mass": 4.8, "dmg": 58, "rate": 0.92, "action": "smash", "desc": "Breaks heavy rubble & frozen ice"},
	{"id": "axe", "name": "Fire Axe", "file": "Axe.glb", "cat": Category.TOOL, "mass": 2.4, "dmg": 34, "rate": 0.65, "action": "chop", "desc": "Chops fallen trees & wooden barricades"},
	{"id": "crowbar", "name": "Crowbar", "file": "Crowbar.glb", "cat": Category.TOOL, "mass": 2.2, "dmg": 28, "rate": 0.50, "action": "pry", "desc": "Pries open jammed doors & debris"},
	{"id": "chainsaw_pole", "name": "Chainsaw Pole", "file": "Chainsaw pole.glb", "cat": Category.TOOL, "mass": 5.2, "dmg": 22, "rate": 0.16, "action": "saw", "desc": "Hold LMB to saw timber · R to rev"},
	{"id": "wrench", "name": "Repair Wrench", "file": "Wrench.glb", "cat": Category.TOOL, "mass": 1.6, "dmg": 24, "rate": 0.45, "action": "repair", "desc": "Repairs the Kia pickup & substation gear"},

	# --- 2. Defensive Shield (1) ---
	{"id": "police_shield", "name": "Police Shield", "file": "Police Shield.glb", "cat": Category.SHIELD, "mass": 4.5, "dmg": 18, "rate": 0.58, "durability": 100, "action": "bash", "desc": "Hold RMB to block hazards & blizzard gusts"},

	# --- 3. Melee / Clearing (2) ---
	{"id": "machete", "name": "Machete", "file": "Machete.glb", "cat": Category.MELEE, "mass": 1.3, "dmg": 36, "rate": 0.44, "action": "slash", "desc": "Heavy clearing blade"},
	{"id": "pipe", "name": "Steel Pipe", "file": "Pipe.glb", "cat": Category.MELEE, "mass": 2.2, "dmg": 32, "rate": 0.54, "action": "blunt", "desc": "Heavy metal bash"},

	# --- 4. Firearm (1) + Rifle Ammo (1) ---
	{"id": "rifle", "name": "Tactical Rifle", "file": "Rifle.glb", "cat": Category.FIREARM, "mass": 3.8, "dmg": 30, "rate": 0.14, "mag": 30, "ammo": "rifle", "range": 200.0, "spread": 1.1, "recoil": 0.025, "auto": true, "scoped": true, "action": "shoot", "desc": "Hip fire with LMB · scope aim with RMB · reload with R"},
	{"id": "rifle_ammo", "name": "Rifle Ammo", "file": "Ammo Sniper.glb", "cat": Category.AMMO, "mass": 1.0, "ammo": "rifle", "grant": 30, "action": "ammo", "desc": "Restocks +30 rifle rounds"},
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
		"grip_rot": Vector3(0.0, 0.0, -90.0),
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
	# All Z-axis GLB tools verified from vertex widths: working HEAD/BLADE/CLAW is at -Z,
	# HANDLE is at +Z. Keep Y=0 so the head points forward (-Z) and X tilts it upright (+Y).
	"axe": {"grip_pos": Vector3(0.02, -0.08, 0.04), "grip_rot": Vector3(58.0, 0.0, -90.0), "grip_scale": 0.88},
	"pickaxe": {"grip_pos": Vector3(0.02, -0.06, 0.04), "grip_rot": Vector3(56.0, 0.0, -90.0), "grip_scale": 0.84},
	"sledge_hammer": {"grip_pos": Vector3(0.02, -0.08, 0.06), "grip_rot": Vector3(56.0, 0.0, -90.0), "grip_scale": 0.84},
	"crowbar": {"grip_pos": Vector3(0.02, -0.06, 0.04), "grip_rot": Vector3(54.0, 0.0, -90.0), "grip_scale": 0.88},
	"wrench": {"grip_pos": Vector3(0.01, -0.04, 0.02), "grip_rot": Vector3(52.0, 0.0, -90.0), "grip_scale": 0.92},
	"poker": {"grip_pos": Vector3(0.02, -0.06, 0.04), "grip_rot": Vector3(56.0, 0.0, -90.0), "grip_scale": 0.88},
	"spade": {"grip_pos": Vector3(0.02, -0.08, 0.02), "grip_rot": Vector3(52.0, 0.0, -90.0), "grip_scale": 0.84},
	"pitchfork": {"grip_pos": Vector3(0.02, -0.08, 0.02), "grip_rot": Vector3(54.0, 0.0, -90.0), "grip_scale": 0.80},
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

	# Firearms: verified Rifle.glb has MUZZLE at -Z and BUTTSTOCK/TRIGGER at +Z (+X down).
	# Z=-90 stands rifle upright with barrel on top (+Y), Y=0 aims muzzle straight ahead (-Z).
	"revolver": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.96},
	"shotgun": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.90},
	"shotgun_double": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.90},
	"shotgun_serrated": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"rifle": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.92},
	"rifle_alt": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.92},
	"sniper": {"grip_pos": Vector3(0.0, -0.02, 0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.88},

	# Ammo packs
	"pistol_ammo": {"grip_pos": Vector3(0.0, -0.02, 0.02), "grip_rot": Vector3(0.0, 20.0, 0.0), "grip_scale": 0.88},
	"shotgun_ammo": {"grip_pos": Vector3(0.0, -0.02, 0.02), "grip_rot": Vector3(0.0, 20.0, 0.0), "grip_scale": 0.88},
	"sniper_ammo": {"grip_pos": Vector3(0.0, -0.02, 0.02), "grip_rot": Vector3(0.0, 20.0, 0.0), "grip_scale": 0.88},
}

const ITEM_GRIP_TP_OVERRIDES: Dictionary = {
	"axe": {"grip_pos": Vector3(0.0, 0.08, 0.04), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.94},
	"pickaxe": {"grip_pos": Vector3(0.0, 0.08, 0.04), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.92},
	"sledge_hammer": {"grip_pos": Vector3(0.0, 0.08, 0.04), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.92},
	"crowbar": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.92},
	"wrench": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.92},
	"poker": {"grip_pos": Vector3(0.0, 0.06, 0.02), "grip_rot": Vector3(90.0, 0.0, 0.0), "grip_scale": 0.92},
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
	"shotgun": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"shotgun_double": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"shotgun_serrated": {"grip_pos": Vector3(0.02, 0.08, -0.04), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.96},
	"rifle": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"rifle_alt": {"grip_pos": Vector3(0.02, 0.08, -0.06), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.94},
	"sniper": {"grip_pos": Vector3(0.02, 0.08, -0.08), "grip_rot": Vector3(0.0, 0.0, -90.0), "grip_scale": 0.92},

	"pistol_ammo": {"grip_pos": Vector3(0.0, 0.04, 0.0), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.88},
	"shotgun_ammo": {"grip_pos": Vector3(0.0, 0.04, 0.0), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.88},
	"sniper_ammo": {"grip_pos": Vector3(0.0, 0.04, 0.0), "grip_rot": Vector3(0.0, 0.0, 0.0), "grip_scale": 0.88},
}

# The imported GLB origins are not uniformly placed at the hand grip. Fractions
# select the hand-contact point inside each normalized mesh AABB (0..1 per axis).
# This lets ItemController place the actual handle/grip at the bone or viewmodel
# target instead of placing an arbitrary asset origin there.
const ITEM_GRIP_ANCHORS: Dictionary = {
	# Long tools: ALL verified Z-axis GLBs have handle at +Z (fraction ~0.82..0.88),
	# working head/blade/claw at -Z (fraction ~0.0..0.25).
	"axe": Vector3(0.5, 0.5, 0.86),
	"pickaxe": Vector3(0.5, 0.5, 0.88),
	"sledge_hammer": Vector3(0.5, 0.5, 0.86),
	"crowbar": Vector3(0.5, 0.5, 0.82),
	"wrench": Vector3(0.5, 0.5, 0.78),
	"poker": Vector3(0.5, 0.5, 0.84),
	"spade": Vector3(0.5, 0.5, 0.82),
	"pitchfork": Vector3(0.5, 0.5, 0.86),
	"chainsaw_pole": Vector3(0.12, 0.5, 0.5),
	"sickle": Vector3(0.82, 0.5, 0.5),
	# Shields are held behind their face near the center; other compact items use center.
	"police_shield": Vector3(0.5, 0.28, 0.5),
	"stop_sign_shield": Vector3(0.5, 0.25, 0.5),
	"garbage_lid_shield": Vector3(0.5, 0.25, 0.5),
	# Blades/bats are held near the handle end, opposite their tip.
	"baseball_bat": Vector3(0.5, 0.5, 0.88),
	"pipe": Vector3(0.5, 0.5, 0.82),
	"police_baton": Vector3(0.5, 0.5, 0.82),
	"dagger": Vector3(0.5, 0.5, 0.88),
	"hunters_knife": Vector3(0.5, 0.5, 0.88),
	"machete": Vector3(0.5, 0.5, 0.84),
	# Firearm grips sit at receiver/trigger (near +Z stock); muzzle points -Z.
	"revolver": Vector3(0.5, 0.18, 0.68),
	"shotgun": Vector3(0.5, 0.22, 0.68),
	"shotgun_double": Vector3(0.5, 0.22, 0.68),
	"shotgun_serrated": Vector3(0.5, 0.22, 0.68),
	"rifle": Vector3(0.32, 0.5, 0.68),
	"rifle_alt": Vector3(0.32, 0.5, 0.68),
	"sniper": Vector3(0.32, 0.5, 0.70),
	"gasoline_bomb": Vector3(0.5, 0.22, 0.5),
	"pistol_ammo": Vector3(0.5, 0.5, 0.5),
	"shotgun_ammo": Vector3(0.5, 0.5, 0.5),
	"sniper_ammo": Vector3(0.5, 0.5, 0.5),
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


static func get_grip_anchor(item_id: String, bounds: AABB) -> Vector3:
	var fraction: Vector3 = ITEM_GRIP_ANCHORS.get(item_id, Vector3(0.5, 0.5, 0.5)) as Vector3
	return bounds.position + bounds.size * fraction


static func apply_grip_transform(node: Node3D, item_id: String, grip: Dictionary, normalized_bounds: AABB, first_person := false) -> void:
	var g_pos: Vector3 = grip.get("grip_pos", Vector3.ZERO) as Vector3
	var g_rot: Vector3 = grip.get("grip_rot", Vector3.ZERO) as Vector3
	var g_scale: float = float(grip.get("grip_scale", 1.0))
	if first_person:
		# Camera-close models otherwise dominate the screen. Keep the real grip
		# point fixed while reducing the visible model size slightly.
		g_scale *= 0.82
	node.rotation_degrees = g_rot
	var parent_scale := 1.0
	var parent_3d := node.get_parent() as Node3D
	if parent_3d is BoneAttachment3D:
		var basis_scale: Vector3 = parent_3d.global_transform.basis.get_scale()
		var max_parent_scale: float = maxf(basis_scale.x, maxf(basis_scale.y, basis_scale.z))
		if max_parent_scale > 0.01:
			parent_scale = 1.0 / max_parent_scale
	var scale_adjust: float = g_scale * parent_scale
	var anchor: Vector3 = get_grip_anchor(item_id, normalized_bounds)
	var rot_basis := Basis.from_euler(Vector3(deg_to_rad(g_rot.x), deg_to_rad(g_rot.y), deg_to_rad(g_rot.z)))
	# The imported scene root is not consistently at its physical handle. Place
	# the chosen point on the model bounds directly at the attachment hand.
	node.position = g_pos - rot_basis * (anchor * scale_adjust)
	node.scale = node.scale * scale_adjust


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
	var id_s: String = String(d.get("id", item_id))
	const TARGET_LENGTHS: Dictionary = {
		"spade": 1.15,
		"pickaxe": 0.90,
		"sledge_hammer": 0.95,
		"axe": 0.80,
		"crowbar": 0.70,
		"chainsaw_pole": 1.05,
		"rifle": 0.92,
		"police_shield": 0.95,
		"machete": 0.55,
		"pipe": 0.65,
		"wrench": 0.35,
		"rifle_ammo": 0.25,
	}
	var want_len: float = float(TARGET_LENGTHS.get(id_s, 0.75))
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
