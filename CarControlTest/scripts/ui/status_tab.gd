extends MarginContainer

## 页签 3：设备状态（完整展示 motion_interface/msg/PlcStatus 全部 20 个字段）
## 未收到时显示“—”，断连或心跳超时保留最后一帧并明确标记过期，不误解码状态位与故障码

@onready var freshness_panel: PanelContainer = %FreshnessPanel
@onready var freshness_label: Label = %FreshnessLabel
@onready var freshness_detail_label: Label = %FreshnessDetailLabel

@onready var wheel_table_grid: GridContainer = %WheelTableGrid
@onready var slip_avg_value: Label = %SlipAvgValue

@onready var body_vx_value: Label = %BodyVxValue
@onready var body_vy_value: Label = %BodyVyValue
@onready var body_wz_value: Label = %BodyWzValue
@onready var odo_x_value: Label = %OdoXValue
@onready var odo_y_value: Label = %OdoYValue
@onready var odo_theta_value: Label = %OdoThetaValue

@onready var bus_voltage_value: Label = %BusVoltageValue
@onready var bus_current_value: Label = %BusCurrentValue
@onready var soc_value: Label = %SocValue
@onready var soc_bar: ProgressBar = %SocBar

@onready var status_word_value: Label = %StatusWordValue
@onready var error_code_value: Label = %ErrorCodeValue
@onready var plc_counter_value: Label = %PlcCounterValue

@onready var din_grid: GridContainer = %DinGrid
@onready var ain_grid: GridContainer = %AinGrid

const EMPTY_PLACEHOLDER := "—"

var _wheel_cells: Array = [] # [row][col] -> Label
var _din_panels: Array[PanelContainer] = []
var _din_labels: Array[Label] = []
var _ain_labels: Array[Label] = []
var _last_obs: AppModels.StatusObservation = AppModels.StatusObservation.new()
var _age_refresh_accum: float = 0.0


func _ready() -> void:
	_build_wheel_table()
	_build_din_grid()
	_build_ain_grid()

	AppController.status_observation_updated.connect(_on_status_updated)
	AppController.connection_state_changed.connect(_refresh_banner)

	if AppController.ros_client != null:
		_on_status_updated(AppController.ros_client.get_status_observation())
	else:
		_render_empty()


func _process(delta: float) -> void:
	if not visible:
		return
	_age_refresh_accum += delta
	if _age_refresh_accum >= 0.25:
		_age_refresh_accum = 0.0
		_refresh_banner()


func _build_wheel_table() -> void:
	for child in wheel_table_grid.get_children():
		child.queue_free()
	_wheel_cells.clear()

	wheel_table_grid.columns = 6
	var headers := ["车轮", "距离 (m)", "速度 (m/s)", "电流 (A)", "转矩 (N·m)", "滑移率"]
	for h in headers:
		var lbl := Label.new()
		lbl.text = h
		lbl.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if h == "车轮" else HORIZONTAL_ALIGNMENT_RIGHT
		wheel_table_grid.add_child(lbl)

	for row_idx in range(4):
		var row_labels: Array[Label] = []
		var name_lbl := Label.new()
		name_lbl.text = "%s [%d]" % [AppDefaults.WHEEL_NAMES[row_idx], row_idx]
		name_lbl.add_theme_color_override("font_color", ThemePalette.ACCENT)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wheel_table_grid.add_child(name_lbl)

		for _col in range(5):
			var val_lbl := Label.new()
			val_lbl.text = EMPTY_PLACEHOLDER
			val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			val_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wheel_table_grid.add_child(val_lbl)
			row_labels.append(val_lbl)
		_wheel_cells.append(row_labels)


func _build_din_grid() -> void:
	for child in din_grid.get_children():
		child.queue_free()
	_din_panels.clear()
	_din_labels.clear()

	din_grid.columns = 8
	for i in range(16):
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 6))
		var lbl := Label.new()
		lbl.text = "DI%02d: —" % i
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 13)
		panel.add_child(lbl)
		din_grid.add_child(panel)
		_din_panels.append(panel)
		_din_labels.append(lbl)


func _build_ain_grid() -> void:
	for child in ain_grid.get_children():
		child.queue_free()
	_ain_labels.clear()

	ain_grid.columns = 4
	for i in range(8):
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(Color("#121923"), ThemePalette.BORDER_SUBTLE, 6))
		var hbox := HBoxContainer.new()
		var k := Label.new()
		k.text = "ain[%d]" % i
		k.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)
		k.add_theme_font_size_override("font_size", 13)
		var v := Label.new()
		v.text = EMPTY_PLACEHOLDER
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.add_theme_font_size_override("font_size", 14)
		hbox.add_child(k)
		hbox.add_child(v)
		panel.add_child(hbox)
		ain_grid.add_child(panel)
		_ain_labels.append(v)


func _on_status_updated(obs: AppModels.StatusObservation) -> void:
	_last_obs = obs
	_refresh_banner()
	if obs == null or not obs.has_data or obs.status == null:
		_render_empty()
		return
	_render_status(obs.status)


func _refresh_banner() -> void:
	var disp := AppController.get_display_connection_status() if AppController.ros_client != null else AppModels.DisplayConnectionStatus.DISCONNECTED
	var obs := _last_obs

	if obs == null or not obs.has_data:
		freshness_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 8))
		freshness_label.text = "未收到设备状态数据"
		freshness_label.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)
		freshness_detail_label.text = "连接状态：%s  |  等待 %s（不显示伪造零值）" % [
			AppModels.display_status_label(disp),
			AppDefaults.TOPIC_CAR_STATUS,
		]
		return

	var age_ms := maxi(0, Time.get_ticks_msec() - obs.received_mono_ms) if obs.received_mono_ms >= 0 else 0
	var age_sec := age_ms / 1000.0

	if obs.is_stale or disp == AppModels.DisplayConnectionStatus.STATUS_TIMEOUT or disp == AppModels.DisplayConnectionStatus.DISCONNECTED or disp == AppModels.DisplayConnectionStatus.ERROR:
		var is_disc := (disp == AppModels.DisplayConnectionStatus.DISCONNECTED or disp == AppModels.DisplayConnectionStatus.ERROR)
		var border_col := ThemePalette.DANGER if is_disc else ThemePalette.WARNING
		var bg_col := ThemePalette.DANGER_BG if is_disc else ThemePalette.WARNING_BG
		freshness_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(bg_col, border_col, 8))
		freshness_label.text = "连接已断开 — 以下为已过期最后一帧" if is_disc else "状态数据已过期 — 保留最后一帧"
		freshness_label.add_theme_color_override("font_color", border_col)
		freshness_detail_label.text = "最后接收：%s（距今 %.1f s） |  当前连接：%s" % [
			obs.received_wall_time,
			age_sec,
			AppModels.display_status_label(disp),
		]
	else:
		freshness_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS, 8))
		freshness_label.text = "设备状态实时在线"
		freshness_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
		freshness_detail_label.text = "最近更新：%s（距今 %.2f s） |  Topic: %s" % [
			obs.received_wall_time,
			age_sec,
			AppDefaults.TOPIC_CAR_STATUS,
		]


func _render_empty() -> void:
	for row in _wheel_cells:
		for cell in row:
			cell.text = EMPTY_PLACEHOLDER
	slip_avg_value.text = EMPTY_PLACEHOLDER

	body_vx_value.text = EMPTY_PLACEHOLDER
	body_vy_value.text = EMPTY_PLACEHOLDER
	body_wz_value.text = EMPTY_PLACEHOLDER
	odo_x_value.text = EMPTY_PLACEHOLDER
	odo_y_value.text = EMPTY_PLACEHOLDER
	odo_theta_value.text = EMPTY_PLACEHOLDER

	bus_voltage_value.text = EMPTY_PLACEHOLDER
	bus_current_value.text = EMPTY_PLACEHOLDER
	soc_value.text = EMPTY_PLACEHOLDER
	soc_bar.value = 0.0

	status_word_value.text = EMPTY_PLACEHOLDER
	error_code_value.text = EMPTY_PLACEHOLDER
	plc_counter_value.text = EMPTY_PLACEHOLDER

	for i in range(16):
		_din_labels[i].text = "DI%02d: —" % i
		_din_labels[i].add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
		_din_panels[i].add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 6))

	for i in range(8):
		_ain_labels[i].text = EMPTY_PLACEHOLDER


func _render_status(s: AppModels.PlcStatus) -> void:
	for i in range(4):
		var row: Array = _wheel_cells[i]
		row[0].text = "%.3f" % s.wheel_dist[i]
		row[1].text = "%.3f" % s.wheel_vel[i]
		row[2].text = "%.2f" % s.wheel_cur[i]
		row[3].text = "%.2f" % s.wheel_torque[i]
		row[4].text = "%.4f" % s.slip_ratio[i]

	slip_avg_value.text = "%.4f" % s.slip_ratio_avg

	body_vx_value.text = "%.3f m/s" % s.body_vx
	body_vy_value.text = "%.3f m/s" % s.body_vy
	body_wz_value.text = "%.3f rad/s" % s.body_wz
	odo_x_value.text = "%.3f m" % s.odo_x
	odo_y_value.text = "%.3f m" % s.odo_y
	odo_theta_value.text = "%.3f rad" % s.odo_theta

	bus_voltage_value.text = "%.2f V" % s.bus_voltage
	bus_current_value.text = "%.2f A" % s.bus_current
	soc_value.text = "%.1f %%" % s.soc
	soc_bar.value = clampf(s.soc, 0.0, 100.0)

	# 按文档要求：显示无符号整数原值并附十六进制，不猜测位定义或错误说明
	status_word_value.text = "%d  (0x%04X)" % [s.status_word, s.status_word]
	error_code_value.text = "%d  (0x%08X)" % [s.error_code, s.error_code]
	plc_counter_value.text = "%d" % s.plc_counter

	for i in range(16):
		var on := s.din[i]
		_din_labels[i].text = "DI%02d: %s" % [i, "1" if on else "0"]
		if on:
			_din_labels[i].add_theme_color_override("font_color", ThemePalette.SUCCESS)
			_din_panels[i].add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS, 6))
		else:
			_din_labels[i].add_theme_color_override("font_color", ThemePalette.TEXT_MUTED)
			_din_panels[i].add_theme_stylebox_override("panel", ThemePalette.make_pill_style(Color("#121923"), ThemePalette.BORDER_SUBTLE, 6))

	for i in range(8):
		_ain_labels[i].text = "%.4f" % s.ain[i]
