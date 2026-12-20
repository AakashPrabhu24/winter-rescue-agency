class_name ItemController
extends Node3D

## Modular equipable tool/weapon controller for ALL 30 Weapons Pack 002 items.
## Handles 9-slot hotbar (1-9 / scroll wheel), procedural 1st-person viewmodel animations,
## pickup/drop/charged-throw with parabolic arc, truck-bed placement, tailgate toggle,
## firearms (ADS, Sniper scope overlay, ammo/reload, muzzle flash, impact sparks),
## shields (RMB block / LMB bash), Gasoline Bomb fire throws, and Wrench pickup repair.

const ItemCatalogScript := preload("res://scripts/item_catalog.gd")
const PickupableItemScript := preload("res://scripts/pickupable_item.gd")
const UITheme := preload("res://scripts/ui_theme.gd")

const MAX_SLOTS := 9

var hotbar: Array[String] = ["axe", "wrench", "revolver", "shotgun", "sniper", "police_shield", "gasoline_bomb", "spade", "crowbar"]
var active_slot: int = 0
var mag_ammo: Dictionary = {}
var reserve_ammo: Dictionary = {"pistol": 60, "shotgun": 24, "sniper": 15}

var _player: CharacterBody3D
var _car: Node
var _world_parent: Node

var _vm_pivot: Node3D
var _vm_model: Node3D
var _muzzle_light: OmniLight3D
var _arc_mesh: MeshInstance3D

# Animation state
var _equip_t: float = 1.0
var _swing_t: float = 0.0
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

var _focused_item: Node = null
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

	# Pre-fill magazines for all firearms
	for d in ItemCatalogScript.ITEMS:
		if int(d.get("cat", 0)) == ItemCatalogScript.Category.FIREARM:
			mag_ammo[String(d["id"])] = int(d.get("mag", 6))

	# Attach 1st-person viewmodel pivot right to the player's FirstPersonCamera
	var fp_cam := _player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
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

	_build_hud()
	_equip_slot(0)
	print("[ItemController] Armed 9-slot hotbar with all 30 Weapons Pack 002 items supported.")


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 10
	add_child(_hud)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)

	# Crisp subtle center crosshair
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.offset_left = -12; _crosshair.offset_right = 12
	_crosshair.offset_top = -12; _crosshair.offset_bottom = 12
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(func():
		var c := Color(0.96, 0.98, 1.0, 0.78)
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
	_scope_overlay.draw.connect(func():
		var sz := _scope_overlay.size
		var ctr := sz * 0.5
		var r := minf(sz.x, sz.y) * 0.34
		# Dark vignette border around scope circle
		_scope_overlay.draw_arc(ctr, r, 0.0, TAU, 72, Color(0.02, 0.03, 0.05, 0.95), maxf(sz.x, sz.y) * 0.65)
		_scope_overlay.draw_arc(ctr, r, 0.0, TAU, 72, Color(0.45, 0.90, 1.0, 0.85), 2.5)
		_scope_overlay.draw_line(Vector2(ctr.x - r, ctr.y), Vector2(ctr.x + r, ctr.y), Color(0.9, 0.95, 1.0, 0.8), 1.4)
		_scope_overlay.draw_line(Vector2(ctr.x, ctr.y - r), Vector2(ctr.x, ctr.y + r), Color(0.9, 0.95, 1.0, 0.8), 1.4)
		_scope_overlay.draw_circle(ctr, 3.0, Color(1.0, 0.32, 0.25, 0.95))
	)
	root.add_child(_scope_overlay)

	# Context interaction prompt pill (Pickup / Truck Bed / Tailgate)
	_prompt_pill = PanelContainer.new()
	_prompt_pill.visible = false
	_prompt_pill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_pill.offset_left = -220; _prompt_pill.offset_right = 220
	_prompt_pill.offset_top = -170; _prompt_pill.offset_bottom = -134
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
	_toast_lbl.offset_left = -200; _toast_lbl.offset_right = 200
	_toast_lbl.offset_top = -202; _toast_lbl.offset_bottom = -176
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_font_size_override("font_size", 12)
	_toast_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.34))
	root.add_child(_toast_lbl)

	# Sleek rounded 9-slot Hotbar just above bottom Zone Pill
	var bar_card := PanelContainer.new()
	bar_card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar_card.offset_left = -286; bar_card.offset_right = 286
	bar_card.offset_top = -124; bar_card.offset_bottom = -58
	bar_card.add_theme_stylebox_override("panel", UITheme.make_rounded_glass(Color(0.065, 0.08, 0.115, 0.82), Color(0.84, 0.90, 1.0, 0.20), 14, 10, 6))
	root.add_child(bar_card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	bar_card.add_child(vb)

	var top_info := HBoxContainer.new()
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

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_child(row)

	for i in range(MAX_SLOTS):
		var pc := PanelContainer.new()
		pc.custom_minimum_size = Vector2(58, 30)
		pc.add_theme_stylebox_override("panel", UITheme.make_rounded_box(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.14), 8, 4, 2, 1))
		var l := Label.new()
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.clip_text = true
		l.add_theme_font_size_override("font_size", 9)
		pc.add_child(l)
		row.add_child(pc)
		_slot_panels.append(pc)
		_slot_labels.append(l)
	_refresh_hotbar_ui()


func _equip_slot(idx: int) -> void:
	active_slot = clampi(idx, 0, MAX_SLOTS - 1)
	_equip_t = 0.0
	_swing_t = 0.0
	_is_reloading = false
	_charging_throw = false
	if _arc_mesh:
		_arc_mesh.visible = false
	if is_instance_valid(_vm_model):
		_vm_model.queue_free()
		_vm_model = null

	var item_id := hotbar[active_slot]
	if item_id != "":
		var m := ItemCatalogScript.load_mesh_instance(item_id)
		if m:
			ItemCatalogScript.normalize_item_scale(m, item_id)
			_vm_pivot.add_child(m)
			_vm_model = m
	_refresh_hotbar_ui()


func _refresh_hotbar_ui() -> void:
	for i in range(MAX_SLOTS):
		var id := hotbar[i]
		var active := (i == active_slot)
		var border := Color(0.78, 0.52, 1.0, 0.95) if active else Color(1, 1, 1, 0.14)
		var bg := Color(0.32, 0.22, 0.44, 0.65) if active else Color(1, 1, 1, 0.06)
		_slot_panels[i].add_theme_stylebox_override("panel", UITheme.make_rounded_box(bg, border, 8, 4, 2, 1))
		if id == "":
			_slot_labels[i].text = "%d · —" % (i + 1)
			_slot_labels[i].add_theme_color_override("font_color", Color(0.55, 0.58, 0.64))
		else:
			var d: Dictionary = ItemCatalogScript.get_item(id)
			var parts := String(d.get("name", id)).split(" ")
			var nm := parts[parts.size() - 1] if parts.size() > 1 and parts[0] in ["Fire", "Snow", "Repair", "Ice", "Pump", "Police", "Tactical", "Assault", "Gasoline"] else parts[0]
			if id == "gasoline_bomb":
				nm = "Molotov"
			_slot_labels[i].text = "%d %s" % [i + 1, nm.left(8)]
			_slot_labels[i].add_theme_color_override("font_color", Color.WHITE if active else Color(0.84, 0.88, 0.94))

	var cur_id := hotbar[active_slot]
	if cur_id == "":
		_active_name_lbl.text = "Empty Hands · [E] Pick Up"
		_ammo_lbl.text = ""
	else:
		var spec: Dictionary = ItemCatalogScript.get_item(cur_id)
		_active_name_lbl.text = "%s  ·  [LMB] Use  [RMB] Aim/Block  [G] Drop  [Q] Throw" % String(spec.get("name", cur_id))
		if int(spec.get("cat", 0)) == ItemCatalogScript.Category.FIREARM:
			var atype := String(spec.get("ammo", "pistol"))
			_ammo_lbl.text = "%d / %d  (%s)" % [int(mag_ammo.get(cur_id, 0)), int(reserve_ammo.get(atype, 0)), atype.to_upper()]
		else:
			_ammo_lbl.text = ""


func _is_player_on_foot() -> bool:
	return is_instance_valid(_player) and _player.is_physics_processing() and not get_tree().paused


func _unhandled_input(event: InputEvent) -> void:
	if not _is_player_on_foot():
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_equip_slot((active_slot + MAX_SLOTS - 1) % MAX_SLOTS)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_equip_slot((active_slot + 1) % MAX_SLOTS)
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				_trigger_primary_use()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode <= KEY_9:
			_equip_slot(event.keycode - KEY_1)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_R:
			_trigger_reload_or_rev()
		elif event.keycode == KEY_G:
			if hotbar[active_slot] != "":
				_drop_active_item(false, 2.2)
				get_viewport().set_input_as_handled()
		elif event.keycode == KEY_Q:
			if hotbar[active_slot] != "":
				_charging_throw = true
				_throw_charge = 0.25
		elif event.keycode == KEY_E:
			if _focused_item != null and is_instance_valid(_focused_item):
				_pickup_world_item(_focused_item)
				get_viewport().set_input_as_handled()
		elif event.keycode == KEY_F:
			if _near_bed and hotbar[active_slot] != "" and _car and _car.has_method("place_item_in_bed"):
				_place_held_item_in_bed()
				get_viewport().set_input_as_handled()
		elif event.keycode == KEY_T:
			if _near_bed and _car and _car.has_method("toggle_tailgate"):
				var open: bool = _car.toggle_tailgate()
				if has_node("/root/AudioManager"):
					get_node("/root/AudioManager").play_sfx("tailgate_clunk", -3.5, 1.05 if open else 0.90)
				_show_toast("Tailgate Opened" if open else "Tailgate Closed")
				get_viewport().set_input_as_handled()
	elif event is InputEventKey and not event.pressed and event.keycode == KEY_Q and _charging_throw:
		_charging_throw = false
		if _arc_mesh:
			_arc_mesh.visible = false
		_drop_active_item(true, lerpf(6.5, 16.5, _throw_charge))
		_throw_charge = 0.0


func _pickup_world_item(item: Node) -> void:
	var id := String(item.get("item_id"))
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	if spec.is_empty():
		return
	if item.get("is_in_bed") and _car and _car.has_method("remove_item_from_bed"):
		_car.remove_item_from_bed(item, _world_parent)

	if int(spec.get("cat", 0)) == ItemCatalogScript.Category.AMMO:
		var atype := String(spec.get("ammo", "pistol"))
		var grant := int(spec.get("grant", 12))
		reserve_ammo[atype] = int(reserve_ammo.get(atype, 0)) + grant
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").play_sfx("item_pickup", -5.5, 1.12)
		_show_toast("+%d %s Ammo" % [grant, atype.to_upper()])
		item.queue_free()
		_refresh_hotbar_ui()
		return

	# Place in active empty slot, or first empty slot, else swap with active slot
	var target_slot := active_slot
	if hotbar[active_slot] != "":
		for i in range(MAX_SLOTS):
			if hotbar[i] == "":
				target_slot = i
				break
		if hotbar[target_slot] != "":
			_drop_active_item(false, 1.8)
	hotbar[target_slot] = id
	item.queue_free()
	_equip_slot(target_slot)
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx("item_pickup", -5.0, randf_range(0.96, 1.06))
	_show_toast("Picked up %s" % String(spec.get("name", id)))


func _place_held_item_in_bed() -> void:
	var id := hotbar[active_slot]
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


func _drop_active_item(is_throw: bool, speed: float) -> void:
	var id := hotbar[active_slot]
	if id == "":
		return
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam == null:
		return
	var fwd: Vector3 = -cam.global_transform.basis.z
	var item: RigidBody3D = PickupableItemScript.new()
	_world_parent.add_child(item)
	item.setup(id, false)
	item.global_position = cam.global_position + fwd * 1.15 + Vector3(0.0, -0.15, 0.0)
	var impulse: Vector3 = (fwd + Vector3(0.0, 0.28 if is_throw else 0.08, 0.0)).normalized() * speed * item.mass
	item.apply_central_impulse(impulse)
	if is_throw:
		item.apply_torque_impulse(Vector3(randf_range(-1.5, 1.5), randf_range(-0.8, 0.8), randf_range(-2.2, 2.2)))
		if id == "gasoline_bomb":
			item.set("is_gas_bomb_primed", true)
	hotbar[active_slot] = ""
	_equip_slot(active_slot)


func _trigger_primary_use() -> void:
	if _cooldown > 0.0 or _is_reloading:
		return
	var id := hotbar[active_slot]
	if id == "":
		return
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	var cat := int(spec.get("cat", 0))
	_cooldown = float(spec.get("rate", 0.5))

	if cat == ItemCatalogScript.Category.FIREARM:
		_fire_weapon(id, spec)
	elif cat == ItemCatalogScript.Category.THROWABLE:
		_drop_active_item(true, 15.0)
	elif cat == ItemCatalogScript.Category.SHIELD:
		_swing_t = 1.0
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").play_sfx("melee_swing", -5.0, 0.78)
		_show_toast("Shield Bash!")
	else:
		_swing_t = 1.0
		if String(spec.get("action", "")) == "repair" and _car and _player.global_position.distance_to(_car.global_position) < 6.0:
			var hp: float = _car.repair(18.0)
			if has_node("/root/AudioManager"):
				get_node("/root/AudioManager").play_sfx("repair_wrench", -4.0, randf_range(0.94, 1.06))
			_spawn_impact_sparks(_car.global_position + Vector3(0.0, 1.1, 0.0), Color(1.0, 0.82, 0.32))
			_show_toast("Repaired Kia Pickup (%.0f%%)" % hp)
		else:
			if has_node("/root/AudioManager"):
				get_node("/root/AudioManager").play_sfx("melee_swing", -6.0, randf_range(0.90, 1.12))
			_melee_raycast(spec)


func _fire_weapon(id: String, spec: Dictionary) -> void:
	var ammo_left := int(mag_ammo.get(id, 0))
	if ammo_left <= 0:
		_trigger_reload_or_rev()
		return
	mag_ammo[id] = ammo_left - 1
	_recoil_t = 1.0
	if has_node("/root/AudioManager"):
		var atype := String(spec.get("ammo", "pistol"))
		var shot_sfx := "gunshot_pistol"
		if atype == "shotgun":
			shot_sfx = "gunshot_shotgun"
		elif atype == "sniper":
			shot_sfx = "gunshot_rifle"
		get_node("/root/AudioManager").play_sfx(shot_sfx, -2.5, randf_range(0.95, 1.06))
	_muzzle_light.visible = true
	get_tree().create_timer(0.055).timeout.connect(func():
		if is_instance_valid(_muzzle_light):
			_muzzle_light.visible = false
	)
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam:
		var pellets := int(spec.get("pellets", 1))
		var range_m := float(spec.get("range", 140.0))
		var spread := deg_to_rad(float(spec.get("spread", 0.5)))
		var space := _player.get_world_3d().direct_space_state
		for _p in range(pellets):
			var dir: Vector3 = -cam.global_transform.basis.z
			dir = (dir + cam.global_transform.basis.x * randf_range(-spread, spread) + cam.global_transform.basis.y * randf_range(-spread, spread)).normalized()
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + dir * range_m)
			q.collision_mask = 1 | 2 | 8
			q.exclude = [_player.get_rid()]
			var hit := space.intersect_ray(q)
			if hit.has("position"):
				_spawn_impact_sparks(hit["position"] as Vector3, Color(1.0, 0.86, 0.45))
	_refresh_hotbar_ui()


func _melee_raycast(spec: Dictionary) -> void:
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam == null:
		return
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 3.4)
	q.collision_mask = 1 | 2 | 8
	q.exclude = [_player.get_rid()]
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.has("position"):
		var col_c := Color(0.92, 0.96, 1.0) if String(spec.get("action", "")) == "dig" else Color(1.0, 0.78, 0.36)
		_spawn_impact_sparks(hit["position"] as Vector3, col_c)


func _spawn_impact_sparks(pos: Vector3, col: Color) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 14
	p.lifetime = 0.38
	p.position = pos
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 80.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, -10.0, 0)
	pm.scale_min = 0.05
	pm.scale_max = 0.12
	pm.color = col
	p.process_material = pm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	q.material = m
	p.draw_pass_1 = q
	_world_parent.add_child(p)
	p.emitting = true
	get_tree().create_timer(0.8).timeout.connect(func():
		if is_instance_valid(p): p.queue_free()
	)


func _trigger_reload_or_rev() -> void:
	var id := hotbar[active_slot]
	if id == "chainsaw_pole":
		_swing_t = 0.8
		_show_toast("Chainsaw Revved!")
		return
	var spec: Dictionary = ItemCatalogScript.get_item(id)
	if int(spec.get("cat", 0)) != ItemCatalogScript.Category.FIREARM:
		return
	var mag_sz := int(spec.get("mag", 6))
	var cur := int(mag_ammo.get(id, 0))
	var atype := String(spec.get("ammo", "pistol"))
	var res := int(reserve_ammo.get(atype, 0))
	if cur >= mag_sz or res <= 0:
		return
	_is_reloading = true
	_reload_timer = 1.05
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sfx("reload_click", -4.5, randf_range(0.96, 1.05))
	_show_toast("Reloading...")


func _show_toast(msg: String) -> void:
	if _toast_lbl == null:
		return
	_toast_lbl.text = msg
	_toast_lbl.visible = true
	_toast_timer = 2.2


func _update_interaction_scan() -> void:
	if _focused_item and is_instance_valid(_focused_item) and _focused_item.has_method("set_highlighted"):
		_focused_item.set_highlighted(false)
	_focused_item = null

	var on_foot := _is_player_on_foot()
	_near_bed = on_foot and _car != null and _car.has_method("is_player_near_bed") and _car.is_player_near_bed(_player.global_position)

	if on_foot:
		var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
		if cam:
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_transform.basis.z * 4.5)
			q.collision_mask = 8 # PickupableItem layer
			var hit := _player.get_world_3d().direct_space_state.intersect_ray(q)
			if hit.has("collider"):
				var c: Node = hit["collider"]
				if c and c.has_method("set_highlighted"):
					_focused_item = c
					c.set_highlighted(true)

	if _prompt_pill == null:
		return
	if _focused_item != null:
		var fid := String(_focused_item.get("item_id"))
		var fspec: Dictionary = ItemCatalogScript.get_item(fid)
		_prompt_lbl.text = "[E] Pick up %s%s" % [String(fspec.get("name", fid)), " (In Truck Bed)" if _focused_item.get("is_in_bed") else ""]
		_prompt_pill.visible = true
	elif _near_bed:
		var held := hotbar[active_slot]
		var tail_txt := "Close" if (_car and _car.get("tailgate_open")) else "Open"
		if held != "":
			var hspec: Dictionary = ItemCatalogScript.get_item(held)
			_prompt_lbl.text = "[F] Place %s in Bed  ·  [T] %s Tailgate" % [String(hspec.get("name", held)), tail_txt]
		else:
			_prompt_lbl.text = "[T] %s Kia Pickup Tailgate" % tail_txt
		_prompt_pill.visible = true
	else:
		_prompt_pill.visible = false


func _process(delta: float) -> void:
	_elapsed += delta
	_cooldown = maxf(0.0, _cooldown - delta)
	_equip_t = minf(1.0, _equip_t + delta * 5.2)
	_swing_t = maxf(0.0, _swing_t - delta * 3.8)
	_recoil_t = maxf(0.0, _recoil_t - delta * 7.5)

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_lbl:
			_toast_lbl.visible = false

	if _is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_is_reloading = false
			var id := hotbar[active_slot]
			var spec: Dictionary = ItemCatalogScript.get_item(id)
			var need := int(spec.get("mag", 6)) - int(mag_ammo.get(id, 0))
			var atype := String(spec.get("ammo", "pistol"))
			var take := mini(need, int(reserve_ammo.get(atype, 0)))
			mag_ammo[id] = int(mag_ammo.get(id, 0)) + take
			reserve_ammo[atype] = int(reserve_ammo.get(atype, 0)) - take
			_refresh_hotbar_ui()

	if _charging_throw:
		_throw_charge = minf(1.0, _throw_charge + delta * 1.15)
		_update_throw_arc()

	var on_foot := _is_player_on_foot()
	var is_fp: bool = on_foot and not (_player.has_method("is_third_person") and _player.is_third_person())
	if _hud:
		_hud.visible = on_foot
	if _vm_pivot:
		_vm_pivot.visible = is_fp

	if not on_foot:
		return

	_update_interaction_scan()

	# Continuous hold-LMB for automatic rifles & chainsaw pole
	var cur_id := hotbar[active_slot]
	var cur_spec: Dictionary = ItemCatalogScript.get_item(cur_id)
	var cat := int(cur_spec.get("cat", 0))
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _cooldown <= 0.0:
		if cur_id == "chainsaw_pole" or bool(cur_spec.get("auto", false)):
			_trigger_primary_use()

	# ADS / Shield Raise on RMB
	var rmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	_ads_blend = move_toward(_ads_blend, 1.0 if (rmb and cat == ItemCatalogScript.Category.FIREARM) else 0.0, delta * 8.0)
	_block_blend = move_toward(_block_blend, 1.0 if (rmb and cat == ItemCatalogScript.Category.SHIELD) else 0.0, delta * 7.5)

	# Sniper scope overlay
	var scoped: bool = bool(cur_spec.get("scoped", false)) and _ads_blend > 0.72 and is_fp
	if _scope_overlay:
		_scope_overlay.visible = scoped
	if _crosshair:
		_crosshair.visible = not scoped
	if _vm_model:
		_vm_model.visible = not scoped

	var fp_cam := _player.get_node_or_null("CameraPivot/FirstPersonCamera") as Camera3D
	if fp_cam and not _player.is_sprinting():
		var want_fov := 24.0 if scoped else lerpf(75.0, 56.0, _ads_blend)
		fp_cam.fov = lerpf(fp_cam.fov, want_fov, 1.0 - exp(-12.0 * delta))

	# Smooth procedural 1st-person viewmodel animation
	var spd: float = _player.get_horizontal_speed() if _player.has_method("get_horizontal_speed") else 0.0
	_bob_phase += delta * (10.5 if spd > 5.5 else 6.8) * (1.0 if spd > 0.4 else 0.22)
	var bob_x := cos(_bob_phase) * (0.018 if spd > 0.4 else 0.004)
	var bob_y := sin(_bob_phase * 2.0) * (0.016 if spd > 0.4 else 0.005)
	var eq_drop := (1.0 - _equip_t) * -0.45
	var reload_dip := sin(_reload_timer * PI) * -0.18 if _is_reloading else 0.0

	var base_pos := Vector3(0.32, -0.28, -0.58)
	if cat == ItemCatalogScript.Category.SHIELD:
		base_pos = Vector3(0.38, -0.30, -0.55).lerp(Vector3(0.06, -0.20, -0.48), _block_blend)
	elif cat == ItemCatalogScript.Category.FIREARM:
		base_pos = Vector3(0.28, -0.24, -0.52).lerp(Vector3(0.0, -0.14, -0.42), _ads_blend)

	var swing_arc := sin(_swing_t * PI)
	_vm_pivot.position = base_pos + Vector3(bob_x, bob_y + eq_drop + reload_dip, _recoil_t * 0.09 - swing_arc * 0.14)
	_vm_pivot.rotation = Vector3(-swing_arc * 0.95 + _recoil_t * 0.18, swing_arc * 0.35, -swing_arc * 0.25)


func _update_throw_arc() -> void:
	if _arc_mesh == null or _player == null:
		return
	var cam: Camera3D = _player.get_active_camera() if _player.has_method("get_active_camera") else null
	if cam == null:
		return
	var start: Vector3 = cam.global_position + (-cam.global_transform.basis.z) * 0.8 + Vector3(0, -0.15, 0)
	var v0: Vector3 = (-cam.global_transform.basis.z + Vector3(0, 0.28, 0)).normalized() * lerpf(6.5, 16.5, _throw_charge)
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.42, 0.92, 1.0, 0.85)
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, mat)
	for i in range(18):
		var t := float(i) * 0.08
		var p: Vector3 = start + v0 * t + Vector3(0, -4.9 * t * t, 0)
		im.surface_add_vertex(p)
	im.surface_end()
	_arc_mesh.mesh = im
	_arc_mesh.visible = true
