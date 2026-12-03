class_name RingCheckpoint
extends MeshInstance3D

## Aro de checkpoint para el circuito contrarreloj.
## Gestiona el estado visual (activo, próximo, inactivo/pasado) y detecta
## el paso del avión mediante su Area3D hijo.

signal ring_passed(ring_index: int)

enum State { INACTIVE, NEXT, ACTIVE, PASSED }

@export var ring_index: int = 0

var _state: State = State.INACTIVE
var _trigger_area: Area3D = null
var _pulse_time: float = 0.0

static var _mat_active: StandardMaterial3D = null
static var _mat_next: StandardMaterial3D = null


func _ready() -> void:
	_ensure_materials()
	_trigger_area = find_child("TriggerArea", false, false) as Area3D
	if _trigger_area:
		_trigger_area.body_entered.connect(_on_body_entered)
	_apply_state()


static func _ensure_materials() -> void:
	if not _mat_active:
		_mat_active = StandardMaterial3D.new()
		_mat_active.albedo_color = Color(1.0, 0.82, 0.15, 1.0)
		_mat_active.emission_enabled = true
		_mat_active.emission = Color(1.0, 0.62, 0.08, 1.0)
		_mat_active.emission_energy_multiplier = 2.2
		_mat_active.roughness = 0.25

	if not _mat_next:
		_mat_next = StandardMaterial3D.new()
		_mat_next.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_next.albedo_color = Color(0.25, 0.82, 1.0, 0.32)
		_mat_next.emission_enabled = true
		_mat_next.emission = Color(0.2, 0.75, 1.0, 1.0)
		_mat_next.emission_energy_multiplier = 0.6
		_mat_next.roughness = 0.3


func set_state(new_state: State) -> void:
	_state = new_state
	if is_inside_tree():
		_apply_state()


func _apply_state() -> void:
	match _state:
		State.ACTIVE:
			visible = true
			_pulse_time = 0.0
			set_process(true)
			set_surface_override_material(0, _mat_active)
			if _trigger_area:
				_trigger_area.set_deferred("monitoring", true)
		State.NEXT:
			visible = true
			set_process(false)
			scale = Vector3.ONE
			set_surface_override_material(0, _mat_next)
			if _trigger_area:
				_trigger_area.set_deferred("monitoring", false)
		State.INACTIVE, State.PASSED:
			visible = false
			set_process(false)
			scale = Vector3.ONE
			if _trigger_area:
				_trigger_area.set_deferred("monitoring", false)


func _process(delta: float) -> void:
	_pulse_time += delta
	var s: float = 1.0 + 0.055 * (0.5 + 0.5 * sin(_pulse_time * 5.0))
	scale = Vector3.ONE * s


func _on_body_entered(body: Node3D) -> void:
	if _state != State.ACTIVE:
		return
	if body.name != "PlayerPlane":
		return
	if body.get("_is_destroyed") == true:
		return
	ring_passed.emit(ring_index)
