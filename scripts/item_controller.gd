class_name ItemController
extends Node3D

## Modular equipable tool/weapon controller for ALL 30 Weapons Pack 002 items.
## Features:
## - Explicit State Machine (IDLE, EQUIPPING, USING, BLOCKING, RELOADING, THROWING)
## - Normalized FP (Viewmodel) & TP (BoneAttachment3D Wrist.R/Wrist.L) grips
## - Bug-free drop/throw with forward clearance raycast & 0.35s player collision exemption
## - Category-specific 1st- and 3rd-person procedural animations + hit-stop + chainsaw rev
## - Emits `item_used(item_id, action, hit_pos, hit_collider)` for MissionManager hooks

signal item_used(item_id: String, action: String, hit_pos: Vector3, hit_collider: Node)

const ItemCatalogScript := preload("res://scripts/item_catalog.gd")
const PickupableItemScript := preload("res://scripts/pickupable_item.gd")
const UITheme := preload("res://scripts/ui_theme.gd")

enum State { IDLE, EQUIPPING, USING, BLOCKING, RELOADING, THROWING }

const MAX_SLOTS: int = 2
const MAX_RESERVE_AMMO_PER_TYPE: int = 300
const EQUIP_DURATION: float = 0.18
const HIT_STOP_DURATION: float = 0.045
const DROP_CLEARANCE_DIST: float = 1.15
const COLLISION_EXEMPT_TIME: float = 0.35

var hotbar: Array[String] = ["spade", "pickaxe"]
var active_slot: int = 0
var state: State = State.IDLE
var mag_ammo: Dictionary = {}
var reserve_ammo: Dictionary = {"rifle": 0}

var _player: CharacterBody3D
var _car: Node
var _world_parent: Node

var _vm_pivot: Node3D
var _vm_model: Node3D
var _tp_skeleton: Skeleton3D
var _tp_attach_r: BoneAttachment3D
var _tp_attach_l: BoneAttachment3D
var _tp_model: Node3D
var _muzzle_light: OmniLight3D
var _arc_mesh: MeshInstance3D

# Visibility / Vehicle / Perspective overrides
var _hidden_for_vehicle: bool = false
var _force_third_person: bool = false
var _has_perspective_override: bool = false

# Animation & State timers
var _equip_timer: float = 0.0
var _equip_t: float = 1.0
var _swing_t: float = 0.0
var _swing_speed: float = 3.8
var _hit_stop_timer: float = 0.0
var _recoil_t: float = 0.0
var _ads_blend: float = 0.0
var _block_blend: float = 0.0
var _throw_charge: float = 0.0
var _charging_throw: bool = false
var _cooldown: float = 0.0
var _bob_phase: float = 0.0
var _elapsed: float = 0.0
var _is_reloading: bool = false
var _reload_timer: float = 0.0
var _rev_timer: float = 0.0
var _saw_active: bool = false
var _sway_offset: Vector2 = Vector2.ZERO
var _muzzle_flash_timer: float = 0.0

var _focused_item: Node = null
var _focused_wall_slot: Dictionary = {}
var _near_bed: bool = false

# HUD
var _hud: CanvasLayer
var _slot_panels: Array[PanelContainer] = []
var _slot_labels: Array[Label] = []
var _active_name_lbl: Label
var _ammo_lbl: Label
var _prompt_pill: PanelContainer
var _prompt_lbl: Label
var _crosshair: Control
var _scope_overlay: Control
var _toast_lbl: Label
var _toast_timer: float = 0.0


func setup(player: CharacterBody3D, car: Node, world_parent: Node) -> void:
	_player = player
	_car = car
	_world_parent = world_parent

	# Rifle starts low-mag (10 rounds) with 0 reserve so Rifle Ammo pickup is required to reload & fire more
	for d: Dictionary in ItemCatalogScript.ITEMS:
		if int(d.get("cat", 0)) == ItemCatalogScript.Category.FIREARM:
			mag_ammo[String(d["id"])] = 10

	# Attach 1st-person viewmodel pivot right to the player's FirstPersonCamera
	var fp_cam: Camera3D = _player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
	_vm_pivot = Node3D.new()
	_vm_pivot.name = "ItemViewmodelPivot"
	if fp_cam:
		fp_cam.add_child(_vm_pivot)
	else:
		_player.add_child(_vm_pivot)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color(1.0, 0.78, 0.36)
	_muzzle_light.light_energy = 6.5
	_muzzle_light.omni_range = 10.0
	_muzzle_light.visible = false
	_muzzle_light.position = Vector3(0.28, -0.10, -0.95)
	_vm_pivot.add_child(_muzzle_light)

	# Throw arc preview mesh
	_arc_mesh = MeshInstance3D.new()
	_arc_mesh.name = "ThrowArcPreview"
	_arc_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_mesh.visible = false
	add_child(_arc_mesh)

	_ensure_tp_attachments()
	_build_hud()
	_equip_slot(0)
	print("[ItemController] Armed 9-slot hotbar with all 30 Weapons Pack 002 items supported.")


# --- Public API (Lead / Track 2 / Track 3 Integration Hooks) ---

func get_state() -> State:
	return state


func get_active_item_id() -> String:
	if active_slot < 0 or active_slot >= hotbar.size():
		return ""
	return hotbar[active_slot]


func get_active_item_action() -> String:
	var id: String = get_active_item_id()
	if id == "":
		return ""
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	if spec.is_empty():
		return ""
	var act: String = String(spec.get("action", ""))
	if act != "":
		return act
	match int(spec.get("cat", -1)):
		ItemCatalogScript.Category.FIREARM:
			return "shoot"
		ItemCatalogScript.Category.SHIELD:
			return "bash"
		ItemCatalogScript.Category.THROWABLE:
			return "throw_fire"
		_:
			return ""


func add_item_to_hotbar(item_id: String) -> bool:
	var spec: Dictionary = ItemCatalogScript.get_item(item_id)
	if spec.is_empty():
		return false
	# Handle ammo packs directly
	if int(spec.get("cat", 0)) == ItemCatalogScript.Category.AMMO:
		var atype: String = String(spec.get("ammo", "pistol"))
		var grant: int = int(spec.get("grant", 12))
		var current: int = int(reserve_ammo.get(atype, 0))
		var added: int = mini(grant, MAX_RESERVE_AMMO_PER_TYPE - current)
		if added <= 0:
			_show_toast("%s ammo reserve is full" % atype.to_upper())
			return false
		reserve_ammo[atype] = current + added
		_play_sfx("item_pickup", -5.5, 1.12)
		_show_toast("+%d %s Ammo" % [added, atype.to_upper()])
		_refresh_hotbar_ui()
		return true

	var target_slot: int = _find_empty_hotbar_slot()
	if target_slot < 0:
		_show_toast("Inventory full (2/2) — press [G] to drop an item")
		return false
	hotbar[target_slot] = item_id
	_equip_slot(target_slot)
	_show_toast("Added %s" % String(spec.get("name", item_id)))
	return true


func _find_empty_hotbar_slot() -> int:
	for i: int in range(mini(MAX_SLOTS, hotbar.size())):
		if hotbar[i] == "":
			return i
	return -1


func remove_active_item() -> String:
	var id: String = get_active_item_id()
	if id == "":
		return ""
	hotbar[active_slot] = ""
	_equip_slot(active_slot)
	return id


func set_hidden_for_vehicle(hidden: bool) -> void:
	_hidden_for_vehicle = hidden
	if hidden:
		_charging_throw = false
		_is_reloading = false
		_saw_active = false
		_ads_blend = 0.0
		_block_blend = 0.0
		_muzzle_flash_timer = 0.0
		if _muzzle_light:
			_muzzle_light.visible = false
		if _arc_mesh:
			_arc_mesh.visible = false
		if _scope_overlay:
			_scope_overlay.visible = false
		if _hud:
			_hud.visible = false
		if _vm_pivot:
			_vm_pivot.visible = false
		if is_instance_valid(_tp_model):
			_tp_model.visible = false
		state = State.IDLE
	else:
		_update_visibility()


func refresh_perspective(is_third_person: bool) -> void:
	_has_perspective_override = true
	_force_third_person = is_third_person
	_update_visibility()


func _is_third_person_active() -> bool:
	if _has_perspective_override:
		return _force_third_person
	if is_instance_valid(_player) and _player.has_method("is_third_person"):
		return bool(_player.is_third_person())
	return false


func _update_visibility() -> void:
	var on_foot: bool = _is_player_on_foot() and not _hidden_for_vehicle
	var is_tp: bool = _is_third_person_active()
	var is_fp: bool = on_foot and not is_tp
	var has_tool: bool = get_active_item_id() != ""
	if _hud:
		_hud.visible = on_foot
	if _vm_pivot:
		_vm_pivot.visible = is_fp
	if is_instance_valid(_tp_model):
		_tp_model.visible = on_foot and is_tp
	if is_instance_valid(_player) and _player.has_method("set_fp_arms_hidden"):
		_player.call("set_fp_arms_hidden", is_fp and has_tool)


# --- Third-person Bone Attachments ---

func _ensure_tp_attachments() -> void:
	if not is_instance_valid(_player):
		return
	var skel: Skeleton3D = _find_player_skeleton()
	if skel == null:
		return
	if skel == _tp_skeleton and is_instance_valid(_tp_attach_r) and is_instance_valid(_tp_attach_l):
		return

	_tp_skeleton = skel
	if is_instance_valid(_tp_attach_r):
		_tp_attach_r.queue_free()
	if is_instance_valid(_tp_attach_l):
		_tp_attach_l.queue_free()

	var right_bone: String = _pick_existing_bone(skel, ["Wrist.R", "RightHandBone", "Hand.R", "LowerArm.R"])
	var left_bone: String = _pick_existing_bone(skel, ["Wrist.L", "LeftHandBone", "Hand.L", "LowerArm.L"])

	_tp_attach_r = BoneAttachment3D.new()
	_tp_attach_r.name = "ItemAttachR"
	if right_bone != "":
		_tp_attach_r.bone_name = right_bone
	skel.add_child(_tp_attach_r)

	_tp_attach_l = BoneAttachment3D.new()
	_tp_attach_l.name = "ItemAttachL"
	if left_bone != "":
		_tp_attach_l.bone_name = left_bone
	skel.add_child(_tp_attach_l)


func _find_player_skeleton() -> Skeleton3D:
	if not is_instance_valid(_player):
		return null
	if _player.has_method("get_animator"):
		var anim: Node = _player.get_animator()
		if anim and anim.has_method("get_skeleton"):
			var sk: Skeleton3D = anim.get_skeleton() as Skeleton3D
			if sk:
				return sk
	var found: Array[Node] = _player.find_children("*", "Skeleton3D", true, false)
	if not found.is_empty():
		return found[0] as Skeleton3D
	return null


func _pick_existing_bone(skel: Skeleton3D, candidates: Array[String]) -> String:
	for name_opt: String in candidates:
		if skel.find_bone(name_opt) >= 0:
			return name_opt
	return ""


# --- HUD ---

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 10
	add_child(_hud)

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)

	# Crisp subtle center crosshair
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.offset_left = -12
	_crosshair.offset_right = 12
	_crosshair.offset_top = -12
	_crosshair.offset_bottom = 12
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(func() -> void:
		var c: Color = Color(0.96, 0.98, 1.0, 0.78)
		_crosshair.draw_circle(Vector2(12, 12), 1.8, c)
		_crosshair.draw_line(Vector2(4, 12), Vector2(8, 12), c, 1.4)
		_crosshair.draw_line(Vector2(16, 12), Vector2(20, 12), c, 1.4)
		_crosshair.draw_line(Vector2(12, 4), Vector2(12, 8), c, 1.4)
		_crosshair.draw_line(Vector2(12, 16), Vector2(12, 20), c, 1.4)
	)
	root.add_child(_crosshair)

	# Sniper Scope Overlay (shown cleanly on RMB ADS with Sniper Rifle!)
	_scope_overlay = Control.new()
	_scope_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope_overlay.visible = false
	_scope_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope_overlay.draw.connect(func() -> void:
		var sz: Vector2 = _scope_overlay.size
		var ctr: Vector2 = sz * 0.5
		var r: float = minf(sz.x, sz.y) * 0.34
		var r_out: float = maxf(sz.x, sz.y) * 1.15
		var mask_col := Color(0.02, 0.03, 0.05, 0.97)
		var segs: int = 64
		# Build solid ring strictly OUTSIDE r so the scope interior stays 100% crystal clear!
		for i in range(segs):
			var a0: float = (float(i) / float(segs)) * TAU
			var a1: float = (float(i + 1) / float(segs)) * TAU
			var d0 := Vector2(cos(a0), sin(a0))
			var d1 := Vector2(cos(a1), sin(a1))
			var quad := PackedVector2Array([
				ctr + d0 * r,
				ctr + d0 * r_out,
				ctr + d1 * r_out,
				ctr + d1 * r,
			])
			_scope_overlay.draw_colored_polygon(quad, mask_col)
		_scope_overlay.draw_arc(ctr, r, 0.0, TAU, segs, Color(0.45, 0.90, 1.0, 0.88), 2.5)
		_scope_overlay.draw_line(Vector2(ctr.x - r, ctr.y), Vector2(ctr.x + r, ctr.y), Color(0.92, 0.96, 1.0, 0.85), 1.3)
		_scope_overlay.draw_line(Vector2(ctr.x, ctr.y - r), Vector2(ctr.x, ctr.y + r), Color(0.92, 0.96, 1.0, 0.85), 1.3)
		# Crisp mil-dot range ticks
		for t in [-0.66, -0.33, 0.33, 0.66]:
			var off := r * float(t)
			_scope_overlay.draw_line(Vector2(ctr.x + off, ctr.y - 6.0), Vector2(ctr.x + off, ctr.y + 6.0), Color(0.92, 0.96, 1.0, 0.72), 1.1)
			_scope_overlay.draw_line(Vector2(ctr.x - 6.0, ctr.y + off), Vector2(ctr.x + 6.0, ctr.y + off), Color(0.92, 0.96, 1.0, 0.72), 1.1)
		_scope_overlay.draw_circle(ctr, 2.8, Color(1.0, 0.30, 0.22, 0.95))
	)
	root.add_child(_scope_overlay)

	# Context interaction prompt pill (Pickup / Truck Bed / Tailgate)
	_prompt_pill = PanelContainer.new()
	_prompt_pill.visible = false
	_prompt_pill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_pill.offset_left = -220
	_prompt_pill.offset_right = 220
	_prompt_pill.offset_top = -170
	_prompt_pill.offset_bottom = -134
	_prompt_pill.add_theme_stylebox_override("panel", UITheme.make_rounded_pill(Color(0.06, 0.08, 0.12, 0.88), Color(0.48, 0.90, 1.0, 0.72), 16, 6, 1))
	root.add_child(_prompt_pill)

	_prompt_lbl = Label.new()
	_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_lbl.add_theme_font_size_override("font_size", 11)
	_prompt_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	_prompt_pill.add_child(_prompt_lbl)

	# Compact toast notification (repaired truck, reloaded, ammo restocked)
	_toast_lbl = Label.new()
	_toast_lbl.visible = false
	_toast_lbl.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_toast_lbl.offset_left = -200
	_toast_lbl.offset_right = 200
	_toast_lbl.offset_top = -202
	_toast_lbl.offset_bottom = -176
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_font_size_override("font_size", 12)
	_toast_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.34))
	root.add_child(_toast_lbl)

	# Two-slot hotbar at bottom-center, with a compact name label per slot.
	var bar_card: PanelContainer = PanelContainer.new()
	bar_card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar_card.offset_left = -128
	bar_card.offset_right = 128
	bar_card.offset_top = -78
	bar_card.offset_bottom = -16
	bar_card.add_theme_stylebox_override("panel", UITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.84), Color(0.84, 0.90, 1.0, 0.22), 14, 10, 6))
	root.add_child(bar_card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	bar_card.add_child(vb)

	var top_info: HBoxContainer = HBoxContainer.new()
	vb.add_child(top_info)
	_active_name_lbl = Label.new()
	_active_name_lbl.add_theme_font_size_override("font_size", 10)
	_active_name_lbl.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96))
	_active_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_info.add_child(_active_name_lbl)

	_ammo_lbl = Label.new()
	_ammo_lbl.add_theme_font_size_override("font_size", 10)
	_ammo_lbl.add_theme_color_override("font_color", Color(0.98, 0.78, 0.34))
	top_info.add_child(_ammo_lbl)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)

	for i: int in range(MAX_SLOTS):
		var pc: PanelContainer = PanelContainer.new()
		pc.custom_minimum_size = Vector2(96, 30)
		pc.add_theme_stylebox_override("panel", UITheme.make_rounded_box(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.14), 8, 4, 2, 1))
		var l: Label = Label.new()
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.clip_text = true
		l.add_theme_font_size_override("font_size", 10)
		pc.add_child(l)
		row.add_child(pc)
		_slot_panels.append(pc)
		_slot_labels.append(l)
	_refresh_hotbar_ui()


# --- Equip / Mesh Lifecycle ---

func _clear_held_meshes() -> void:
	if is_instance_valid(_vm_model):
		if _vm_model.get_parent():
			_vm_model.get_parent().remove_child(_vm_model)
		_vm_model.queue_free()
	_vm_model = null

	if is_instance_valid(_tp_model):
		if _tp_model.get_parent():
			_tp_model.get_parent().remove_child(_tp_model)
		_tp_model.queue_free()
	_tp_model = null


func _equip_slot(idx: int) -> void:
	active_slot = clampi(idx, 0, MAX_SLOTS - 1)
	_equip_timer = EQUIP_DURATION
	_equip_t = 0.0
	_swing_t = 0.0
	_hit_stop_timer = 0.0
	_is_reloading = false
	_reload_timer = 0.0
	_charging_throw = false
	_throw_charge = 0.0
	_saw_active = false
	_rev_timer = 0.0
	_ads_blend = 0.0
	_block_blend = 0.0
	state = State.EQUIPPING
	if _arc_mesh:
		_arc_mesh.visible = false
	if _muzzle_light:
		_muzzle_light.visible = false
		_muzzle_flash_timer = 0.0

	_clear_held_meshes()
	_ensure_tp_attachments()

	var item_id: String = hotbar[active_slot]
	if item_id != "":
		# 1st-person viewmodel mesh with normalized grip
		var m_fp: Node3D = ItemCatalogScript.load_mesh_instance(item_id)
		if m_fp:
			var fp_bounds: AABB = ItemCatalogScript.normalize_item_scale(m_fp, item_id)
			var fp_grip: Dictionary = ItemCatalogScript.get_grip_fp(item_id)
			_vm_pivot.add_child(m_fp)
			ItemCatalogScript.apply_grip_transform(m_fp, item_id, fp_grip, fp_bounds, true)
			_vm_model = m_fp

		# 3rd-person attached mesh on Wrist.R (or Wrist.L for shields)
		var target_attach: BoneAttachment3D = _tp_attach_l if ItemCatalogScript.is_left_hand_item(item_id) else _tp_attach_r
		if is_instance_valid(target_attach):
			var m_tp: Node3D = ItemCatalogScript.load_mesh_instance(item_id)
			if m_tp:
				var tp_bounds: AABB = ItemCatalogScript.normalize_item_scale(m_tp, item_id)
				var tp_grip: Dictionary = ItemCatalogScript.get_grip_tp(item_id)
				# Imported character rigs use a 100x armature scale. Parent first so
				# the grip helper can cancel the wrist's inherited scale before applying
				# the item's normalized world size; otherwise held items render huge.
				target_attach.add_child(m_tp)
				ItemCatalogScript.apply_grip_transform(m_tp, item_id, tp_grip, tp_bounds)
				_tp_model = m_tp

	_update_visibility()
	_refresh_hotbar_ui()


func _refresh_hotbar_ui() -> void:
	if _slot_panels.size() < MAX_SLOTS:
		return
	for i: int in range(MAX_SLOTS):
		var id: String = hotbar[i]
		var active: bool = (i == active_slot)
		var border: Color = Color(0.78, 0.52, 1.0, 0.95) if active else Color(1, 1, 1, 0.14)
		var bg: Color = Color(0.32, 0.22, 0.44, 0.65) if active else Color(1, 1, 1, 0.06)
		_slot_panels[i].add_theme_stylebox_override("panel", UITheme.make_rounded_box(bg, border, 8, 4, 2, 1))
		if id == "":
			_slot_labels[i].text = "%d · —" % (i + 1)
			_slot_labels[i].add_theme_color_override("font_color", Color(0.55, 0.58, 0.64))
		else:
			var d: Dictionary = ItemCatalogScript.get_item(id)
			var parts: PackedStringArray = String(d.get("name", id)).split(" ")
			var nm: String = parts[parts.size() - 1] if parts.size() > 1 and parts[0] in ["Fire", "Snow", "Repair", "Ice", "Pump", "Police", "Tactical", "Assault", "Gasoline"] else parts[0]
			if id == "gasoline_bomb":
				nm = "Molotov"
			_slot_labels[i].text = "%d %s" % [i + 1, nm.left(6)]
			_slot_labels[i].add_theme_color_override("font_color", Color.WHITE if active else Color(0.84, 0.88, 0.94))

	var cur_id: String = hotbar[active_slot]
	if cur_id == "":
		_active_name_lbl.text = "Empty Hands · [E] Pick Up"
		_ammo_lbl.text = ""
	else:
		var spec: Dictionary = ItemCatalogScript.get_item(cur_id)
		_active_name_lbl.text = "%s  ·  [LMB] Use  [RMB] Aim/Block  [G] Drop  [Q] Throw" % String(spec.get("name", cur_id))
		if int(spec.get("cat", 0)) == ItemCatalogScript.Category.FIREARM:
			var atype: String = String(spec.get("ammo", "pistol"))
			_ammo_lbl.text = "%d / %d  (%s)" % [int(mag_ammo.get(cur_id, 0)), int(reserve_ammo.get(atype, 0)), atype.to_upper()]
		else:
			_ammo_lbl.text = ""


func _is_player_on_foot() -> bool:
	return is_instance_valid(_player) and _player.is_physics_processing() and not get_tree().paused and not _hidden_for_vehicle


# --- Input ---

func _unhandled_input(event: InputEvent) -> void:
	if not _is_player_on_foot():
		return

	if event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_sway_offset.x = clampf(_sway_offset.x - mm.relative.x * 0.00045, -0.045, 0.045)
		_sway_offset.y = clampf(_sway_offset.y + mm.relative.y * 0.00045, -0.035, 0.035)
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_equip_slot((active_slot + MAX_SLOTS - 1) % MAX_SLOTS)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_equip_slot((active_slot + 1) % MAX_SLOTS)
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				_trigger_primary_use()
		return

	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode >= KEY_1 and ke.keycode <= KEY_2:
				_equip_slot(ke.keycode - KEY_1)
				get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_R:
				_trigger_reload_or_rev()
			elif ke.keycode == KEY_G:
				if hotbar[active_slot] != "":
					_drop_active_item(false, 2.2)
					get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_Q:
				if hotbar[active_slot] != "" and state != State.RELOADING:
					_charging_throw = true
					_throw_charge = 0.25
					state = State.THROWING
			elif ke.keycode == KEY_E:
				if _focused_item != null and is_instance_valid(_focused_item):
					_pickup_world_item(_focused_item)
					get_viewport().set_input_as_handled()
				elif not _focused_wall_slot.is_empty() and hotbar[active_slot] != "":
					_place_held_item_on_wall_slot(_focused_wall_slot)
					get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_F:
				if _near_bed and hotbar[active_slot] != "" and _car and _car.has_method("place_item_in_bed"):
					_place_held_item_in_bed()
					get_viewport().set_input_as_handled()
			elif ke.keycode == KEY_T:
				if _near_bed and _car and _car.has_method("toggle_tailgate"):
					var open: bool = bool(_car.toggle_tailgate())
					_show_toast("Tailgate Opened" if open else "Tailgate Closed")
					get_viewport().set_input_as_handled()
		elif not ke.pressed and ke.keycode == KEY_Q and _charging_throw:
			_charging_throw = false
			if _arc_mesh:
				_arc_mesh.visible = false
			_drop_active_item(true, lerpf(6.5, 16.5, _throw_charge))
			_throw_charge = 0.0


# --- World Interaction (Pickup / Truck Bed / Drop / Throw) ---

func _pickup_world_item(item: Node) -> void:
	if not is_instance_valid(item):
		return
	var id: String = String(item.get("item_id"))
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	if spec.is_empty():
		return

	if int(spec.get("cat", 0)) == ItemCatalogScript.Category.AMMO:
		var atype: String = String(spec.get("ammo", "pistol"))
		var grant: int = int(spec.get("grant", 12))
		var current: int = int(reserve_ammo.get(atype, 0))
		var added: int = mini(grant, MAX_RESERVE_AMMO_PER_TYPE - current)
		if added <= 0:
			_show_toast("%s ammo reserve is full" % atype.to_upper())
			return
		reserve_ammo[atype] = current + added
		if item.get("is_in_bed") and _car and _car.has_method("remove_item_from_bed"):
			_car.remove_item_from_bed(item, _world_parent)
		_show_toast("+%d %s Ammo" % [added, atype.to_upper()])
		item.queue_free()
		_refresh_hotbar_ui()
		return

	# Full inventories leave the world item untouched; never replace/drop an
	# occupied slot as a side effect of picking something up.
	var target_slot: int = _find_empty_hotbar_slot()
	if target_slot < 0:
		_show_toast("Inventory full (2/2) — press [G] to drop an item")
		return
	if item.get("is_in_bed") and _car and _car.has_method("remove_item_from_bed"):
		_car.remove_item_from_bed(item, _world_parent)
	hotbar[target_slot] = id
	item.queue_free()
	_equip_slot(target_slot)
	_play_sfx("item_pickup", -5.0, randf_range(0.96, 1.06))
	_show_toast("Picked up %s" % String(spec.get("name", id)))


func _place_held_item_in_bed() -> void:
	var id: String = hotbar[active_slot]
	if id == "" or _car == null:
		return
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	var item: RigidBody3D = PickupableItemScript.new()
	_world_parent.add_child(item)
	item.setup(id, false)
	item.global_position = _car.global_position + Vector3(0.0, 1.6, 0.0)
	_car.place_item_in_bed(item)
	hotbar[active_slot] = ""
	_equip_slot(active_slot)
	_show_toast("Loaded %s into Truck Bed" % String(spec.get("name", id)))


func _compute_drop_spawn_pos(cam: Camera3D) -> Vector3:
	var fwd: Vector3 = -cam.global_transform.basis.z
	var start: Vector3 = cam.global_position + Vector3(0.0, -0.10, 0.0)
	var desired: Vector3 = start + fwd * DROP_CLEARANCE_DIST + Vector3(0.0, -0.05, 0.0)
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space == null:
		return desired
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start, desired)
	q.collision_mask = 1 # World/terrain clearance only
	q.exclude = [_player.get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.has("position"):
		var hit_pos: Vector3 = hit["position"] as Vector3
		var dist: float = start.distance_to(hit_pos)
		var safe_dist: float = maxf(0.32, dist - 0.28)
		return start + fwd * safe_dist
	return desired


func _drop_active_item(is_throw: bool, speed: float) -> void:
	var id: String = hotbar[active_slot]
	if id == "":
		return
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam == null:
		return
	var fwd: Vector3 = -cam.global_transform.basis.z
	var spawn_pos: Vector3 = _compute_drop_spawn_pos(cam)
	var item: RigidBody3D = PickupableItemScript.new()
	_world_parent.add_child(item)
	item.setup(id, false)
	item.global_position = spawn_pos

	# Temporary player collision exemption (cleared after 0.35s) prevents floor clipping / player launch
	if item.has_method("add_temporary_collision_exception"):
		item.add_temporary_collision_exception(_player, COLLISION_EXEMPT_TIME)
	else:
		item.add_collision_exception_with(_player)
		var player_ref: CharacterBody3D = _player
		get_tree().create_timer(COLLISION_EXEMPT_TIME).timeout.connect(func() -> void:
			if is_instance_valid(item) and is_instance_valid(player_ref):
				item.remove_collision_exception_with(player_ref)
		)

	var impulse: Vector3 = (fwd + Vector3(0.0, 0.26 if is_throw else 0.08, 0.0)).normalized() * speed * item.mass
	item.apply_central_impulse(impulse)
	if is_throw:
		item.apply_torque_impulse(Vector3(randf_range(-1.5, 1.5), randf_range(-0.8, 0.8), randf_range(-2.2, 2.2)))
		if id == "gasoline_bomb":
			item.set("is_gas_bomb_primed", true)
			item_used.emit(id, "throw_fire", spawn_pos, null)
	hotbar[active_slot] = ""
	_equip_slot(active_slot)


# --- Primary Actions ---

func _trigger_primary_use() -> void:
	if _cooldown > 0.0 or state == State.RELOADING or state == State.EQUIPPING or state == State.THROWING:
		return
	var id: String = hotbar[active_slot]
	if id == "":
		return
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	var cat: int = int(spec.get("cat", 0))
	var action: String = get_active_item_action()
	_cooldown = float(spec.get("rate", 0.5))

	if cat == ItemCatalogScript.Category.FIREARM:
		_fire_weapon(id, spec)
	elif cat == ItemCatalogScript.Category.THROWABLE:
		state = State.THROWING
		_drop_active_item(true, 15.0)
	elif cat == ItemCatalogScript.Category.SHIELD:
		state = State.USING
		_swing_t = 1.0
		_swing_speed = 4.6
		_melee_raycast(id, action, 2.4)
		_show_toast("Shield Bash!")
	else:
		_play_sfx("melee_swing", -6.0, randf_range(0.90, 1.12))
		state = State.USING
		_swing_t = 1.0
		match action:
			"smash", "break", "chop":
				_swing_speed = 3.1
			"dig":
				_swing_speed = 3.5
			"saw":
				_swing_speed = 9.0
				_saw_active = true
			"repair":
				_swing_speed = 4.8
			_:
				_swing_speed = 4.2

		if action == "repair" and _car and _player.global_position.distance_to(_car.global_position) < 6.0:
			_play_sfx("repair_wrench", -4.0, randf_range(0.94, 1.06))
			var hp: float = float(_car.repair(18.0))
			var hit_p: Vector3 = _car.global_position + Vector3(0.0, 1.1, 0.0)
			_spawn_impact_sparks(hit_p, Color(1.0, 0.82, 0.32))
			_show_toast("Repaired Kia Pickup (%.0f%%)" % hp)
			item_used.emit(id, action, hit_p, _car)
		else:
			_melee_raycast(id, action, 3.6)


func _fire_weapon(id: String, spec: Dictionary) -> void:
	var ammo_left: int = int(mag_ammo.get(id, 0))
	if ammo_left <= 0:
		_trigger_reload_or_rev()
		return
	state = State.USING
	mag_ammo[id] = ammo_left - 1
	_recoil_t = 1.0
	_play_sfx("gunshot_rifle" if id == "rifle" else "gunshot_pistol", -2.5, randf_range(0.95, 1.06))
	_muzzle_light.visible = true
	_muzzle_flash_timer = 0.055

	var last_hit_pos: Vector3 = Vector3.ZERO
	var last_collider: Node = null
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam:
		var pellets: int = int(spec.get("pellets", 1))
		var range_m: float = float(spec.get("range", 140.0))
		var spread_deg: float = float(spec.get("spread", 0.5))
		if id == "rifle":
			spread_deg *= lerpf(1.85, 0.42, _ads_blend)
		var spread: float = deg_to_rad(spread_deg)
		var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
		last_hit_pos = cam.global_position - cam.global_transform.basis.z * range_m
		for _p: int in range(pellets):
			var dir: Vector3 = -cam.global_transform.basis.z
			dir = (dir + cam.global_transform.basis.x * randf_range(-spread, spread) + cam.global_transform.basis.y * randf_range(-spread, spread)).normalized()
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + dir * range_m)
			q.collision_mask = 1 | 2 | 8
			q.exclude = [_player.get_rid()]
			var hit: Dictionary = space.intersect_ray(q)
			if hit.has("position"):
				var hp: Vector3 = hit["position"] as Vector3
				last_hit_pos = hp
				last_collider = hit.get("collider", null) as Node
				_spawn_impact_sparks(hp, Color(1.0, 0.86, 0.45))

	item_used.emit(id, "shoot", last_hit_pos, last_collider)
	_refresh_hotbar_ui()


func _melee_raycast(item_id: String, action: String, reach: float) -> void:
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam == null:
		return
	var end_pos: Vector3 = cam.global_position - cam.global_transform.basis.z * reach
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, end_pos)
	q.collision_mask = 1 | 2 | 8
	q.exclude = [_player.get_rid()]
	var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.has("position"):
		var hit_pos: Vector3 = hit["position"] as Vector3
		var hit_col: Node = hit.get("collider", null) as Node
		var col_c: Color = Color(0.92, 0.96, 1.0) if action == "dig" else Color(1.0, 0.78, 0.36)
		_spawn_impact_sparks(hit_pos, col_c)
		if action in ["break", "smash", "chop", "dig", "blunt"]:
			_hit_stop_timer = HIT_STOP_DURATION
		item_used.emit(item_id, action, hit_pos, hit_col)
	else:
		item_used.emit(item_id, action, end_pos, null)


func _spawn_impact_sparks(pos: Vector3, col: Color) -> void:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 14
	p.lifetime = 0.38
	p.position = pos
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 80.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, -10.0, 0)
	pm.scale_min = 0.05
	pm.scale_max = 0.12
	pm.color = col
	p.process_material = pm
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	q.material = m
	p.draw_pass_1 = q
	_world_parent.add_child(p)
	p.emitting = true
	get_tree().create_timer(0.8).timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free()
	)


func _trigger_reload_or_rev() -> void:
	var id: String = hotbar[active_slot]
	if id == "chainsaw_pole":
		_rev_timer = 0.65
		state = State.USING
		_show_toast("Chainsaw Revved!")
		return
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	if int(spec.get("cat", 0)) != ItemCatalogScript.Category.FIREARM:
		return
	if state == State.RELOADING:
		return
	var mag_sz: int = int(spec.get("mag", 6))
	var cur: int = int(mag_ammo.get(id, 0))
	var atype: String = String(spec.get("ammo", "pistol"))
	var res: int = int(reserve_ammo.get(atype, 0))
	if cur >= mag_sz or res <= 0:
		return
	_is_reloading = true
	_reload_timer = 1.05
	state = State.RELOADING
	_play_sfx("reload_click", -4.5, randf_range(0.96, 1.05))
	_show_toast("Reloading...")


func _play_sfx(sfx_name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio:
		audio.play_sfx(sfx_name, volume_db, pitch)


func _show_toast(msg: String) -> void:
	if _toast_lbl == null:
		return
	_toast_lbl.text = msg
	_toast_lbl.visible = true
	_toast_timer = 2.2


func _place_held_item_on_wall_slot(slot: Dictionary) -> void:
	var id: String = hotbar[active_slot]
	if id == "" or slot.is_empty() or _world_parent == null:
		return
	var rack := _world_parent.get_node_or_null("HQGearRack")
	if rack == null or not rack.has_method("place_item_on_slot"):
		return
	var placed: Node = rack.call("place_item_on_slot", int(slot["slot_idx"]), id, _world_parent) as Node
	if placed != null:
		var spec: Dictionary = ItemCatalogScript.get_item(id)
		hotbar[active_slot] = ""
		_equip_slot(active_slot)
		_play_sfx("tailgate_clunk", -6.0, randf_range(0.96, 1.06))
		_show_toast("Placed %s back on wall" % String(spec.get("name", id)))
		_focused_wall_slot = {}
		_refresh_hotbar_ui()


func _update_interaction_scan() -> void:
	if _focused_item and is_instance_valid(_focused_item) and _focused_item.has_method("set_highlighted"):
		_focused_item.set_highlighted(false)
	_focused_item = null
	_focused_wall_slot = {}

	var on_foot: bool = _is_player_on_foot()
	_near_bed = on_foot and _car != null and _car.has_method("is_player_near_bed") and bool(_car.is_player_near_bed(_player.global_position))

	if on_foot:
		var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
		if cam:
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 4.5)
			q.collision_mask = 8 # PickupableItem layer
			var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(q)
			if hit.has("collider"):
				var c: Node = hit["collider"] as Node
				if c and c.has_method("set_highlighted"):
					_focused_item = c
					c.set_highlighted(true)
		if _focused_item == null and hotbar[active_slot] != "" and _world_parent != null:
			var rack := _world_parent.get_node_or_null("HQGearRack")
			if rack and rack.has_method("find_nearest_empty_wall_slot"):
				var slot_v: Variant = rack.call("find_nearest_empty_wall_slot", _player.global_position, 2.4)
				if slot_v is Dictionary and not (slot_v as Dictionary).is_empty():
					_focused_wall_slot = slot_v as Dictionary

	if _prompt_pill == null:
		return
	if _focused_item != null:
		var fid: String = String(_focused_item.get("item_id"))
		var fspec: Dictionary = ItemCatalogScript.get_item(fid)
		_prompt_lbl.text = "[E] Pick up %s%s" % [String(fspec.get("name", fid)), " (In Truck Bed)" if _focused_item.get("is_in_bed") else ""]
		_prompt_pill.visible = true
	elif not _focused_wall_slot.is_empty() and hotbar[active_slot] != "":
		var held_w: String = hotbar[active_slot]
		var wspec: Dictionary = ItemCatalogScript.get_item(held_w)
		_prompt_lbl.text = "[E] Place %s back on wall" % String(wspec.get("name", held_w))
		_prompt_pill.visible = true
	elif _near_bed:
		var held: String = hotbar[active_slot]
		var tail_txt: String = "Close" if (_car and _car.get("tailgate_open")) else "Open"
		if held != "":
			var hspec: Dictionary = ItemCatalogScript.get_item(held)
			_prompt_lbl.text = "[F] Place %s in Bed  ·  [T] %s Tailgate" % [String(hspec.get("name", held)), tail_txt]
		else:
			_prompt_lbl.text = "[T] %s Kia Pickup Tailgate" % tail_txt
		_prompt_pill.visible = true
	else:
		_prompt_pill.visible = false


# --- Frame Update ---

func _process(delta: float) -> void:
	_elapsed += delta
	_cooldown = maxf(0.0, _cooldown - delta)
	_recoil_t = maxf(0.0, _recoil_t - delta * 7.5)
	_rev_timer = maxf(0.0, _rev_timer - delta)
	_sway_offset = _sway_offset.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * delta))

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0 and is_instance_valid(_muzzle_light):
			_muzzle_light.visible = false

	# Hit-stop briefly freezes swing progress for crisp heavy impact feel
	if _hit_stop_timer > 0.0:
		_hit_stop_timer = maxf(0.0, _hit_stop_timer - delta)
	else:
		_swing_t = maxf(0.0, _swing_t - delta * _swing_speed)

	# Equip transition (0.18s)
	if _equip_timer > 0.0:
		_equip_timer = maxf(0.0, _equip_timer - delta)
		_equip_t = clampf(1.0 - (_equip_timer / EQUIP_DURATION), 0.0, 1.0)
	else:
		_equip_t = 1.0

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_lbl:
			_toast_lbl.visible = false

	if _is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_is_reloading = false
			var id: String = hotbar[active_slot]
			var spec: Dictionary = ItemCatalogScript.get_item(id)
			var need: int = int(spec.get("mag", 6)) - int(mag_ammo.get(id, 0))
			var atype: String = String(spec.get("ammo", "pistol"))
			var take: int = mini(need, int(reserve_ammo.get(atype, 0)))
			mag_ammo[id] = int(mag_ammo.get(id, 0)) + take
			reserve_ammo[atype] = int(reserve_ammo.get(atype, 0)) - take
			_refresh_hotbar_ui()

	if _charging_throw:
		_throw_charge = minf(1.0, _throw_charge + delta * 1.15)
		_update_throw_arc()

	var on_foot: bool = _is_player_on_foot()
	var is_tp: bool = _is_third_person_active()
	var is_fp: bool = on_foot and not is_tp
	_update_visibility()

	if not on_foot:
		return

	_update_interaction_scan()

	# Continuous hold-LMB for automatic rifles & chainsaw pole
	var cur_id: String = hotbar[active_slot]
	var cur_spec: Dictionary = ItemCatalogScript.get_item(cur_id)
	var cat: int = int(cur_spec.get("cat", -1))
	var action: String = get_active_item_action()
	var lmb: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var rmb: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	_saw_active = (cur_id == "chainsaw_pole" and lmb) or (_rev_timer > 0.0)
	if lmb and _cooldown <= 0.0:
		if cur_id == "chainsaw_pole" or bool(cur_spec.get("auto", false)):
			_trigger_primary_use()

	# ADS / Shield Raise on RMB
	_ads_blend = move_toward(_ads_blend, 1.0 if (rmb and cat == ItemCatalogScript.Category.FIREARM and not _is_reloading) else 0.0, delta * 8.0)
	_block_blend = move_toward(_block_blend, 1.0 if (rmb and cat == ItemCatalogScript.Category.SHIELD) else 0.0, delta * 7.5)

	# Maintain clean State Machine
	if _is_reloading:
		state = State.RELOADING
	elif _charging_throw:
		state = State.THROWING
	elif _equip_timer > 0.0:
		state = State.EQUIPPING
	elif _swing_t > 0.02 or _saw_active or _recoil_t > 0.05:
		state = State.USING
	elif _block_blend > 0.25:
		state = State.BLOCKING
	else:
		state = State.IDLE

	# Sniper scope overlay
	var scoped: bool = bool(cur_spec.get("scoped", false)) and _ads_blend > 0.72 and is_fp
	if _scope_overlay:
		_scope_overlay.visible = scoped
	if _crosshair:
		_crosshair.visible = not scoped
	if _vm_model:
		_vm_model.visible = not scoped

	var fp_cam: Camera3D = _player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
	if fp_cam and (scoped or _ads_blend > 0.05 or not _player.is_sprinting()):
		var want_fov: float = 24.0 if scoped else lerpf(75.0, 56.0, _ads_blend)
		fp_cam.fov = lerpf(fp_cam.fov, want_fov, 1.0 - exp(-12.0 * delta))

	# Smooth procedural 1st-person viewmodel animation
	var spd: float = float(_player.get_horizontal_speed()) if _player.has_method("get_horizontal_speed") else 0.0
	var is_sprinting: bool = bool(_player.is_sprinting()) if _player.has_method("is_sprinting") else false
	var bob_rate: float = 12.0 if is_sprinting else (7.4 if spd > 0.4 else 1.6)
	_bob_phase += delta * bob_rate
	var bob_amp_x: float = 0.024 if is_sprinting else (0.015 if spd > 0.4 else 0.004)
	var bob_amp_y: float = 0.022 if is_sprinting else (0.014 if spd > 0.4 else 0.005)
	var bob_x: float = cos(_bob_phase) * bob_amp_x + _sway_offset.x
	var bob_y: float = sin(_bob_phase * 2.0) * bob_amp_y + _sway_offset.y

	# Smooth ease-out equip drop (0.18s)
	var eq_ease: float = 1.0 - pow(1.0 - _equip_t, 3.0)
	var eq_drop: float = (1.0 - eq_ease) * -0.44
	var reload_dip: float = sin(_reload_timer * PI) * -0.18 if _is_reloading else 0.0

	var base_pos: Vector3 = Vector3(0.32, -0.28, -0.58)
	if cat == ItemCatalogScript.Category.SHIELD:
		base_pos = Vector3(0.38, -0.30, -0.55).lerp(Vector3(0.06, -0.20, -0.48), _block_blend)
	elif cat == ItemCatalogScript.Category.FIREARM:
		# Keep the rifle in the lower-right shoulder pocket aiming forward (-Z),
		# then bring it cleanly onto the eye axis during RMB scope aim.
		base_pos = Vector3(0.28, -0.22, -0.50).lerp(Vector3(0.0, -0.10, -0.40), _ads_blend)
	elif cat == ItemCatalogScript.Category.THROWABLE:
		var windup: float = _throw_charge * 0.16 if _charging_throw else 0.0
		base_pos = Vector3(0.30, -0.24, -0.52) + Vector3(0.05 * windup, windup, windup * 0.8)

	# Category-specific swing / dig / pry / thrust / rev arcs
	var swing_arc: float = sin(_swing_t * PI)
	var anim_pos: Vector3 = Vector3.ZERO
	var anim_rot: Vector3 = Vector3.ZERO
	match action:
		"dig":
			anim_pos = Vector3(0.0, -swing_arc * 0.08, -swing_arc * 0.22)
			anim_rot = Vector3(-swing_arc * 0.72 + _swing_t * 0.18, swing_arc * 0.15, -swing_arc * 0.12)
		"break", "smash", "chop":
			anim_pos = Vector3(-swing_arc * 0.05, swing_arc * 0.08, -swing_arc * 0.20)
			anim_rot = Vector3(-swing_arc * 1.15, swing_arc * 0.42, -swing_arc * 0.34)
		"pry":
			anim_pos = Vector3(0.0, swing_arc * 0.10, -swing_arc * 0.18)
			anim_rot = Vector3(swing_arc * 0.70, swing_arc * 0.18, -swing_arc * 0.22)
		"thrust":
			anim_pos = Vector3(0.0, 0.0, -swing_arc * 0.30)
			anim_rot = Vector3(-swing_arc * 0.20, 0.0, 0.0)
		"repair":
			anim_pos = Vector3(0.0, 0.0, -swing_arc * 0.10)
			anim_rot = Vector3(-swing_arc * 0.30, 0.0, swing_arc * 0.85)
		"bash":
			anim_pos = Vector3(-swing_arc * 0.06, 0.02 * swing_arc, -swing_arc * 0.26)
			anim_rot = Vector3(-swing_arc * 0.22, swing_arc * 0.12, 0.0)
		_:
			anim_pos = Vector3(0.0, 0.0, _recoil_t * 0.09 - swing_arc * 0.14)
			anim_rot = Vector3(-swing_arc * 0.92 + _recoil_t * 0.18, swing_arc * 0.35, -swing_arc * 0.25)

	# Continuous rev vibration on held-LMB Chainsaw Pole
	if _saw_active:
		var vib: float = sin(_elapsed * 78.0) * 0.008
		anim_pos += Vector3(vib, cos(_elapsed * 64.0) * 0.007, -0.08)
		anim_rot += Vector3(-0.18 + vib * 1.6, 0.0, vib * 1.8)

	# Reload tilt
	var reload_rot_z: float = sin(_reload_timer * PI) * 0.45 if _is_reloading else 0.0

	_vm_pivot.position = base_pos + Vector3(bob_x, bob_y + eq_drop + reload_dip, 0.0) + anim_pos
	_vm_pivot.rotation = anim_rot + Vector3(0.0, 0.0, reload_rot_z)

	# Drive 3rd-person arm poses cleanly through PlayerAnimator
	if is_instance_valid(_player) and _player.has_method("get_animator"):
		var anim: Node = _player.get_animator()
		if anim and anim.has_method("set_held_item_state"):
			anim.set_held_item_state(
				cat if cur_id != "" else -1,
				cur_id,
				_block_blend > 0.25,
				_ads_blend > 0.25,
				1.0 - _swing_t if _swing_t > 0.0 else 0.0,
				_recoil_t,
				_charging_throw
			)
		if anim and anim.has_method("set_held_item_animation"):
			var has_hand_item: bool = cur_id != "" and cat >= ItemCatalogScript.Category.TOOL and cat <= ItemCatalogScript.Category.FIREARM
			anim.set_held_item_animation(has_hand_item, cat == ItemCatalogScript.Category.FIREARM, _ads_blend > 0.55, _recoil_t > 0.20, spd > 0.5)


func _update_throw_arc() -> void:
	if _arc_mesh == null or _player == null:
		return
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam == null:
		return
	var start: Vector3 = cam.global_position + (-cam.global_transform.basis.z) * 0.8 + Vector3(0, -0.15, 0)
	var v0: Vector3 = (-cam.global_transform.basis.z + Vector3(0, 0.26, 0)).normalized() * lerpf(6.5, 16.5, _throw_charge)
	var im: ImmediateMesh = ImmediateMesh.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.42, 0.92, 1.0, 0.85)
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, mat)
	for i: int in range(18):
		var t: float = float(i) * 0.08
		var p: Vector3 = start + v0 * t + Vector3(0, -4.9 * t * t, 0)
		im.surface_add_vertex(p)
	im.surface_end()
	_arc_mesh.mesh = im
	_arc_mesh.visible = true
