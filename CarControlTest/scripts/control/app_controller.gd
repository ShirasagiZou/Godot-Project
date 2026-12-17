extends Node

## 全局应用协调器（Autoload）：统一管理生命周期、100 ms 运动调度、手柄输入与 ROS 通信会话
## 仅向 UI 暴露只读状态和非运动配置操作，不提供任何 UI 发起运动的入口

signal connection_state_changed()
signal status_observation_updated(observation: AppModels.StatusObservation)
signal gamepad_snapshot_updated(snapshot: AppModels.GamepadSnapshot)
signal motion_state_updated(state: AppModels.MotionState)
signal fleet_state_changed()
signal logs_updated(entries: PackedStringArray)

const MAX_LOG_ENTRIES := 40

var settings_store: SettingsStore
var ros_client: RosClient
var gamepad_manager: GamepadManager
var motion_controller: MotionController
var fleet_module: FleetModule
var parameter_module: ParameterModule

var _saved_config: AppModels.ConnectionConfig = AppModels.ConnectionConfig.new()
var _foreground_active: bool = true
var _logs: PackedStringArray = PackedStringArray()


func _ready() -> void:
	# 仅横屏、前台保持常亮（允许用户手动熄屏）
	_apply_platform_display_rules(true)

	settings_store = SettingsStore.new()
	ros_client = RosClient.new()
	gamepad_manager = GamepadManager.new()
	motion_controller = MotionController.new(ros_client, gamepad_manager)
	fleet_module = FleetModule.new(ros_client, settings_store)
	parameter_module = ParameterModule.new()

	# 启动前同步当前生效的速度话题（编队模式 /cmd_vel，或单车模式 /carN/cmd_vel）
	ros_client.set_cmd_vel_topic(fleet_module.get_active_cmd_vel_topic())

	_connect_signals()

	# 同步已连接手柄（首次接入保持未使能且输入清零）
	gamepad_manager.sync_connected_devices()
	Input.joy_connection_changed.connect(_on_input_joy_connection_changed)

	# 启动优先加载本地配置，无保存值时使用默认配置，并仅尝试连接一次
	_saved_config = settings_store.load_connection_config()
	_append_log("加载连接配置：%s" % _saved_config.build_ws_url())
	ros_client.connect_to(_saved_config)


func _process(_delta: float) -> void:
	var now_ms := Time.get_ticks_msec()
	ros_client.poll(now_ms)
	motion_controller.tick(now_ms)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion or event is InputEventJoypadButton:
		gamepad_manager.handle_input_event(event)
		# 阻止物理手柄方向键/按键误触发 Godot GUI 焦点导航或点击按钮
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_handle_input_lost("应用进入后台/锁屏", true)
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_handle_input_lost("失去输入焦点", false)
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_handle_foreground_restored()
		NOTIFICATION_WM_CLOSE_REQUEST:
			_handle_input_lost("应用退出", true)
			if ros_client != null:
				ros_client.disconnect_manual()


# ============================================================================
# 提供给 UI 的非运动配置入口与只读状态查询
# ============================================================================

func get_saved_config() -> AppModels.ConnectionConfig:
	return _saved_config.duplicate_config()


func get_display_connection_status() -> AppModels.DisplayConnectionStatus:
	return ros_client.get_display_status()


func get_logs() -> PackedStringArray:
	return _logs


func save_connection_config(host: String, port_text: String, silent_log: bool = false) -> Dictionary:
	var validated := _parse_and_validate_config(host, port_text)
	if not validated["ok"]:
		_append_log("连接配置校验失败（IP='%s', Port='%s'）：%s" % [host, port_text, str(validated.get("message", ""))])
		return validated
	var cfg: AppModels.ConnectionConfig = validated["config"]
	var err := settings_store.save_connection_config(cfg)
	if err != OK:
		var msg := "保存配置失败（错误码 %d）" % err
		_append_log(msg)
		return {"ok": false, "message": msg}
	_saved_config = cfg.duplicate_config()
	if not silent_log:
		_append_log("已保存连接配置：%s（未发起连接）" % cfg.build_ws_url())
	connection_state_changed.emit()
	return {"ok": true, "message": "配置已保存：%s" % cfg.build_ws_url(), "config": cfg}


func connect_with_config(host: String, port_text: String) -> Dictionary:
	var saved := save_connection_config(host, port_text, true)
	if not saved["ok"]:
		return saved
	var cfg: AppModels.ConnectionConfig = saved["config"]
	_append_log("已保存配置并手动连接：%s" % cfg.build_ws_url())
	var err := ros_client.connect_to(cfg)
	if err != OK:
		return {"ok": false, "message": ros_client.get_last_reason()}
	return {"ok": true, "message": "正在连接 %s..." % cfg.build_ws_url()}


func disconnect_manual() -> void:
	ros_client.disconnect_manual()


func get_computed_twist_preview() -> AppModels.TwistCommand:
	return motion_controller.compute_twist_from_snapshot(gamepad_manager.get_snapshot())


func add_fleet_vehicle() -> int:
	return fleet_module.add_vehicle()


func delete_fleet_vehicle(vehicle_id: int) -> Dictionary:
	return fleet_module.delete_vehicle(vehicle_id)


func toggle_fleet_selection(vehicle_id: int) -> void:
	fleet_module.toggle_select(vehicle_id)


func confirm_fleet_formation() -> Dictionary:
	return fleet_module.confirm_formation()


func toggle_fleet_control_mode() -> FleetModule.ControlMode:
	return fleet_module.toggle_control_mode()


func get_active_cmd_vel_topic() -> String:
	if ros_client != null:
		return ros_client.get_cmd_vel_topic()
	if fleet_module != null:
		return fleet_module.get_active_cmd_vel_topic()
	return AppDefaults.TOPIC_CMD_VEL


# ============================================================================
# 内部生命周期与信号桥接
# ============================================================================

func _exit_tree() -> void:
	if ros_client != null:
		ros_client.disconnect_manual()
	fleet_module = null
	motion_controller = null
	gamepad_manager = null
	parameter_module = null
	ros_client = null
	settings_store = null


func _connect_signals() -> void:
	ros_client.state_changed.connect(_on_ros_state_changed)
	ros_client.status_updated.connect(_on_ros_status_updated)
	ros_client.transport_connected.connect(_on_ros_transport_connected)
	ros_client.transport_disconnected.connect(_on_ros_transport_disconnected)
	ros_client.log_emitted.connect(_append_log)

	fleet_module.fleet_changed.connect(_on_fleet_changed)
	fleet_module.cmd_vel_topic_changed.connect(_on_cmd_vel_topic_changed)
	fleet_module.log_emitted.connect(_append_log)

	gamepad_manager.snapshot_changed.connect(_on_gamepad_snapshot_changed)
	gamepad_manager.gamepad_connected.connect(_on_gamepad_connected)
	gamepad_manager.active_gamepad_disconnected.connect(_on_gamepad_disconnected)
	gamepad_manager.menu_toggle_requested.connect(_on_menu_toggle_requested)

	motion_controller.motion_state_changed.connect(_on_motion_state_changed)
	motion_controller.log_emitted.connect(_append_log)


func _on_ros_state_changed() -> void:
	connection_state_changed.emit()


func _on_ros_status_updated(obs: AppModels.StatusObservation) -> void:
	status_observation_updated.emit(obs)


func _on_ros_transport_connected(gen: int) -> void:
	# 新连接保持未使能；自动下发当前车队编队并预留参数读取入口
	if fleet_module != null:
		fleet_module.on_ros_connected(gen)
	if parameter_module != null:
		parameter_module.on_ros_connected(gen)


func _on_ros_transport_disconnected(_gen: int, reason: String) -> void:
	if motion_controller != null:
		motion_controller.on_ros_disconnected(reason)
	if fleet_module != null:
		fleet_module.on_ros_disconnected()


func _on_fleet_changed() -> void:
	fleet_state_changed.emit()


func _on_cmd_vel_topic_changed(_old_topic: String, new_topic: String, reason: String) -> void:
	# 切换速度话题前，若当前处于使能状态则先向旧话题发送全零停车并关闭使能，防止旧目标残留运动
	if motion_controller != null and motion_controller.is_enabled():
		motion_controller.disable_and_stop(reason)
	if ros_client != null:
		ros_client.set_cmd_vel_topic(new_topic)


func _on_gamepad_snapshot_changed(snap: AppModels.GamepadSnapshot) -> void:
	gamepad_snapshot_updated.emit(snap)


func _on_gamepad_connected(id: int, d_name: String) -> void:
	_append_log("手柄已接入：[%d] %s（默认未使能，需按 MENU 开启）" % [id, d_name])


func _on_gamepad_disconnected(_id: int, d_name: String) -> void:
	_append_log("手柄已断开：%s" % d_name)
	if motion_controller != null:
		motion_controller.on_gamepad_disconnected(d_name)


func _on_menu_toggle_requested() -> void:
	if motion_controller != null:
		motion_controller.on_menu_toggle_requested()


func _on_motion_state_changed(st: AppModels.MotionState) -> void:
	motion_state_updated.emit(st)


func _on_input_joy_connection_changed(device: int, connected: bool) -> void:
	gamepad_manager.on_joy_connection_changed(device, connected)


func _handle_input_lost(reason: String, is_paused: bool) -> void:
	if is_paused:
		_apply_platform_display_rules(false)

	var was_foreground := _foreground_active
	_foreground_active = false
	if gamepad_manager != null:
		gamepad_manager.set_capture_enabled(false)
	if motion_controller != null:
		motion_controller.set_foreground_active(false)
		# 首次失去前台/焦点，或仍处于使能状态时，立即关闭使能并发布全零 Twist 停车
		# 按方案 2 保留已建立的 WebSocket 与状态订阅，不主动断连
		if was_foreground or motion_controller.is_enabled():
			motion_controller.disable_and_stop(reason)


func _handle_foreground_restored() -> void:
	_apply_platform_display_rules(true)
	if _foreground_active:
		return
	_foreground_active = true
	if gamepad_manager != null:
		gamepad_manager.set_capture_enabled(true)
	if motion_controller != null:
		motion_controller.set_foreground_active(true)
	# 返回前台不自动重连、不自动恢复使能、不复用离开前快照
	_append_log("返回前台：保持手柄未使能，需重新按 MENU 开启；不自动重连")
	connection_state_changed.emit()


func _apply_platform_display_rules(keep_on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if DisplayServer.has_method("screen_set_keep_on"):
		DisplayServer.call("screen_set_keep_on", keep_on)
	elif DisplayServer.has_method("screen_set_keep_screen_on"):
		DisplayServer.call("screen_set_keep_screen_on", keep_on)
	if keep_on and OS.has_feature("android"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)


func _parse_and_validate_config(host: String, port_text: String) -> Dictionary:
	# 兼容手机中文输入法误输入的句号“。”与全角空格
	var clean_host := host.strip_edges().replace("。", ".").replace("．", ".")
	var clean_port := port_text.strip_edges()
	if clean_port.is_empty() or not clean_port.is_valid_int():
		return {"ok": false, "message": "端口号必须为 1～65535 的整数"}
	var port := int(clean_port)
	var cfg := AppModels.ConnectionConfig.new(clean_host, port)
	if not cfg.is_valid():
		return {"ok": false, "message": cfg.validation_error()}
	return {"ok": true, "config": cfg}


func _append_log(message: String) -> void:
	var stamp := Time.get_time_string_from_system()
	_logs.append("[%s] %s" % [stamp, message])
	if _logs.size() > MAX_LOG_ENTRIES:
		_logs = _logs.slice(_logs.size() - MAX_LOG_ENTRIES, _logs.size())
	logs_updated.emit(_logs)
