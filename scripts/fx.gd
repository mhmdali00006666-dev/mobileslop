class_name FX
extends RefCounted
## Pooled static helpers for particles, floating damage text, muzzle flashes and rings.

const MAX_ACTIVE_BURSTS := 14
const MAX_POOLED_BURSTS := 18
const MAX_ACTIVE_FLASHES := 28
const MAX_POOLED_FLASHES := 32
const MAX_ACTIVE_POPUPS := 24
const MAX_POOLED_POPUPS := 28

static var _active_bursts := 0
static var _active_flashes := 0
static var _active_popups := 0
static var _burst_pool: Array[GPUParticles3D] = []
static var _flash_pool: Array[Node3D] = []
static var _popup_pool: Array[Label3D] = []
static var _particle_material_cache: Dictionary = {}
static var _burst_mesh_cache: Dictionary = {}
static var _flash_mesh: SphereMesh
static var _flash_materials: Dictionary = {}

static func _particle_mat(color: Color, speed: float, spread: float, gravity: float, scale_min: float, scale_max: float, up_bias: float = 0.5) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, up_bias, 1.0 - up_bias)
	pm.spread = spread
	pm.initial_velocity_min = speed * 0.5
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -gravity, 0)
	pm.scale_min = scale_min
	pm.scale_max = scale_max
	pm.damping_min = 1.0
	pm.damping_max = 3.0
	pm.color = color
	pm.angular_velocity_min = -180
	pm.angular_velocity_max = 180
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(0.7, 0.9))
	curve.add_point(Vector2(1, 0))
	var curve_texture := CurveTexture.new()
	curve_texture.curve = curve
	pm.scale_curve = curve_texture
	return pm

static func burst(parent: Node, pos: Vector3, color: Color, count: int = 16, size: float = 0.12, speed: float = 5.0, lifetime: float = 0.6, gravity: float = 9.0, spread: float = 60.0, emissive: bool = false) -> void:
	if _active_bursts >= MAX_ACTIVE_BURSTS:
		return
	_active_bursts += 1
	var particles: GPUParticles3D
	if not _burst_pool.is_empty():
		particles = _burst_pool.pop_back()
	else:
		particles = GPUParticles3D.new()
		particles.one_shot = true
		particles.explosiveness = 1.0
		particles.randomness = 0.4
		particles.local_coords = false
		particles.emitting = false
	var process_key := "%s|%.2f|%.2f|%.2f|%.3f|%.3f" % [color.to_html(), speed, spread, gravity, size * 0.6, size * 1.4]
	if not _particle_material_cache.has(process_key):
		_particle_material_cache[process_key] = _particle_mat(color, speed, spread, gravity, size * 0.6, size * 1.4)
	particles.process_material = _particle_material_cache[process_key]
	var mesh_key := color.to_html() + ("|em" if emissive else "|std")
	if not _burst_mesh_cache.has(mesh_key):
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.8
		if emissive:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = 2.0
		mesh.material = material
		_burst_mesh_cache[mesh_key] = mesh
	particles.draw_pass_1 = _burst_mesh_cache[mesh_key]
	particles.amount = count
	particles.lifetime = lifetime
	particles.position = pos
	if particles.get_parent() != parent:
		if particles.get_parent() != null:
			particles.reparent(parent)
		else:
			parent.add_child(particles)
	particles.visible = true
	particles.restart()
	var tree := parent.get_tree()
	if tree:
		tree.create_timer(lifetime + 0.3).timeout.connect(_release_burst.bind(particles))
	else:
		_release_burst(particles)

static func _release_burst(particles: GPUParticles3D) -> void:
	_active_bursts = maxi(0, _active_bursts - 1)
	if not is_instance_valid(particles) or particles.is_queued_for_deletion():
		return
	particles.emitting = false
	particles.visible = false
	if _burst_pool.size() < MAX_POOLED_BURSTS:
		_burst_pool.append(particles)
	else:
		particles.queue_free()

## Floating 3D damage/reward text; labels are recycled after their tween finishes.
static func popup(parent: Node, pos: Vector3, text: String, color: Color = Color.WHITE, size: int = 96, rise: float = 1.2, time: float = 0.8) -> void:
	if _active_popups >= MAX_ACTIVE_POPUPS:
		return
	_active_popups += 1
	var label: Label3D
	if not _popup_pool.is_empty():
		label = _popup_pool.pop_back()
	else:
		label = Label3D.new()
	label.text = text
	label.font = Globals.font("bold")
	label.font_size = mini(size, 72)
	var dist := 12.0
	if Globals.game and Globals.game.camera:
		if Globals.game.camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
			dist = Globals.game.camera.size * 0.45
		else:
			dist = clampf(Globals.game.camera.global_position.distance_to(pos), 4.0, 60.0)
	label.pixel_size = 0.0030 * (dist / 12.0)
	label.outline_size = int(mini(size, 72) * 0.13)
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.modulate = color
	label.modulate.a = 1.0
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.position = pos
	label.scale = Vector3.ONE
	if label.get_parent() != parent:
		if label.get_parent() != null:
			label.reparent(parent)
		else:
			parent.add_child(label)
	label.visible = true
	var tw := parent.create_tween()
	tw.set_parallel(true)
	tw.tween_property(label, "position:y", pos.y + rise, time).set_ease(Tween.EASE_OUT)
	tw.tween_property(label, "scale", Vector3.ONE * 1.25, 0.12).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(label, "modulate:a", 0.0, time * 0.4)
	tw.chain().tween_callback(_release_popup.bind(label))

static func _release_popup(label: Label3D) -> void:
	_active_popups = maxi(0, _active_popups - 1)
	if not is_instance_valid(label) or label.is_queued_for_deletion():
		return
	label.visible = false
	label.modulate.a = 0.0
	if _popup_pool.size() < MAX_POOLED_POPUPS:
		_popup_pool.append(label)
	else:
		label.queue_free()

## Short-lived emissive flash. Small muzzle flashes do not allocate dynamic lights.
static func flash(parent: Node, pos: Vector3, color: Color, radius: float = 0.25, light_energy: float = 4.0, time: float = 0.07) -> void:
	if _active_flashes >= MAX_ACTIVE_FLASHES:
		return
	_active_flashes += 1
	var node: Node3D
	if not _flash_pool.is_empty():
		node = _flash_pool.pop_back()
	else:
		node = Node3D.new()
		node.name = "PooledFlash"
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "Mesh"
		if _flash_mesh == null:
			_flash_mesh = SphereMesh.new()
			_flash_mesh.radius = 0.5
			_flash_mesh.height = 1.0
			_flash_mesh.radial_segments = 8
			_flash_mesh.rings = 4
		mesh_instance.mesh = _flash_mesh
		node.add_child(mesh_instance)
		var light := OmniLight3D.new()
		light.name = "Light"
		light.visible = false
		light.shadow_enabled = false
		node.add_child(light)
	var mi := node.get_node("Mesh") as MeshInstance3D
	var material_key := color.to_html()
	if not _flash_materials.has(material_key):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 3.0
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_materials[material_key] = material
	mi.material_override = _flash_materials[material_key]
	var omni := node.get_node("Light") as OmniLight3D
	omni.visible = light_energy >= 8.0
	if omni.visible:
		omni.light_color = color
		omni.light_energy = light_energy
		omni.omni_range = minf(4.0, radius * 3.0)
	node.position = pos
	node.scale = Vector3.ONE * radius * 2.0
	if node.get_parent() != parent:
		if node.get_parent() != null:
			node.reparent(parent)
		else:
			parent.add_child(node)
	node.visible = true
	var tw := parent.create_tween()
	tw.tween_property(node, "scale", Vector3.ONE * 0.2, time)
	tw.tween_callback(_release_flash.bind(node))

static func _release_flash(node: Node3D) -> void:
	_active_flashes = maxi(0, _active_flashes - 1)
	if not is_instance_valid(node) or node.is_queued_for_deletion():
		return
	node.visible = false
	var light := node.get_node_or_null("Light") as OmniLight3D
	if light:
		light.visible = false
	if _flash_pool.size() < MAX_POOLED_FLASHES:
		_flash_pool.append(node)
	else:
		node.queue_free()

## Ring shockwave on the ground.
static func ring(parent: Node, pos: Vector3, color: Color, max_radius: float = 3.0, time: float = 0.4) -> void:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.9
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 6
	mi.mesh = torus
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = material
	mi.position = pos + Vector3(0, 0.05, 0)
	mi.scale = Vector3.ONE * 0.2
	parent.add_child(mi)
	var tw := parent.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(max_radius, 1.0, max_radius), time).set_ease(Tween.EASE_OUT)
	tw.tween_property(material, "albedo_color:a", 0.0, time)
	tw.chain().tween_callback(mi.queue_free)

static func clear_pools() -> void:
	for particles in _burst_pool:
		if is_instance_valid(particles):
			particles.queue_free()
	for node in _flash_pool:
		if is_instance_valid(node):
			node.queue_free()
	for label in _popup_pool:
		if is_instance_valid(label):
			label.queue_free()
	_burst_pool.clear()
	_flash_pool.clear()
	_popup_pool.clear()
	_active_bursts = 0
	_active_flashes = 0
	_active_popups = 0
