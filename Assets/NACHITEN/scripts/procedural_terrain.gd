@tool
extends Node3D

## Generador de Terreno Procedural con Montañas
## Esculpe cordilleras y valles de escala alpina en tiempo de ejecución
## con triángulos pequeños estilizados (~6m) y colores vibrantes (valles verdes, roca y nieve).

@export_group("Dimensiones")
## Tamaño total del terreno en el mundo (X = ancho, Y = largo/profundidad)
@export var terrain_size: Vector2 = Vector2(2400.0, 3800.0)
## Desplazamiento del centro del terreno para cubrir la pista de aros
@export var center_offset: Vector3 = Vector3(250.0, 0.0, 1900.0)
## Resolución de la cuadrícula (X, Z). 380x580 genera triángulos de ~6 metros (más pequeños que el avión)
@export var grid_resolution: Vector2i = Vector2i(380, 580)
## Altura máxima de las cumbres montañosas (escala alpina monumental de casi 500m)
@export var max_height: float = 460.0

@export_group("Ruido Procedural")
## Frecuencia del ruido (0.0016 genera cadenas montañosas majestuosas y valles amplios)
@export var noise_frequency: float = 0.0016
## Octavas fractales para rugosidad y detalle en las faldas
@export var noise_octaves: int = 4
## Semilla aleatoria
@export var noise_seed: int = 1337

@export_group("Cañón de Vuelo y Aros")
## Radio protegido alrededor del punto de spawn inicial (0, 0)
@export var spawn_clear_radius: float = 200.0
## Si está activo, detecta automáticamente los aros y esculpe un cañón para que nunca queden enterrados
@export var clear_rings_path: bool = true
## Radio de despeje alrededor de cada aro
@export var ring_clear_radius: float = 72.0

@export_group("Visual y Física")
## Generar colisión tridimensional para que el avión pueda colisionar con las montañas
@export var generate_collision: bool = true
## Material del terreno con shader de pasto, roca y nieve
@export var terrain_material: Material = preload("res://Assets/NACHITEN/shaders/mountain_terrain_material.tres")

@export_tool_button("Regenerar Terreno", "Reload") var _btn_regen := _regenerate_in_editor

var _noise: FastNoiseLite = null
var _mesh_instance: MeshInstance3D = null
var _static_body: StaticBody3D = null
var _collision_shape: CollisionShape3D = null
var _ring_positions: Array[Vector3] = []

static var _terrain_cache: Dictionary = {}


func _ready() -> void:
	_setup_nodes()
	_init_noise()
	_collect_ring_positions()
	generate_terrain()


func _regenerate_in_editor() -> void:
	_setup_nodes()
	_init_noise()
	_collect_ring_positions()
	generate_terrain()


func _setup_nodes() -> void:
	_mesh_instance = find_child("TerrainMesh", false, false) as MeshInstance3D
	if not _mesh_instance:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "TerrainMesh"
		add_child(_mesh_instance)

	if generate_collision:
		_static_body = find_child("TerrainCollider", false, false) as StaticBody3D
		if not _static_body:
			_static_body = StaticBody3D.new()
			_static_body.name = "TerrainCollider"
			add_child(_static_body)

		_collision_shape = _static_body.find_child("CollisionShape3D", false, false) as CollisionShape3D
		if not _collision_shape:
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "CollisionShape3D"
			_static_body.add_child(_collision_shape)


func _init_noise() -> void:
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = noise_seed
	_noise.frequency = noise_frequency
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = noise_octaves
	_noise.fractal_gain = 0.45


func _collect_ring_positions() -> void:
	_ring_positions.clear()
	var root: Node = get_parent()
	if get_tree():
		if Engine.is_editor_hint() and get_tree().edited_scene_root:
			root = get_tree().edited_scene_root
		elif not Engine.is_editor_hint() and get_tree().current_scene:
			root = get_tree().current_scene
	if not root:
		return
	var rings_parent := root.find_child("Rings", false, false)
	var candidates: Array = rings_parent.get_children() if rings_parent else root.find_children("*Ring*", "Node3D", true, false)
	var ring_nodes: Array[Node3D] = []
	for node in candidates:
		if node is RingCheckpoint:
			ring_nodes.append(node as Node3D)
	ring_nodes.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.name.naturalnocasecmp_to(b.name) < 0
	)
	for r in ring_nodes:
		_ring_positions.append(r.global_position)


## Genera la malla procedural de montañas y la colisión de alto rendimiento
func generate_terrain() -> void:
	var res_x: int = max(2, grid_resolution.x)
	var res_z: int = max(2, grid_resolution.y)

	var step_x: float = terrain_size.x / float(res_x - 1)
	var step_z: float = terrain_size.y / float(res_z - 1)

	var cache_key := ""
	if not Engine.is_editor_hint():
		cache_key = "%s|%s|%s|%.3f|%.6f|%d|%d|%.1f|%s|%.1f|%s" % [
			terrain_size, center_offset, grid_resolution, max_height,
			noise_frequency, noise_octaves, noise_seed,
			spawn_clear_radius, str(clear_rings_path), ring_clear_radius,
			str(_ring_positions)
		]
		if _terrain_cache.has(cache_key):
			var cached: Dictionary = _terrain_cache[cache_key]
			_mesh_instance.mesh = cached["mesh"]
			if terrain_material:
				_mesh_instance.material_override = terrain_material
			if generate_collision and _collision_shape and cached.has("shape"):
				_collision_shape.shape = cached["shape"]
				_collision_shape.scale = Vector3(step_x, 1.0, step_z)
				_collision_shape.position = Vector3(center_offset.x, 0.0, center_offset.z)
			return

	var half_x: float = terrain_size.x * 0.5
	var half_z: float = terrain_size.y * 0.5

	# 1. Precalcular elevaciones en arrays contiguos para máximo rendimiento
	var heights: Array = []
	heights.resize(res_z)
	for j in range(res_z):
		var row := PackedFloat32Array()
		row.resize(res_x)
		var wz: float = center_offset.z - half_z + float(j) * step_z
		for i in range(res_x):
			var wx: float = center_offset.x - half_x + float(i) * step_x
			row[i] = get_height_at(wx, wz)
		heights[j] = row

	# 2. Construir geometría optimizada mediante ArrayMesh directo
	var quads_x: int = res_x - 1
	var quads_z: int = res_z - 1
	var num_vertices: int = quads_x * quads_z * 6

	var verts := PackedVector3Array()
	verts.resize(num_vertices)
	var normals := PackedVector3Array()
	normals.resize(num_vertices)

	var idx: int = 0
	for j in range(quads_z):
		var z0: float = center_offset.z - half_z + float(j) * step_z
		var z1: float = z0 + step_z
		var row0: PackedFloat32Array = heights[j]
		var row1: PackedFloat32Array = heights[j + 1]

		for i in range(quads_x):
			var x0: float = center_offset.x - half_x + float(i) * step_x
			var x1: float = x0 + step_x

			var p00 := Vector3(x0, row0[i], z0)
			var p10 := Vector3(x1, row0[i + 1], z0)
			var p01 := Vector3(x0, row1[i], z1)
			var p11 := Vector3(x1, row1[i + 1], z1)

			# Triángulo 1 (p00, p10, p11)
			var n1: Vector3 = (p11 - p00).cross(p10 - p00).normalized()
			verts[idx] = p00; normals[idx] = n1; idx += 1
			verts[idx] = p10; normals[idx] = n1; idx += 1
			verts[idx] = p11; normals[idx] = n1; idx += 1

			# Triángulo 2 (p00, p11, p01)
			var n2: Vector3 = (p01 - p00).cross(p11 - p00).normalized()
			verts[idx] = p00; normals[idx] = n2; idx += 1
			verts[idx] = p11; normals[idx] = n2; idx += 1
			verts[idx] = p01; normals[idx] = n2; idx += 1

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh_instance.mesh = mesh

	if terrain_material:
		_mesh_instance.material_override = terrain_material

	# 3. Colisión física (Alto Rendimiento con HeightMapShape3D)
	# HeightMapShape3D es extremadamente rápido de generar (evita lag de BVH)
	# y previene tunneling al tener volumen sólido hacia abajo.
	var shape: HeightMapShape3D = null
	if generate_collision and _collision_shape and not Engine.is_editor_hint():
		shape = HeightMapShape3D.new()
		shape.map_width = res_x
		shape.map_depth = res_z

		var map_data := PackedFloat32Array()
		map_data.resize(res_x * res_z)

		var data_idx: int = 0
		for j in range(res_z):
			var row: PackedFloat32Array = heights[j]
			for i in range(res_x):
				map_data[data_idx] = row[i]
				data_idx += 1

		shape.map_data = map_data
		_collision_shape.shape = shape
		
		# Alinear la escala y posición del collider con la cuadrícula procedural
		_collision_shape.scale = Vector3(step_x, 1.0, step_z)
		_collision_shape.position = Vector3(center_offset.x, 0.0, center_offset.z)

	if not Engine.is_editor_hint() and cache_key != "":
		var entry := {"mesh": mesh}
		if shape:
			entry["shape"] = shape
		_terrain_cache[cache_key] = entry


## Retorna la elevación Y en cualquier coordenada del mundo (x, z)
func get_height_at(world_x: float, world_z: float) -> float:
	var n: float = _noise.get_noise_2d(world_x, world_z) # [-1.0, 1.0]
	var norm: float = clampf((n + 1.0) * 0.5, 0.0, 1.0) # [0.0, 1.0]
	var h: float = pow(norm, 1.4) * max_height

	# 1. Proteger zona de despegue (spawn del avión en 0, 0)
	var dist_spawn: float = Vector2(world_x, world_z).length()
	if dist_spawn < spawn_clear_radius:
		var spawn_factor: float = clampf(dist_spawn / spawn_clear_radius, 0.0, 1.0)
		spawn_factor = spawn_factor * spawn_factor * (3.0 - 2.0 * spawn_factor)
		h *= spawn_factor

	# 2. Cañón automático continuo a lo largo del recorrido entre aros
	if clear_rings_path and _ring_positions.size() > 0:
		var r_clear: float = ring_clear_radius
		var r_clear_sq: float = r_clear * r_clear
		var count: int = _ring_positions.size()
		if count == 1:
			var rp: Vector3 = _ring_positions[0]
			var dx: float = world_x - rp.x
			var dz: float = world_z - rp.z
			var d_sq: float = dx * dx + dz * dz
			if d_sq < r_clear_sq:
				var ring_factor: float = sqrt(d_sq) / r_clear
				ring_factor = ring_factor * ring_factor * (3.0 - 2.0 * ring_factor)
				var max_allowed: float = maxf(0.0, rp.y - 14.0)
				h = minf(h, lerpf(max_allowed, h, ring_factor))
		else:
			for i in range(count - 1):
				var a: Vector3 = _ring_positions[i]
				var b: Vector3 = _ring_positions[i + 1]
				if world_x < minf(a.x, b.x) - r_clear or world_x > maxf(a.x, b.x) + r_clear:
					continue
				if world_z < minf(a.z, b.z) - r_clear or world_z > maxf(a.z, b.z) + r_clear:
					continue
				var abx: float = b.x - a.x
				var abz: float = b.z - a.z
				var ab_len_sq: float = abx * abx + abz * abz
				var t: float = 0.0
				if ab_len_sq > 0.0001:
					t = clampf(((world_x - a.x) * abx + (world_z - a.z) * abz) / ab_len_sq, 0.0, 1.0)
				var cx: float = a.x + abx * t
				var cz: float = a.z + abz * t
				var dx: float = world_x - cx
				var dz: float = world_z - cz
				var d_sq: float = dx * dx + dz * dz
				if d_sq < r_clear_sq:
					var ring_factor: float = sqrt(d_sq) / r_clear
					ring_factor = ring_factor * ring_factor * (3.0 - 2.0 * ring_factor)
					var path_y: float = lerpf(a.y, b.y, t)
					var max_allowed: float = maxf(0.0, path_y - 14.0)
					h = minf(h, lerpf(max_allowed, h, ring_factor))

	# 3. Suavizar los bordes exteriores del terreno hacia Y=0 para evitar cortes bruscos
	const EDGE_FADE := 180.0
	var half_w: float = terrain_size.x * 0.5
	var half_d: float = terrain_size.y * 0.5
	var edge_dist_x: float = half_w - absf(world_x - center_offset.x)
	var edge_dist_z: float = half_d - absf(world_z - center_offset.z)
	var min_edge_dist: float = minf(edge_dist_x, edge_dist_z)
	if min_edge_dist < EDGE_FADE:
		var edge_t: float = clampf(min_edge_dist / EDGE_FADE, 0.0, 1.0)
		edge_t = edge_t * edge_t * (3.0 - 2.0 * edge_t)
		h *= edge_t

	return h
