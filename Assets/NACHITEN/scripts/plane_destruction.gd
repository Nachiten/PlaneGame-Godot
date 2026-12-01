class_name PlaneDestruction
extends Node

## Sistema de Destrucción y Desmembramiento Físico del Avión
## Separa cada parte del modelo (fuselaje, flaps, hélice, ruedas, cristal, etc.)
## convirtiéndolas en RigidBody3D individuales con impulsos explosivos y giro realista.

## Velocidad de reproducción de la explosión (1.0 = normal, 0.2 = cámara lenta épica, 3.0 = rápida)
@export_range(0.05, 5.0, 0.05) var explosion_speed: float = 1.0

@export var explosion_force_min: float = 3.0
@export var explosion_force_max: float = 7.0
## Velocidad lineal máxima permitida para los escombros (m/s) para evitar dispersión excesiva
@export var debris_max_linear_speed: float = 20.0
@export var angular_speed_max: float = 12.0
@export var upward_bias: float = 0.3

var _is_destroyed: bool = false
var _cached_shapes: Dictionary = {}
var _debris_physics_material: PhysicsMaterial = null
var _explosion_vfx_scene: PackedScene = preload("res://Assets/NACHITEN/scenes/explosion_vfx.tscn")
var _explosion_material: ShaderMaterial = preload("res://Assets/NACHITEN/shaders/explosion_material.tres")


func _ready() -> void:
	_debris_physics_material = PhysicsMaterial.new()
	_debris_physics_material.bounce = 0.08
	_debris_physics_material.friction = 0.80

	# 1. Pre-calentar el shader en la GPU para eliminar el lagazo en el momento del impacto
	_prewarm_gpu_shader()

	# 2. Pre-calcular las formas de colisión de las piezas durante la carga para evitar tirones de CPU
	call_deferred("_precalculate_collision_shapes")


## Crea una malla microscópica invisible en pantalla para obligar al driver de GPU
## a compilar el shader de explosión en el arranque en vez de congelar el juego al chocar
func _prewarm_gpu_shader() -> void:
	if not _explosion_material:
		return
	var dummy := MeshInstance3D.new()
	dummy.name = "ShaderPrewarmDummy"
	var sphere := SphereMesh.new()
	sphere.radius = 0.001
	sphere.height = 0.002
	dummy.mesh = sphere
	dummy.material_override = _explosion_material
	dummy.extra_cull_margin = 1000.0
	dummy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dummy)
	# Liberar tras compilar el shader para no ejecutarlo cada frame
	get_tree().create_timer(0.1).timeout.connect(dummy.queue_free)


## Recorre recursivamente un árbol de nodos para extraer todos los MeshInstance3D
func _collect_mesh_instances(node: Node, list: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		list.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_mesh_instances(child, list)


## Pre-calcula los convex shapes de cada pieza del avión en memoria
func _precalculate_collision_shapes() -> void:
	var plane_body := get_parent() as Node3D
	if not plane_body:
		return
	var model_root := plane_body.find_child("SM_Veh_Plane_Stunt_01", true, false) as Node3D
	if not model_root:
		return

	var all_meshes: Array[MeshInstance3D] = []
	_collect_mesh_instances(model_root, all_meshes)

	for mesh_node in all_meshes:
		var shape_key: int = mesh_node.get_instance_id()
		if mesh_node.mesh and not _cached_shapes.has(shape_key):
			# Usamos BoxShape3D escalado al tamaño real en mundo (los modelos .blend suelen venir en cm = 0.01)
			var box := BoxShape3D.new()
			var mesh_scale: Vector3 = mesh_node.global_transform.basis.get_scale().abs()
			var aabb: AABB = mesh_node.mesh.get_aabb()
			box.size = (aabb.size * mesh_scale).max(Vector3(0.2, 0.2, 0.2)) # Evitar que sea 0 en algún eje
			_cached_shapes[shape_key] = box


## Dispara el desmembramiento y la explosión
func explode(plane_body: CharacterBody3D, impact_velocity: Vector3, contact_point: Vector3 = Vector3.ZERO) -> RigidBody3D:
	if _is_destroyed:
		return null
	_is_destroyed = true

	var world_root: Node = plane_body.get_parent()
	if not world_root:
		world_root = plane_body.get_tree().current_scene

	if contact_point == Vector3.ZERO:
		contact_point = plane_body.global_position

	# ── FIX: Desactivar la física del CharacterBody3D PRIMERO, antes de spawnear los escombros.
	# Si esperamos al paso 5, el avión sigue colisionando con el terreno mientras los RigidBody3D
	# se instancian encima, causando impulsos de despenetración violentos que empujan los escombros
	# hacia abajo y atraviesan el HeightMapShape3D.
	plane_body.collision_layer = 0
	plane_body.collision_mask = 0
	plane_body.velocity = Vector3.ZERO
	var main_col := plane_body.find_child("CollisionShape3D", false, false) as CollisionShape3D
	if main_col:
		main_col.set_deferred("disabled", true)

	# 1. Instanciar el efecto de explosión aplicando la velocidad configurada
	if _explosion_vfx_scene:
		var vfx: Node3D = _explosion_vfx_scene.instantiate() as Node3D
		if "speed_scale" in vfx:
			vfx.speed_scale = explosion_speed
		world_root.add_child(vfx)
		vfx.global_position = contact_point

	# 2. Contenedor de escombros en el mundo
	var debris_container := Node3D.new()
	debris_container.name = "PlaneCrashDebris"
	debris_container.top_level = true
	world_root.add_child(debris_container)

	# 3. Buscar el modelo visual del avión
	var model_root := plane_body.find_child("SM_Veh_Plane_Stunt_01", true, false) as Node3D
	if not model_root:
		push_warning("PlaneDestruction: No se encontró SM_Veh_Plane_Stunt_01 en el avión")
		return null

	# Recopilar todos los MeshInstance3D (recursivo para soportar jerarquías de Blender)
	var mesh_nodes: Array[MeshInstance3D] = []
	_collect_mesh_instances(model_root, mesh_nodes)

	var main_fuselage_rb: RigidBody3D = null

	# 4. Convertir cada pieza en un RigidBody3D independiente
	for mesh_node in mesh_nodes:
		var rb := _create_debris_part(mesh_node, contact_point, impact_velocity)
		if rb:
			debris_container.add_child(rb)
			var part_lower := mesh_node.name.to_lower()
			if part_lower == "sm_veh_plane_stunt_01" or "fuselage" in part_lower or main_fuselage_rb == null:
				main_fuselage_rb = rb

	# 5. Ocultar el modelo original
	model_root.visible = false

	return main_fuselage_rb


## Construye un RigidBody3D con colisión, masa y momentum explosivo para una pieza específica
func _create_debris_part(mesh_node: MeshInstance3D, explosion_origin: Vector3, impact_velocity: Vector3) -> RigidBody3D:
	var mesh: Mesh = mesh_node.mesh
	if not mesh:
		return null

	var rb := RigidBody3D.new()
	rb.name = "Debris_" + mesh_node.name
	# RigidBody3D descarta la escala de su transform; la aplicamos a Visual y al collider.
	# También elevamos 1.5m sobre el impacto para no nacer enterrado en el HeightMapShape3D.
	var mesh_tf: Transform3D = mesh_node.global_transform
	var mesh_scale: Vector3 = mesh_tf.basis.get_scale()
	var spawn_tf := Transform3D(mesh_tf.basis.orthonormalized(), mesh_tf.origin + Vector3.UP * 1.5)
	rb.transform = spawn_tf

	# Capa de colisión: los escombros residen en Capa 2 y solo colisionan con Capa 1 (suelo y terreno)
	rb.collision_layer = 2
	rb.collision_mask = 1

	# Material físico compartido con rebote y fricción realista (metal contra tierra)
	if not _debris_physics_material:
		_debris_physics_material = PhysicsMaterial.new()
		_debris_physics_material.bounce = 0.08
		_debris_physics_material.friction = 0.80
	rb.physics_material_override = _debris_physics_material
	rb.linear_damp = 2.5
	rb.angular_damp = 2.5
	# CCD activado solo si la velocidad de impacto es alta (>25 m/s).
	# A baja velocidad se desactiva para no penalizar el rendimiento.
	# HeightMapShape3D tiene volumen sólido, por lo que CCD es suficiente para evitar tunneling.
	rb.continuous_cd = impact_velocity.length() > 25.0

	# Asignar masa según el tipo de componente (más balanceado para piezas cortadas)
	var part_name := mesh_node.name.to_lower()
	if "fuselage" in part_name or "body" in part_name or part_name == "sm_veh_plane_stunt_01":
		rb.mass = 12.0 # Trozos de fuselaje
	elif "wing" in part_name:
		rb.mass = 7.0  # Alas
	elif "tail" in part_name:
		rb.mass = 5.0  # Cola
	elif "wheel" in part_name or "prop" in part_name:
		rb.mass = 4.5  # Hélice y tren de aterrizaje
	elif "flap" in part_name:
		rb.mass = 3.0  # Alerones y timón
	elif "glass" in part_name:
		rb.mass = 2.0  # Cúpula de cristal
	else:
		rb.mass = 4.0  # Accesorios / piezas cortadas genéricas

	# Crear MeshInstance3D visual clonado
	var visual := MeshInstance3D.new()
	visual.name = "Visual"
	visual.mesh = mesh
	visual.scale = mesh_scale
	visual.cast_shadow = mesh_node.cast_shadow
	# Copiar materiales de superficie
	for s in range(mesh_node.get_surface_override_material_count()):
		var mat := mesh_node.get_surface_override_material(s)
		if mat:
			visual.set_surface_override_material(s, mat)
	rb.add_child(visual)

	# Crear CollisionShape3D y ajustar su posición según la geometría
	var col_shape := CollisionShape3D.new()
	col_shape.name = "Collider"
	var shape: Shape3D = _cached_shapes.get(mesh_node.get_instance_id(), null)
	if not shape:
		var box := BoxShape3D.new()
		box.size = (mesh.get_aabb().size * mesh_scale.abs()).max(Vector3(0.2, 0.2, 0.2))
		shape = box

	if shape is BoxShape3D:
		col_shape.position = mesh.get_aabb().get_center() * mesh_scale
		
		# A prueba de balas: Sobrescribir el centro de masa de Godot
		# Si en Blender el Origin estaba lejos de la geometría, esto obliga a Godot 
		# a balancear el peso exactamente en el centro de la pieza visual.
		rb.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		rb.center_of_mass = col_shape.position

	col_shape.shape = shape
	rb.add_child(col_shape)

	# --- Vector de Impulso Explosivo ---
	var part_pos: Vector3 = spawn_tf.origin
	var outward_dir: Vector3 = (part_pos - explosion_origin)
	if outward_dir.length_squared() < 0.05:
		outward_dir = Vector3(randf_range(-1.0, 1.0), randf_range(0.2, 1.0), randf_range(-1.0, 1.0))
	outward_dir = outward_dir.normalized()

	# Sesgo hacia arriba controlado
	outward_dir.y = maxf(outward_dir.y, 0.15) + randf_range(0.2, upward_bias + 0.2)
	outward_dir = (outward_dir + Vector3(randf_range(-0.3, 0.3), randf_range(0.0, 0.25), randf_range(-0.3, 0.3))).normalized()

	var force_mag: float = randf_range(explosion_force_min, explosion_force_max)

	# Inercia hacia adelante proporcional a la velocidad del choque (reducida al 15%)
	# ── FIX: Eliminar la componente Y negativa de impact_velocity antes de aplicarla.
	# Si el avión impactó en picado (impact_velocity.y muy negativo), transmitir esa
	# inercia hacia abajo a los escombros los empuja directamente contra el terreno,
	# causando tunneling incluso con el spawn_origin elevado.
	var safe_impact := impact_velocity
	safe_impact.y = maxf(safe_impact.y, 0.0)
	var forward_momentum: Vector3 = safe_impact * randf_range(0.05, 0.15)
	var raw_velocity: Vector3 = forward_momentum + outward_dir * force_mag
	# ── FIX: Garantizar que la velocidad Y resultante nunca sea negativa (nunca hacia el suelo).
	# Esto impide que la suma forward_momentum + impulso explosivo termine empujando hacia abajo.
	raw_velocity.y = maxf(raw_velocity.y, 0.5)
	# Clampear la velocidad máxima para evitar catapultado violento por depenetración
	if raw_velocity.length() > debris_max_linear_speed:
		raw_velocity = raw_velocity.normalized() * debris_max_linear_speed
	rb.linear_velocity = raw_velocity

	# Giro angular controlado
	rb.angular_velocity = Vector3(
		randf_range(-angular_speed_max, angular_speed_max),
		randf_range(-angular_speed_max, angular_speed_max),
		randf_range(-angular_speed_max, angular_speed_max)
	)

	return rb

