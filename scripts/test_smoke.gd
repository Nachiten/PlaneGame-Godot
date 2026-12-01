extends SceneTree
## Headless smoke test for terrain math, ring clearance, cache, flight boost, and crash physics.

var _inst: Node = null
var _ran: bool = false

func _init() -> void:
	var scene: PackedScene = load("res://Assets/NACHITEN/scenes/plane_scene.tscn")
	if not scene:
		push_error("Failed to load plane_scene.tscn")
		quit(1)
		return
	_inst = scene.instantiate()
	root.add_child(_inst)


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	# 1. Terrain normals, NaN check, and ring clearance
	var terrain := _inst.find_child("ProceduralTerrain", true, false)
	assert(terrain != null, "ProceduralTerrain missing")
	var mesh_inst := terrain.find_child("TerrainMesh", false, false) as MeshInstance3D
	assert(mesh_inst != null and mesh_inst.mesh != null, "TerrainMesh not generated")
	var arrays: Array = mesh_inst.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	assert(verts.size() > 0 and verts.size() == normals.size(), "Invalid terrain mesh arrays")
	for i in range(0, verts.size(), 97):
		assert(not is_nan(verts[i].y), "NaN terrain height")
		assert(normals[i].y > 0.0, "Terrain normal pointing underground at idx %d" % i)

	var rings_node := _inst.find_child("Rings", true, false)
	assert(rings_node != null, "Rings container missing")
	for c in rings_node.get_children():
		var rp := (c as Node3D).global_position
		var h: float = terrain.get_height_at(rp.x, rp.z)
		assert(not is_nan(h), "NaN height under ring %s" % c.name)
		if rp.y > 14.0:
			assert(h <= rp.y - 13.9, "Ring %s clearance failed: h=%.2f vs rp.y=%.2f" % [c.name, h, rp.y])

	# 2. Terrain cache hit on rebuild
	var first_mesh: Mesh = mesh_inst.mesh
	terrain.generate_terrain()
	assert(mesh_inst.mesh == first_mesh, "Terrain cache miss on identical rebuild")

	# 3. PlaneController boost, min_speed & HUD disable cleanup
	var plane := _inst.find_child("PlayerPlane", true, false)
	assert(plane != null, "PlayerPlane missing")
	assert(is_equal_approx(plane.min_speed, 22.0), "Expected min_speed 22.0")
	plane._boost = 10.0
	plane._boost_exhausted = true
	plane.add_boost(35.0)
	assert(is_equal_approx(plane._boost, 45.0) and not plane._boost_exhausted, "add_boost failed to clear exhaustion")
	if plane._bounds_warning_label:
		plane._bounds_warning_label.visible = true
	plane.set_controls_enabled(false)
	assert(not plane._boost_hud_layer.visible, "Boost HUD stayed visible after set_controls_enabled(false)")
	assert(not plane._bounds_warning_label.visible, "Bounds warning stayed visible after set_controls_enabled(false)")
	plane.set_controls_enabled(true)

	# 4. RingCircuitManager progression & bonus time
	var mgr := _inst.find_child("RingCircuitManager", true, false)
	assert(mgr != null, "RingCircuitManager missing")
	mgr._on_ring_passed(0)
	assert(mgr._state == mgr.GameState.PLAYING and mgr._current_index == 1, "Ring 0 did not start circuit")
	var t_before: float = mgr._time_remaining
	mgr._on_ring_passed(1)
	assert(mgr._current_index == 2 and mgr._time_remaining > t_before, "Ring 1 did not advance or add bonus time")

	# 5. PlaneDestruction.explode()
	var destruction := plane.find_child("PlaneDestruction", false, false)
	assert(destruction != null, "PlaneDestruction missing")
	var fuselage: RigidBody3D = destruction.explode(plane, Vector3(0.0, -5.0, 35.0), plane.global_position)
	assert(fuselage != null, "explode() returned null fuselage")
	assert(fuselage.linear_velocity.y >= 0.0, "Fuselage Y velocity is negative")
	assert(fuselage.find_child("*", true, false) != null, "Fuselage has no children/colliders")

	print("SMOKE_TEST_PASSED")
	_inst.queue_free()
	quit(0)
	return true
