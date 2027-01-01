class_name Bullet
extends Node3D
## Pooled projectile. Uses a coarse spatial grid to test only nearby targets.

var velocity := Vector3(0, 0, -48.0)
var damage := 10.0
var life := 1.5
var pierce := 0
var splash := 0.0
var _prev: Vector3
var _w: Dictionary = {}
var _hit_ids: Dictionary = {}
var _active := false
var _projectile_mesh: MeshInstance3D
var _launcher_light: OmniLight3D
var _launcher_tip: MeshInstance3D

static var _mesh_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _launcher_tip_mesh: SphereMesh
static var _launcher_tip_material: StandardMaterial3D

func _ready() -> void:
	_projectile_mesh = MeshInstance3D.new()
	_projectile_mesh.name = "ProjectileMesh"
	_projectile_mesh.rotation.x = PI * 0.5
	_projectile_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_projectile_mesh)
	visible = false
	set_physics_process(false)

func setup(w: Dictionary, dmg: float, shot_velocity: Vector3, origin: Vector3) -> void:
	_w = w
	damage = dmg
	velocity = shot_velocity
	pierce = int(w.get("pierce", 0))
	splash = float(w.get("splash", 0.0))
	life = 2.2 if splash > 0.0 else 1.5
	_hit_ids.clear()
	_active = true
	visible = true
	set_physics_process(true)
	if is_inside_tree():
		global_position = origin
		_apply_visuals()
		_prev = global_position
		if velocity.length_squared() > 0.0001:
			look_at(global_position + velocity, Vector3.UP)
	else:
		position = origin

func _apply_visuals() -> void:
	if _projectile_mesh == null:
		return
	var id := str(_w.get("id", "rifle"))
	if not _mesh_cache.has(id):
		var size: Vector2 = _w.get("size", Vector2(0.07, 1.0))
		var mesh := CapsuleMesh.new()
		mesh.radius = size.x
		mesh.height = size.y
		mesh.radial_segments = 8
		mesh.rings = 3
		_mesh_cache[id] = mesh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = _w.get("color", Color.YELLOW)
		mat.emission_enabled = true
		mat.emission = _w.get("emission", Color.ORANGE)
		mat.emission_energy_multiplier = 5.0 if splash <= 0.0 else 2.0
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if splash <= 0.0 else BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_mat_cache[id] = mat
	_projectile_mesh.mesh = _mesh_cache[id]
	_projectile_mesh.material_override = _mat_cache[id]
	if splash > 0.0:
		if _launcher_light == null:
			_launcher_light = OmniLight3D.new()
			_launcher_light.name = "LauncherLight"
			_launcher_light.light_color = Color(1.0, 0.5, 0.15)
			_launcher_light.light_energy = 1.5
			_launcher_light.omni_range = 3.0
			_launcher_light.shadow_enabled = false
			add_child(_launcher_light)
		if _launcher_tip == null:
			if _launcher_tip_mesh == null:
				_launcher_tip_mesh = SphereMesh.new()
				_launcher_tip_mesh.radius = 0.12
				_launcher_tip_mesh.height = 0.24
			if _launcher_tip_material == null:
				_launcher_tip_material = StandardMaterial3D.new()
				_launcher_tip_material.albedo_color = Color(1.0, 0.5, 0.1)
				_launcher_tip_material.emission_enabled = true
				_launcher_tip_material.emission = Color(1.0, 0.45, 0.1)
				_launcher_tip_material.emission_energy_multiplier = 6.0
				_launcher_tip_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_launcher_tip = MeshInstance3D.new()
			_launcher_tip.name = "LauncherTip"
			_launcher_tip.mesh = _launcher_tip_mesh
			_launcher_tip.material_override = _launcher_tip_material
			_launcher_tip.position = Vector3(0, 0, 0.4)
			_launcher_tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_launcher_tip)
		_launcher_light.visible = true
		_launcher_tip.visible = true
	else:
		if _launcher_light:
			_launcher_light.visible = false
		if _launcher_tip:
			_launcher_tip.visible = false

func deactivate() -> void:
	if not _active:
		return
	_active = false
	visible = false
	set_physics_process(false)
	_hit_ids.clear()

func _physics_process(delta: float) -> void:
	if not _active:
		return
	var game = Globals.game
	if game == null or not game.is_playing():
		return
	life -= delta
	if life <= 0.0:
		if splash > 0.0:
			_explode(global_position)
		game.release_bullet(self)
		return
	_prev = global_position
	global_position += velocity * delta
	var min_x := clampi(int(floor((minf(_prev.x, global_position.x) + 3.5) / 2.0)), 0, 5)
	var max_x := clampi(int(floor((maxf(_prev.x, global_position.x) + 6.5) / 2.0)), 0, 5)
	var player_z: float = game.player.global_position.z
	var min_z := clampi(int(floor((minf(_prev.z, global_position.z) - player_z + 85.5) / 4.0)), 0, 23)
	var max_z := clampi(int(floor((maxf(_prev.z, global_position.z) - player_z + 90.5) / 4.0)), 0, 23)
	for z_cell in range(min_z, max_z + 1):
		for x_cell in range(min_x, max_x + 1):
			for t in game.get_target_grid_cell(x_cell, z_cell):
				if not is_instance_valid(t) or not t.alive:
					continue
				if _hit_ids.has(t.get_instance_id()):
					continue
				var tp: Vector3 = t.global_position
				if tp.z < minf(_prev.z, global_position.z) - t.hit_radius or tp.z > maxf(_prev.z, global_position.z) + t.hit_radius:
					continue
				if absf(tp.x - global_position.x) > t.hit_radius + 0.2:
					continue
				var hit_pos := Vector3(global_position.x, global_position.y, tp.z)
				if splash > 0.0:
					_explode(hit_pos)
					game.release_bullet(self)
					return
				_hit_ids[t.get_instance_id()] = true
				t.hit(damage, hit_pos)
				if pierce > 0:
					pierce -= 1
					continue
				game.release_bullet(self)
				return

func _explode(pos: Vector3) -> void:
	var game = Globals.game
	var parent := get_parent()
	FX.flash(parent, pos, Color(1.0, 0.7, 0.3), 1.3, 8.0, 0.14)
	FX.burst(parent, pos, Color(1.0, 0.55, 0.15), 30, 0.22, 9.0, 0.6, 6.0, 90.0, true)
	FX.burst(parent, pos, Color(0.25, 0.22, 0.2), 22, 0.3, 5.0, 1.1, 2.0, 90.0)
	FX.ring(parent, Vector3(pos.x, 0.05, pos.z), Color(1.0, 0.6, 0.2, 0.9), splash * 1.3, 0.35)
	Sfx.play("explosion", -5.0, 0.12, 1.0, 0.05)
	if game:
		game.camera_shake(0.3)
		game.damage_targets_in_radius(pos, splash, damage)
