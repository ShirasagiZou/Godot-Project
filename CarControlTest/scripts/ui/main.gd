extends Control

## 主界面壳体：顶部状态栏 + 右侧滑入式安卓风格导航抽屉（通讯配置 / 车队管理 / 设备参数 / 设备状态 / 手柄测试）
## 抽屉开关与页签切换仅控制界面展示，不触发任何连接、订阅或控制使能变更

const DRAWER_BASE_WIDTH := 280.0
const DRAWER_ANIM_DURATION := 0.22
const DRAWER_SCRIM_MAX_ALPHA := 0.55
const EDGE_SWIPE_ZONE_PX := 40.0
const DRAG_THRESHOLD_PX := 14.0

@onready var safe_margin: MarginContainer = %SafeMargin
@onready var current_page_label: Label = %CurrentPageLabel
@onready var drawer_open_btn: Button = %DrawerOpenBtn
@onready var drawer_close_btn: Button = %DrawerCloseBtn
@onready var drawer_layer: Control = %DrawerLayer
@onready var drawer_scrim: ColorRect = %DrawerScrim
@onready var drawer_panel: PanelContainer = %DrawerPanel
@onready var drawer_content_margin: MarginContainer = %DrawerContentMargin

@onready var tab_buttons: Array[Button] = [
	%TabConnectionBtn,
	%TabFleetBtn,
	%TabParamsBtn,
	%TabStatusBtn,
	%TabGamepadBtn,
]
@onready var tab_pages: Array[Control] = [
	%ConnectionTab,
	%FleetTab,
	%ParamsTab,
	%StatusTab,
	%GamepadTab,
]

@onready var ros_badge_panel: PanelContainer = %RosBadgePanel
@onready var ros_badge_label: Label = %RosBadgeLabel
@onready var gamepad_badge_panel: PanelContainer = %GamepadBadgePanel
@onready var gamepad_badge_label: Label = %GamepadBadgeLabel
@onready var enable_badge_panel: PanelContainer = %EnableBadgePanel
@onready var enable_badge_label: Label = %EnableBadgeLabel
@onready var control_mode_btn: Button = %ControlModeBtn

var _active_tab_index: int = 0
var _drawer_open: bool = false
var _drawer_progress: float = 0.0 # 0.0 = 完全收起，1.0 = 完全展开
var _drawer_width: float = DRAWER_BASE_WIDTH
var _drawer_tween: Tween = null

## 触摸右缘拖拽手势状态（带拖拽阈值，避免与点击抽屉按钮冲突）
var _drag_tracking: bool = false
var _dragging_drawer: bool = false
var _drag_touch_index: int = -1
var _drag_start_pos: Vector2 = Vector2.ZERO
var _drag_start_progress: float = 0.0
var _drag_last_dx: float = 0.0


func _ready() -> void:
	_setup_drawer_style()

	for i in range(tab_buttons.size()):
		var idx := i
		tab_buttons[i].pressed.connect(func() -> void:
			_select_tab(idx)
			close_drawer()
		)

	drawer_open_btn.pressed.connect(func() -> void:
		if _drawer_open:
			close_drawer()
		else:
			open_drawer()
	)
	drawer_close_btn.pressed.connect(close_drawer)
	drawer_scrim.gui_input.connect(_on_scrim_gui_input)
	control_mode_btn.pressed.connect(func() -> void:
		AppController.toggle_fleet_control_mode()
	)

	AppController.connection_state_changed.connect(_refresh_badges)
	AppController.fleet_state_changed.connect(_refresh_badges)
	AppController.gamepad_snapshot_updated.connect(func(_s: AppModels.GamepadSnapshot) -> void:
		_refresh_badges()
	)
	AppController.motion_state_updated.connect(func(_m: AppModels.MotionState) -> void:
		_refresh_badges()
	)

	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	_set_drawer_progress(0.0)
	drawer_layer.visible = false
	_select_tab(0)
	_refresh_badges()


func _notification(what: int) -> void:
	# 安卓返回键在抽屉展开时优先收起抽屉
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _drawer_open:
		close_drawer()


func _input(event: InputEvent) -> void:
	# 物理 Esc 键收起抽屉（桌面预览友好）
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE and _drawer_open:
		close_drawer()
		get_viewport().set_input_as_handled()
		return

	# 支持从屏幕右侧边缘向左滑出抽屉，以及展开时向右滑收起抽屉
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_try_begin_drawer_drag(t.position, t.index)
		elif t.index == _drag_touch_index:
			if _dragging_drawer:
				_finish_drawer_drag()
			else:
				_reset_drag_tracking()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _drag_tracking and d.index == _drag_touch_index:
			if not _dragging_drawer:
				var delta := d.position - _drag_start_pos
				# 仅在明显水平滑动超过阈值时进入拖拽态，不干扰正常点击
				if absf(delta.x) >= DRAG_THRESHOLD_PX and absf(delta.x) > absf(delta.y):
					# 收起态需向左滑，展开态需向右滑
					if (not _drawer_open and delta.x < 0.0) or (_drawer_open and delta.x > 0.0):
						_kill_drawer_tween()
						_dragging_drawer = true
						drawer_layer.visible = true
						_update_drawer_drag(d.position.x, d.relative.x)
						get_viewport().set_input_as_handled()
					else:
						_reset_drag_tracking()
			else:
				_update_drawer_drag(d.position.x, d.relative.x)
				get_viewport().set_input_as_handled()


func is_drawer_open() -> bool:
	return _drawer_open


func open_drawer(animate: bool = true) -> void:
	_drawer_open = true
	_reset_drag_tracking()
	_kill_drawer_tween()
	drawer_layer.visible = true

	if not animate or DisplayServer.get_name() == "headless":
		_set_drawer_progress(1.0)
		return

	_drawer_tween = create_tween()
	_drawer_tween.set_trans(Tween.TRANS_CUBIC)
	_drawer_tween.set_ease(Tween.EASE_OUT)
	_drawer_tween.tween_method(_set_drawer_progress, _drawer_progress, 1.0, DRAWER_ANIM_DURATION)


func close_drawer(animate: bool = true) -> void:
	_drawer_open = false
	_reset_drag_tracking()
	_kill_drawer_tween()

	if not animate or DisplayServer.get_name() == "headless":
		_set_drawer_progress(0.0)
		drawer_layer.visible = false
		return

	_drawer_tween = create_tween()
	_drawer_tween.set_trans(Tween.TRANS_CUBIC)
	_drawer_tween.set_ease(Tween.EASE_IN)
	_drawer_tween.tween_method(_set_drawer_progress, _drawer_progress, 0.0, DRAWER_ANIM_DURATION)
	_drawer_tween.tween_callback(func() -> void:
		if not _drawer_open and not _dragging_drawer:
			drawer_layer.visible = false
	)


func _setup_drawer_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = ThemePalette.BG_HEADER
	sb.border_color = ThemePalette.BORDER_SUBTLE
	sb.border_width_left = 2
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.corner_radius_top_left = 14
	sb.corner_radius_bottom_left = 14
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	drawer_panel.add_theme_stylebox_override("panel", sb)


func _set_drawer_progress(p: float) -> void:
	_drawer_progress = clampf(p, 0.0, 1.0)
	# anchor_left=1, anchor_right=1：收起时位于 [0, +w]（屏幕右外侧），展开时位于 [-w, 0]
	var x_left := (1.0 - _drawer_progress) * _drawer_width - _drawer_width
	drawer_panel.offset_left = x_left
	drawer_panel.offset_right = x_left + _drawer_width
	drawer_scrim.color = Color(0.0, 0.0, 0.0, DRAWER_SCRIM_MAX_ALPHA * _drawer_progress)


func _kill_drawer_tween() -> void:
	if _drawer_tween != null and _drawer_tween.is_running():
		_drawer_tween.kill()
	_drawer_tween = null


func _on_scrim_gui_input(event: InputEvent) -> void:
	if not _drawer_open or _dragging_drawer:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close_drawer()
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		close_drawer()
		accept_event()


func _try_begin_drawer_drag(pos: Vector2, touch_idx: int) -> void:
	var vp_w := get_viewport_rect().size.x
	if vp_w <= 0.0:
		return
	if not _drawer_open:
		# 仅在屏幕右侧边缘区域触发呼出拖拽
		if pos.x >= vp_w - EDGE_SWIPE_ZONE_PX:
			_drag_tracking = true
			_dragging_drawer = false
			_drag_touch_index = touch_idx
			_drag_start_pos = pos
			_drag_start_progress = _drawer_progress
			_drag_last_dx = 0.0
	else:
		# 抽屉已打开时，在抽屉区域内按下允许向右拖拽关闭
		if pos.x >= vp_w - _drawer_width:
			_drag_tracking = true
			_dragging_drawer = false
			_drag_touch_index = touch_idx
			_drag_start_pos = pos
			_drag_start_progress = _drawer_progress
			_drag_last_dx = 0.0


func _update_drawer_drag(current_x: float, rel_x: float) -> void:
	_drag_last_dx = rel_x
	# 向左划（current_x 减小）增大 progress，向右划减小 progress
	var delta_p := (_drag_start_pos.x - current_x) / maxf(_drawer_width, 1.0)
	_set_drawer_progress(_drag_start_progress + delta_p)


func _finish_drawer_drag() -> void:
	var last_dx := _drag_last_dx
	var progress := _drawer_progress
	_reset_drag_tracking()
	# 快速左划或展开超过 35% 则完全展开，否则收起
	var should_open := (last_dx < -8.0) or (last_dx <= 8.0 and progress >= 0.35)
	if should_open:
		open_drawer(true)
	else:
		close_drawer(true)


func _reset_drag_tracking() -> void:
	_drag_tracking = false
	_dragging_drawer = false
	_drag_touch_index = -1
	_drag_last_dx = 0.0


func _select_tab(index: int) -> void:
	if index < 0 or index >= tab_pages.size():
		return
	_active_tab_index = index
	current_page_label.text = tab_buttons[index].text
	for i in range(tab_pages.size()):
		var active := (i == index)
		tab_pages[i].visible = active
		var btn := tab_buttons[i]
		if active:
			btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.ACCENT_BG, ThemePalette.ACCENT, 8))
			btn.add_theme_color_override("font_color", Color.WHITE)
		else:
			btn.remove_theme_stylebox_override("normal")
			btn.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)


func _refresh_badges() -> void:
	# 1. ROS 连接状态徽章
	var disp := AppController.get_display_connection_status() if AppController.ros_client != null else AppModels.DisplayConnectionStatus.DISCONNECTED
	ros_badge_label.text = "ROS: " + AppModels.display_status_label(disp)
	match disp:
		AppModels.DisplayConnectionStatus.ONLINE:
			ros_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS, 14))
			ros_badge_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
		AppModels.DisplayConnectionStatus.CONNECTING, AppModels.DisplayConnectionStatus.WAITING_STATUS, AppModels.DisplayConnectionStatus.STATUS_TIMEOUT:
			ros_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.WARNING_BG, ThemePalette.WARNING, 14))
			ros_badge_label.add_theme_color_override("font_color", ThemePalette.WARNING)
		AppModels.DisplayConnectionStatus.ERROR:
			ros_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.DANGER_BG, ThemePalette.DANGER, 14))
			ros_badge_label.add_theme_color_override("font_color", ThemePalette.DANGER)
		_:
			ros_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 14))
			ros_badge_label.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)

	# 2. 手柄状态徽章
	var gp_connected := AppController.gamepad_manager != null and AppController.gamepad_manager.is_gamepad_connected()
	if gp_connected:
		gamepad_badge_label.text = "手柄: 已连接"
		gamepad_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.ACCENT_BG, ThemePalette.ACCENT, 14))
		gamepad_badge_label.add_theme_color_override("font_color", ThemePalette.ACCENT)
	else:
		gamepad_badge_label.text = "手柄: 未连接"
		gamepad_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 14))
		gamepad_badge_label.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)

	# 3. 持久控制使能状态徽章（与 MENU 瞬时物理按键独立）
	var enabled := AppController.motion_controller != null and AppController.motion_controller.is_enabled()
	if enabled:
		enable_badge_label.text = "控制: 已使能"
		enable_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS, 14))
		enable_badge_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
	else:
		enable_badge_label.text = "控制: 未使能"
		enable_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 14))
		enable_badge_label.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)

	# 4. 编队 / 单车模式切换按钮
	var fleet := AppController.fleet_module
	if fleet != null:
		var topic := fleet.get_active_cmd_vel_topic()
		if fleet.is_single_mode():
			control_mode_btn.text = "单车模式 (%s)" % topic
			control_mode_btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.WARNING_BG, ThemePalette.WARNING, 10))
			control_mode_btn.add_theme_color_override("font_color", ThemePalette.WARNING)
		else:
			control_mode_btn.text = "编队模式 (%s)" % topic
			control_mode_btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.ACCENT_BG, ThemePalette.ACCENT, 10))
			control_mode_btn.add_theme_color_override("font_color", ThemePalette.ACCENT)


func _apply_safe_area() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var base_pad := 10
	var left_pad := base_pad
	var right_pad := base_pad
	var top_pad := base_pad
	var bottom_pad := base_pad

	if OS.has_feature("android"):
		var win_size := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		var vp_size := get_viewport_rect().size
		if win_size.x > 0.0 and win_size.y > 0.0 and safe.size.x > 0 and safe.size.y > 0:
			var sx := vp_size.x / win_size.x
			var sy := vp_size.y / win_size.y
			left_pad = maxi(base_pad, int(ceil(safe.position.x * sx)))
			top_pad = maxi(base_pad, int(ceil(safe.position.y * sy)))
			right_pad = maxi(base_pad, int(ceil((win_size.x - (safe.position.x + safe.size.x)) * sx)))
			bottom_pad = maxi(base_pad, int(ceil((win_size.y - (safe.position.y + safe.size.y)) * sy)))

	safe_margin.add_theme_constant_override("margin_left", left_pad)
	safe_margin.add_theme_constant_override("margin_right", right_pad)
	safe_margin.add_theme_constant_override("margin_top", top_pad)
	safe_margin.add_theme_constant_override("margin_bottom", bottom_pad)

	# 抽屉面板避让右侧挖孔与上下安全区
	var extra_right := maxi(0, right_pad - base_pad)
	_drawer_width = DRAWER_BASE_WIDTH + float(extra_right)
	drawer_content_margin.add_theme_constant_override("margin_top", top_pad)
	drawer_content_margin.add_theme_constant_override("margin_bottom", bottom_pad)
	drawer_content_margin.add_theme_constant_override("margin_right", 6 + extra_right)
	_set_drawer_progress(_drawer_progress)
