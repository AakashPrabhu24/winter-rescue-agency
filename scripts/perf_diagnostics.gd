class_name PerfDiagnostics
extends RefCounted

## Lightweight, zero-overhead-when-disabled runtime performance & WebGL visual-regression diagnostics.
## Has no _process or _physics_process hooks; work occurs only when capture_snapshot() is called.


static func capture_snapshot(world: Node) -> Dictionary:
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	var process_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var physics_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var frame_ms: float = (1000.0 / fps) if fps > 0.0 else process_ms

	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var objects_in_frame: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))

	var visible_mesh_nodes: int = 0
	var visible_multimesh_nodes: int = 0
	var active_lights_omni_spot: int = 0
	var active_gpu_particles: int = 0
	var unbatched_pine_nodes: int = 0
	var waterfall_has_untextured_slab: bool = false
	var mist_bank_has_untextured_quad: bool = false
	var seen_next_pass: Dictionary = {}

	if world != null:
		var stack: Array[Node] = [world]
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			for ch in node.get_children():
				stack.append(ch)

			if node is MeshInstance3D:
				var mi := node as MeshInstance3D
				var node_name := String(mi.name)
				if node_name.begins_with("Pine_"):
					unbatched_pine_nodes += 1
				if _is_node_visible(mi, world):
					visible_mesh_nodes += 1
					_collect_next_pass_from_mesh(mi, seen_next_pass)
					if node_name.begins_with("Waterfall_") and _mesh_has_untextured_standard_material(mi):
						waterfall_has_untextured_slab = true
			elif node is MultiMeshInstance3D:
				var mmi := node as MultiMeshInstance3D
				if _is_node_visible(mmi, world):
					visible_multimesh_nodes += 1
					_collect_next_pass_from_multimesh(mmi, seen_next_pass)
			elif node is OmniLight3D or node is SpotLight3D:
				var light := node as Light3D
				if _is_node_visible(light, world) and light.light_energy > 0.001:
					active_lights_omni_spot += 1
			elif node is GPUParticles3D:
				var gp := node as GPUParticles3D
				if gp.emitting and _is_node_visible(gp, world):
					active_gpu_particles += 1

		var mist_banks: Node = world.get_node_or_null("AtmosphereFX/ValleyMistBanks")
		if mist_banks == null:
			mist_banks = world.find_child("ValleyMistBanks", true, false)
		if mist_banks != null:
			for ch in mist_banks.get_children():
				if ch is MeshInstance3D and String(ch.name).begins_with("MistBank_"):
					var mist_mi := ch as MeshInstance3D
					if _is_node_visible(mist_mi, world) and _mesh_has_untextured_standard_material(mist_mi):
						mist_bank_has_untextured_quad = true
						break

	var depth_prepass_enabled: bool = bool(ProjectSettings.get_setting("rendering/driver/depth_prepass/enable", false))

	return {
		"fps": fps,
		"frame_ms": frame_ms,
		"process_ms": process_ms,
		"physics_ms": physics_ms,
		"draw_calls": draw_calls,
		"primitives": primitives,
		"objects_in_frame": objects_in_frame,
		"visible_mesh_nodes": visible_mesh_nodes,
		"visible_multimesh_nodes": visible_multimesh_nodes,
		"active_lights_omni_spot": active_lights_omni_spot,
		"active_gpu_particles": active_gpu_particles,
		"next_pass_materials": seen_next_pass.size(),
		"mist_bank_has_untextured_quad": mist_bank_has_untextured_quad,
		"waterfall_has_untextured_slab": waterfall_has_untextured_slab,
		"unbatched_pine_nodes": unbatched_pine_nodes,
		"depth_prepass_enabled": depth_prepass_enabled,
	}


static func _is_node_visible(node: Node, root: Node) -> bool:
	if node.is_inside_tree():
		if node is Node3D:
			return (node as Node3D).is_visible_in_tree()
		if node is CanvasItem:
			return (node as CanvasItem).is_visible_in_tree()
		return true
	var cur: Node = node
	while cur != null:
		if cur is Node3D and not (cur as Node3D).visible:
			return false
		if cur is CanvasItem and not (cur as CanvasItem).visible:
			return false
		if cur == root:
			break
		cur = cur.get_parent()
	return true


static func _mesh_has_untextured_standard_material(mi: MeshInstance3D) -> bool:
	if mi.material_override != null:
		return _is_untextured_standard_mat(mi.material_override)
	if mi.mesh != null:
		for si in range(mi.mesh.get_surface_count()):
			if _is_untextured_standard_mat(mi.get_active_material(si)):
				return true
		if mi.mesh is PrimitiveMesh:
			var pm_mat: Material = (mi.mesh as PrimitiveMesh).material
			if pm_mat != null and _is_untextured_standard_mat(pm_mat):
				return true
	return false


static func _is_untextured_standard_mat(mat: Material) -> bool:
	if mat is StandardMaterial3D:
		return (mat as StandardMaterial3D).albedo_texture == null
	return false


static func _collect_next_pass_from_mesh(mi: MeshInstance3D, seen: Dictionary) -> void:
	if mi.material_override != null:
		if mi.material_override.next_pass != null:
			seen[mi.material_override.get_instance_id()] = true
		return
	if mi.mesh == null:
		return
	for si in range(mi.mesh.get_surface_count()):
		var mat: Material = mi.get_active_material(si)
		if mat != null and mat.next_pass != null:
			seen[mat.get_instance_id()] = true


static func _collect_next_pass_from_multimesh(mmi: MultiMeshInstance3D, seen: Dictionary) -> void:
	if mmi.material_override != null:
		if mmi.material_override.next_pass != null:
			seen[mmi.material_override.get_instance_id()] = true
		return
	if mmi.multimesh == null or mmi.multimesh.mesh == null:
		return
	var mesh: Mesh = mmi.multimesh.mesh
	for si in range(mesh.get_surface_count()):
		var mat: Material = mesh.surface_get_material(si)
		if mat != null and mat.next_pass != null:
			seen[mat.get_instance_id()] = true
