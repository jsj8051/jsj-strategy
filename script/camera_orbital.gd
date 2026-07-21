extends Camera3D

## 球体环绕摄像机
## 鼠标拖拽旋转，滚轮缩放，始终看向原点

@export var min_distance: float = 5.0
@export var max_distance: float = 200.0
@export var start_distance: float = 80.0
@export var zoom_speed: float = 3.0
@export var rotate_speed: float = 0.005
@export var key_speed: float = 2.0

var _phi: float = 0.0
var _theta: float = PI / 2
var _dist: float
var _dragging: bool = false
var _drag_origin: Vector2

func _ready() -> void:
	_dist = start_distance
	_update_position()

func _process(delta: float) -> void:
	var moved := false
	if Input.is_key_pressed(KEY_A):
		_phi += key_speed * delta
		moved = true
	if Input.is_key_pressed(KEY_D):
		_phi -= key_speed * delta
		moved = true
	if Input.is_key_pressed(KEY_W):
		_theta -= key_speed * delta
		moved = true
	if Input.is_key_pressed(KEY_S):
		_theta += key_speed * delta
		moved = true
	if moved:
		_theta = clamp(_theta, 0.05, PI - 0.05)
		_update_position()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and not _dragging:
				_dragging = true
				_drag_origin = event.position
			elif not event.pressed:
				_dragging = false

		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist = max(min_distance, _dist - zoom_speed)
			_update_position()
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist = min(max_distance, _dist + zoom_speed)
			_update_position()

	if event is InputEventMouseMotion and _dragging:
		var delta = event.position - _drag_origin
		_drag_origin = event.position
		_phi += delta.x * rotate_speed
		_theta -= delta.y * rotate_speed
		_theta = clamp(_theta, 0.05, PI - 0.05)
		_update_position()

func _update_position() -> void:
	var x = _dist * sin(_theta) * cos(_phi)
	var y = _dist * cos(_theta)
	var z = _dist * sin(_theta) * sin(_phi)
	global_position = Vector3(x, y, z)
	look_at(Vector3.ZERO)
