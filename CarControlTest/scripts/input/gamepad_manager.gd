class_name GamepadManager
extends RefCounted

## 物理手柄硬件事件采集、死区归一化、掉线通知与 menu 边沿检测
## 独立于 UI 页签，仅采集物理手柄输入

signal snapshot_changed(snapshot: AppModels.GamepadSnapshot)
signal gamepad_connected(device_id: int, device_name: String)
signal active_gamepad_disconnected(device_id: int, device_name: String)
signal menu_toggle_requested()

var _snapshot: AppModels.GamepadSnapshot = AppModels.GamepadSnapshot.new()
var _capture_enabled: bool = true
var _deadzone: float = AppDefaults.DEFAULT_DEADZONE
var _menu_held: bool = false


func get_snapshot() -> AppModels.GamepadSnapshot:
	return _snapshot


func is_gamepad_connected() -> bool:
	return _snapshot.connected


func get_deadzone() -> float:
	return _deadzone


func set_system_flat(flat_value: float) -> void:
	_deadzone = maxf(AppDefaults.DEFAULT_DEADZONE, clampf(flat_value, 0.0, 0.5))


func apply_deadzone(raw_value: float) -> float:
	var clamped := clampf(raw_value, -1.0, 1.0)
	if absf(clamped) < _deadzone:
		return 0.0
	return clamped


func sync_connected_devices() -> void:
	var joypads := Input.get_connected_joypads()
	if joypads.is_empty():
		if _snapshot.connected:
			var old_id := _snapshot.device_id
			var old_name := _snapshot.device_name
			_snapshot.clear_all()
			_menu_held = false
			active_gamepad_disconnected.emit(old_id, old_name)
			snapshot_changed.emit(_snapshot)
		return

	if not _snapshot.connected or not joypads.has(_snapshot.device_id):
		var first_id: int = joypads[0]
		_adopt_device(first_id, Input.get_joy_name(first_id), Input.get_joy_guid(first_id))


func on_joy_connection_changed(device_id: int, connected: bool, device_name_override: String = "", device_guid_override: String = "") -> void:
	if connected:
		if not _snapshot.connected:
			var has_os_joy := Input.get_connected_joypads().has(device_id)
			var d_name := device_name_override if not device_name_override.is_empty() else (Input.get_joy_name(device_id) if has_os_joy else "")
			var d_guid := device_guid_override if not device_guid_override.is_empty() else (Input.get_joy_guid(device_id) if has_os_joy else "")
			_adopt_device(device_id, d_name, d_guid)
	else:
		if _snapshot.connected and _snapshot.device_id == device_id:
			var old_name := _snapshot.device_name
			_snapshot.clear_all()
			_menu_held = false
			active_gamepad_disconnected.emit(device_id, old_name)
			snapshot_changed.emit(_snapshot)


func set_capture_enabled(enabled: bool) -> void:
	if _capture_enabled == enabled:
		return
	_capture_enabled = enabled
	# 切后台/失焦时使输入失效；返回前台时先清零，等待新事件更新，不复用旧快照
	_snapshot.clear_inputs()
	_menu_held = false
	snapshot_changed.emit(_snapshot)


func invalidate_and_clear_input() -> void:
	_snapshot.clear_inputs()
	_menu_held = false
	snapshot_changed.emit(_snapshot)


func handle_input_event(event: InputEvent) -> bool:
	if event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		return handle_axis_event(m.device, m.axis, m.axis_value)
	if event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		return handle_button_event(b.device, b.button_index, b.pressed, b.is_echo())
	return false


func handle_axis_event(device_id: int, axis: int, axis_value: float) -> bool:
	if not _capture_enabled:
		return false
	if not _snapshot.connected:
		var has_os_joy := Input.get_connected_joypads().has(device_id)
		_adopt_device(device_id, Input.get_joy_name(device_id) if has_os_joy else "", Input.get_joy_guid(device_id) if has_os_joy else "")
	if device_id != _snapshot.device_id:
		return false

	_snapshot.raw_axes[axis] = axis_value
	_snapshot.input_valid = true

	match axis:
		JOY_AXIS_LEFT_X:
			_snapshot.lx = apply_deadzone(axis_value)
		JOY_AXIS_LEFT_Y:
			# 保留 Android/Godot 上负下正符号
			_snapshot.ly = apply_deadzone(axis_value)
		JOY_AXIS_RIGHT_X:
			_snapshot.rx = apply_deadzone(axis_value)
		JOY_AXIS_RIGHT_Y:
			# 仅用于手柄测试展示，不参与运动计算
			_snapshot.ry = apply_deadzone(axis_value)
		JOY_AXIS_TRIGGER_LEFT:
			# 仅用于手柄测试展示，不参与运动计算
			_snapshot.lt = clampf(axis_value, 0.0, 1.0)
		JOY_AXIS_TRIGGER_RIGHT:
			_snapshot.rt = clampf(axis_value, 0.0, 1.0)

	snapshot_changed.emit(_snapshot)
	return true


func handle_button_event(device_id: int, button_index: int, pressed: bool, is_echo: bool = false) -> bool:
	if not _capture_enabled:
		return false
	if not _snapshot.connected:
		var has_os_joy := Input.get_connected_joypads().has(device_id)
		_adopt_device(device_id, Input.get_joy_name(device_id) if has_os_joy else "", Input.get_joy_guid(device_id) if has_os_joy else "")
	if device_id != _snapshot.device_id:
		return false

	_snapshot.input_valid = true
	if pressed:
		_snapshot.buttons[button_index] = true
	else:
		_snapshot.buttons.erase(button_index)

	# MENU / START 首次按下边沿触发使能切换，长按重复事件不重复切换
	if button_index == JOY_BUTTON_START:
		if pressed:
			if not is_echo and not _menu_held:
				_menu_held = true
				snapshot_changed.emit(_snapshot)
				menu_toggle_requested.emit()
				return true
		else:
			_menu_held = false

	snapshot_changed.emit(_snapshot)
	return true


func _adopt_device(device_id: int, device_name: String, device_guid: String) -> void:
	_snapshot.clear_all()
	_snapshot.connected = true
	_snapshot.device_id = device_id
	_snapshot.device_name = device_name if not device_name.is_empty() else ("Gamepad #%d" % device_id)
	_snapshot.device_guid = device_guid
	_menu_held = false
	gamepad_connected.emit(device_id, _snapshot.device_name)
	snapshot_changed.emit(_snapshot)
