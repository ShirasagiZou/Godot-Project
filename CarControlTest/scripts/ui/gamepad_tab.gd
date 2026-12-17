extends MarginContainer

## 页签 4：手柄测试（只读物理输入展示、控制使能状态分离展示、实时 Twist 映射预览）
## 严格不提供可点击代替手柄发起运动的虚拟按钮

@onready var visualizer: GamepadVisualizer = %GamepadVisualizer
@onready var device_name_label: Label = %DeviceNameLabel
@onready var device_status_label: Label = %DeviceStatusLabel
@onready var enable_panel: PanelContainer = %EnablePanel
@onready var enable_status_label: Label = %EnableStatusLabel
@onready var enable_hint_label: Label = %EnableHintLabel
@onready var twist_linear_x_label: Label = %TwistLinearXLabel
@onready var twist_linear_y_label: Label = %TwistLinearYLabel
@onready var twist_angular_z_label: Label = %TwistAngularZLabel
@onready var twist_scale_label: Label = %TwistScaleLabel
@onready var transmit_state_label: Label = %TransmitStateLabel
@onready var active_keys_label: Label = %ActiveKeysLabel


func _ready() -> void:
	AppController.gamepad_snapshot_updated.connect(_on_gamepad_updated)
	AppController.motion_state_updated.connect(_on_motion_updated)
	AppController.connection_state_changed.connect(_refresh_all)
	AppController.fleet_state_changed.connect(_refresh_all)
	_refresh_all()


func _refresh_all() -> void:
	if AppController.gamepad_manager != null:
		_on_gamepad_updated(AppController.gamepad_manager.get_snapshot())
	if AppController.motion_controller != null:
		_on_motion_updated(AppController.motion_controller.get_state())


func _on_gamepad_updated(snap: AppModels.GamepadSnapshot) -> void:
	var dz := AppController.gamepad_manager.get_deadzone() if AppController.gamepad_manager != null else AppDefaults.DEFAULT_DEADZONE
	visualizer.update_snapshot(snap, dz)

	if snap.connected:
		device_name_label.text = "%s (ID %d)" % [snap.device_name, snap.device_id]
		device_status_label.text = "已连接（死区 %.2f）" % dz
		device_status_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
	else:
		device_name_label.text = "无设备"
		device_status_label.text = "未连接（运动输入不可用）"
		device_status_label.add_theme_color_override("font_color", ThemePalette.WARNING)

	var preview := AppController.get_computed_twist_preview()
	twist_scale_label.text = "%.2f  (RT=%.2f × 10)" % [snap.trigger_scale(), snap.rt]
	twist_linear_x_label.text = "%.3f" % preview.linear_x
	twist_linear_y_label.text = "%.3f" % preview.linear_y
	twist_angular_z_label.text = "%.3f" % preview.angular_z

	if snap.buttons.is_empty():
		active_keys_label.text = "当前按下按键：无"
	else:
		var names: PackedStringArray = PackedStringArray()
		var keys := snap.buttons.keys()
		keys.sort()
		for k in keys:
			names.append(_button_name(int(k)))
		active_keys_label.text = "当前按下按键：" + ", ".join(names)


func _on_motion_updated(st: AppModels.MotionState) -> void:
	if st.enabled:
		enable_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS, 8))
		enable_status_label.text = "控制已使能"
		enable_status_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
		enable_hint_label.text = "按物理 MENU 键可立即关闭并停车"
		transmit_state_label.text = "正在以 10 Hz 发布至 %s（已发 %d 帧）" % [AppController.get_active_cmd_vel_topic(), st.send_count]
		transmit_state_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
	else:
		enable_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 8))
		enable_status_label.text = "控制未使能"
		enable_status_label.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)
		enable_hint_label.text = "需在前台、手柄已连接且 ROS 已连接时按物理 MENU 键开启"
		transmit_state_label.text = "未发送运动指令（目标话题：%s）" % AppController.get_active_cmd_vel_topic()
		transmit_state_label.add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)


func _button_name(btn: int) -> String:
	match btn:
		JOY_BUTTON_A: return "A"
		JOY_BUTTON_B: return "B"
		JOY_BUTTON_X: return "X"
		JOY_BUTTON_Y: return "Y"
		JOY_BUTTON_BACK: return "BACK"
		JOY_BUTTON_GUIDE: return "HOME"
		JOY_BUTTON_START: return "MENU"
		JOY_BUTTON_LEFT_STICK: return "L3"
		JOY_BUTTON_RIGHT_STICK: return "R3"
		JOY_BUTTON_LEFT_SHOULDER: return "LB"
		JOY_BUTTON_RIGHT_SHOULDER: return "RB"
		JOY_BUTTON_DPAD_UP: return "UP"
		JOY_BUTTON_DPAD_DOWN: return "DOWN"
		JOY_BUTTON_DPAD_LEFT: return "LEFT"
		JOY_BUTTON_DPAD_RIGHT: return "RIGHT"
		_: return "BTN_%d" % btn
