extends MarginContainer

## 页签 1：通讯配置（IPv4 + Port 保存、手动连接/重连、主动断开与通信状态诊断）

@onready var host_input: LineEdit = %HostInput
@onready var port_input: LineEdit = %PortInput
@onready var url_preview_label: Label = %UrlPreviewLabel
@onready var feedback_label: Label = %FeedbackLabel
@onready var save_button: Button = %SaveButton
@onready var connect_button: Button = %ConnectButton
@onready var disconnect_button: Button = %DisconnectButton

@onready var status_value_label: Label = %StatusValueLabel
@onready var heartbeat_value_label: Label = %HeartbeatValueLabel
@onready var generation_value_label: Label = %GenerationValueLabel
@onready var reason_value_label: Label = %ReasonValueLabel
@onready var stop_status_value_label: Label = %StopStatusValueLabel
@onready var topics_value_label: Label = %TopicsValueLabel
@onready var timeouts_value_label: Label = %TimeoutsValueLabel
@onready var log_text: RichTextLabel = %LogText


func _ready() -> void:
	host_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_URL
	port_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER

	var saved := AppController.get_saved_config()
	host_input.text = saved.host
	port_input.text = str(saved.port)
	_update_url_preview()

	host_input.text_changed.connect(func(_t: String) -> void:
		_update_url_preview()
	)
	port_input.text_changed.connect(func(_t: String) -> void:
		_update_url_preview()
	)

	save_button.pressed.connect(_on_save_pressed)
	connect_button.pressed.connect(_on_connect_pressed)
	disconnect_button.pressed.connect(_on_disconnect_pressed)

	AppController.connection_state_changed.connect(_refresh_view)
	AppController.fleet_state_changed.connect(_refresh_topics)
	AppController.motion_state_updated.connect(func(_s: AppModels.MotionState) -> void:
		_refresh_stop_status()
	)
	AppController.logs_updated.connect(_refresh_logs)

	_refresh_topics()
	timeouts_value_label.text = "连接超时 %.1f s  |  首包等待 %.1f s  |  心跳超时 %.1f s  |  不自动重连" % [
		AppDefaults.CONNECT_TIMEOUT_MS / 1000.0,
		AppDefaults.FIRST_STATUS_TIMEOUT_MS / 1000.0,
		AppDefaults.HEARTBEAT_TIMEOUT_MS / 1000.0,
	]

	_refresh_view()
	_refresh_stop_status()
	_refresh_logs(AppController.get_logs())


func _update_url_preview() -> void:
	var h := host_input.text.strip_edges()
	var p := port_input.text.strip_edges()
	url_preview_label.text = "目标地址：ws://%s:%s" % [h, p]


func _commit_text_inputs() -> void:
	# 强制触发 Android 软键盘（IME）提交组合中的输入文本并收起键盘
	if host_input.has_focus():
		host_input.release_focus()
	if port_input.has_focus():
		port_input.release_focus()
	if DisplayServer.get_name() != "headless" and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_hide()


func _on_save_pressed() -> void:
	_commit_text_inputs()
	var res := AppController.save_connection_config(host_input.text, port_input.text)
	if bool(res.get("ok", false)) and res.has("config"):
		var cfg: AppModels.ConnectionConfig = res["config"]
		host_input.text = cfg.host
		port_input.text = str(cfg.port)
		_update_url_preview()
	_show_feedback(str(res.get("message", "")), bool(res.get("ok", false)))


func _on_connect_pressed() -> void:
	_commit_text_inputs()
	var res := AppController.connect_with_config(host_input.text, port_input.text)
	if bool(res.get("ok", false)) and res.has("config"):
		var cfg: AppModels.ConnectionConfig = res["config"]
		host_input.text = cfg.host
		port_input.text = str(cfg.port)
		_update_url_preview()
	_show_feedback(str(res.get("message", "")), bool(res.get("ok", false)))


func _on_disconnect_pressed() -> void:
	AppController.disconnect_manual()
	_show_feedback("已主动断开连接", true)


func _show_feedback(msg: String, ok: bool) -> void:
	feedback_label.text = msg
	feedback_label.add_theme_color_override("font_color", ThemePalette.SUCCESS if ok else ThemePalette.DANGER)


func _refresh_topics() -> void:
	var cmd_topic := AppController.get_active_cmd_vel_topic()
	topics_value_label.text = "发布 %s (%s)  |  订阅 %s (%s)" % [
		cmd_topic,
		AppDefaults.TYPE_TWIST,
		AppDefaults.TOPIC_CAR_STATUS,
		AppDefaults.TYPE_PLC_STATUS,
	]


func _refresh_view() -> void:
	var ros := AppController.ros_client
	if ros == null:
		return

	var disp := ros.get_display_status()
	status_value_label.text = AppModels.display_status_label(disp)
	status_value_label.add_theme_color_override("font_color", _color_for_status(disp))

	match ros.get_heartbeat_state():
		AppModels.HeartbeatState.NONE:
			heartbeat_value_label.text = "未激活"
		AppModels.HeartbeatState.WAITING_FIRST:
			heartbeat_value_label.text = "等待首条 /car_status..."
		AppModels.HeartbeatState.ALIVE:
			heartbeat_value_label.text = "正常（10 Hz 期望）"
		AppModels.HeartbeatState.TIMEOUT:
			heartbeat_value_label.text = "超时（保留连接）"

	generation_value_label.text = "#%d  (%s)" % [ros.get_generation(), ros.get_config().build_ws_url()]
	reason_value_label.text = ros.get_last_reason()

	var tr := ros.get_transport_state()
	var is_active := (tr == AppModels.TransportState.CONNECTED or tr == AppModels.TransportState.CONNECTING)
	connect_button.text = "重新连接" if is_active else "连接"
	disconnect_button.disabled = not is_active


func _refresh_stop_status() -> void:
	if AppController.motion_controller == null:
		return
	var st := AppController.motion_controller.get_state()
	stop_status_value_label.text = st.stop_detail


func _refresh_logs(entries: PackedStringArray) -> void:
	var text := ""
	for i in range(entries.size() - 1, -1, -1):
		text += entries[i] + "\n"
	log_text.text = text
	log_text.scroll_to_line(0)


func _color_for_status(disp: AppModels.DisplayConnectionStatus) -> Color:
	match disp:
		AppModels.DisplayConnectionStatus.ONLINE:
			return ThemePalette.SUCCESS
		AppModels.DisplayConnectionStatus.CONNECTING, AppModels.DisplayConnectionStatus.WAITING_STATUS, AppModels.DisplayConnectionStatus.STATUS_TIMEOUT:
			return ThemePalette.WARNING
		AppModels.DisplayConnectionStatus.ERROR:
			return ThemePalette.DANGER
		_:
			return ThemePalette.TEXT_SECONDARY
