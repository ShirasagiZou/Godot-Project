extends MarginContainer

## 页签 2：车队管理（n 台车辆增删、点击多选、单一编队直接替换及 ROS 参数下发状态展示）
## 严格属于非运动配置/管理界面，不提供任何车辆运动触发入口

@onready var formation_value_label: Label = %FormationValueLabel
@onready var sync_badge_panel: PanelContainer = %SyncBadgePanel
@onready var sync_badge_label: Label = %SyncBadgeLabel
@onready var sync_detail_label: Label = %SyncDetailLabel
@onready var service_hint_label: Label = %ServiceHintLabel
@onready var mode_toggle_btn: Button = %ModeToggleBtn
@onready var add_vehicle_btn: Button = %AddVehicleBtn
@onready var form_group_btn: Button = %FormGroupBtn
@onready var vehicle_grid: GridContainer = %VehicleGrid


func _ready() -> void:
	mode_toggle_btn.pressed.connect(_on_mode_toggle_pressed)
	add_vehicle_btn.pressed.connect(_on_add_vehicle_pressed)
	form_group_btn.pressed.connect(_on_form_group_pressed)

	AppController.fleet_state_changed.connect(_refresh_view)
	AppController.connection_state_changed.connect(_refresh_sync_only)

	_refresh_view()


func _refresh_sync_only() -> void:
	if AppController.fleet_module != null:
		_refresh_sync_badge(AppController.fleet_module)


func _on_mode_toggle_pressed() -> void:
	AppController.toggle_fleet_control_mode()


func _on_add_vehicle_pressed() -> void:
	AppController.add_fleet_vehicle()


func _on_form_group_pressed() -> void:
	AppController.confirm_fleet_formation()


func _refresh_view() -> void:
	var fleet := AppController.fleet_module
	if fleet == null:
		return

	var vehicle_ids := fleet.get_vehicle_ids()
	var selected_ids := fleet.get_selected_ids()

	formation_value_label.text = "%s（共 %d 台）" % [
		fleet.get_formation_display_text(),
		fleet.get_formation_ids().size(),
	]

	var active_topic := fleet.get_active_cmd_vel_topic()
	service_hint_label.text = "当前模式：%s  |  速度话题：%s  |  编队参数：%s" % [
		fleet.get_control_mode_label(),
		active_topic,
		AppDefaults.PARAM_GROUP_CAR_NAMES,
	]

	if fleet.is_single_mode():
		mode_toggle_btn.text = "当前：单车模式（点此切编队）"
		mode_toggle_btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.WARNING_BG, ThemePalette.WARNING, 8))
		mode_toggle_btn.add_theme_color_override("font_color", ThemePalette.WARNING)
	else:
		mode_toggle_btn.text = "当前：编队模式（点此切单车）"
		mode_toggle_btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.ACCENT_BG, ThemePalette.ACCENT, 8))
		mode_toggle_btn.add_theme_color_override("font_color", ThemePalette.ACCENT)

	_refresh_sync_badge(fleet)

	var sel_count := selected_ids.size()
	form_group_btn.disabled = (sel_count == 0)
	if sel_count > 0:
		form_group_btn.text = "编队（已选 %d 台）" % sel_count
		form_group_btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.ACCENT_BG, ThemePalette.ACCENT, 8))
		form_group_btn.add_theme_color_override("font_color", Color.WHITE)
	else:
		form_group_btn.text = "编队（请先选车）"
		form_group_btn.remove_theme_stylebox_override("normal")
		form_group_btn.remove_theme_color_override("font_color")

	_rebuild_vehicle_cards(fleet, vehicle_ids)


func _refresh_sync_badge(fleet: FleetModule) -> void:
	sync_detail_label.text = fleet.get_sync_message()
	match fleet.get_sync_state():
		FleetModule.SyncState.SYNCED:
			sync_badge_label.text = "已生效"
			sync_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS, 12))
			sync_badge_label.add_theme_color_override("font_color", ThemePalette.SUCCESS)
		FleetModule.SyncState.SENDING:
			sync_badge_label.text = "下发中..."
			sync_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.WARNING_BG, ThemePalette.WARNING, 12))
			sync_badge_label.add_theme_color_override("font_color", ThemePalette.WARNING)
		FleetModule.SyncState.FAILED_OFFLINE:
			sync_badge_label.text = "待连接下发"
			sync_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.WARNING_BG, ThemePalette.WARNING, 12))
			sync_badge_label.add_theme_color_override("font_color", ThemePalette.WARNING)
		FleetModule.SyncState.FAILED_ROS:
			sync_badge_label.text = "下发失败"
			sync_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.DANGER_BG, ThemePalette.DANGER, 12))
			sync_badge_label.add_theme_color_override("font_color", ThemePalette.DANGER)
		_:
			sync_badge_label.text = "未下发"
			sync_badge_panel.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(ThemePalette.NEUTRAL_BG, ThemePalette.BORDER_SUBTLE, 12))
			sync_badge_label.add_theme_color_override("font_color", ThemePalette.TEXT_SECONDARY)


func _rebuild_vehicle_cards(fleet: FleetModule, vehicle_ids: Array[int]) -> void:
	for child in vehicle_grid.get_children():
		child.queue_free()

	for vid in vehicle_ids:
		var card := _create_vehicle_card(fleet, vid)
		vehicle_grid.add_child(card)


func _create_vehicle_card(fleet: FleetModule, vid: int) -> PanelContainer:
	var in_formation := fleet.is_in_formation(vid)
	var selected := fleet.is_selected(vid)
	var del_check := fleet.can_delete_vehicle(vid)
	var can_delete := bool(del_check.get("ok", false))

	var card := PanelContainer.new()
	card.name = "VehicleCard_%d" % vid
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 148)

	var bg := ThemePalette.BG_CARD
	var border := ThemePalette.BORDER_SUBTLE
	var border_w := 1
	if selected:
		bg = Color(0.11, 0.21, 0.30, 1.0)
		border = ThemePalette.ACCENT
		border_w = 2
	elif in_formation:
		bg = Color(0.09, 0.16, 0.15, 1.0)
		border = ThemePalette.SUCCESS
		border_w = 2

	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = bg
	card_sb.border_color = border
	card_sb.set_border_width_all(border_w)
	card_sb.set_corner_radius_all(10)
	card_sb.content_margin_left = 12.0
	card_sb.content_margin_right = 12.0
	card_sb.content_margin_top = 10.0
	card_sb.content_margin_bottom = 10.0
	card.add_theme_stylebox_override("panel", card_sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	# 顶部：车名 + 删除按钮
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)

	var select_header_btn := Button.new()
	select_header_btn.name = "SelectBtn_%d" % vid
	select_header_btn.flat = true
	select_header_btn.focus_mode = Control.FOCUS_NONE
	select_header_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	select_header_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	select_header_btn.text = "%s  (%s)" % [FleetModule.display_name_for(vid), FleetModule.ros_name_for(vid)]
	select_header_btn.add_theme_font_size_override("font_size", 18)
	select_header_btn.add_theme_color_override("font_color", Color.WHITE if selected else ThemePalette.TEXT_PRIMARY)
	select_header_btn.pressed.connect(func() -> void:
		AppController.toggle_fleet_selection(vid)
	)
	top_row.add_child(select_header_btn)

	var del_btn := Button.new()
	del_btn.name = "DeleteBtn_%d" % vid
	del_btn.focus_mode = Control.FOCUS_NONE
	del_btn.custom_minimum_size = Vector2(64, 30)
	del_btn.disabled = not can_delete
	if vid == 1:
		del_btn.text = "默认"
		del_btn.tooltip_text = "默认车辆 车1 不可删除"
	elif in_formation:
		del_btn.text = "编队中"
		del_btn.tooltip_text = "编队中的车辆不允许删除"
	else:
		del_btn.text = "删除"
		del_btn.add_theme_stylebox_override("normal", ThemePalette.make_pill_style(ThemePalette.DANGER_BG, ThemePalette.DANGER, 6))
		del_btn.add_theme_color_override("font_color", ThemePalette.DANGER)
	del_btn.pressed.connect(func() -> void:
		AppController.delete_fleet_vehicle(vid)
	)
	top_row.add_child(del_btn)

	# 中部可点击主体区域：状态标签 + 预留遥测占位
	var body_btn := Button.new()
	body_btn.flat = true
	body_btn.focus_mode = Control.FOCUS_NONE
	body_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_btn.pressed.connect(func() -> void:
		AppController.toggle_fleet_selection(vid)
	)
	vbox.add_child(body_btn)

	var body_vbox := VBoxContainer.new()
	body_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	body_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_vbox.add_theme_constant_override("separation", 6)
	body_btn.add_child(body_vbox)

	var badge_row := HFlowContainer.new()
	badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_row.add_theme_constant_override("h_separation", 6)
	badge_row.add_theme_constant_override("v_separation", 4)
	body_vbox.add_child(badge_row)

	if in_formation:
		badge_row.add_child(_make_badge("当前编队", ThemePalette.SUCCESS_BG, ThemePalette.SUCCESS))
	else:
		badge_row.add_child(_make_badge("未编队", ThemePalette.NEUTRAL_BG, ThemePalette.TEXT_MUTED))

	if fleet.is_single_mode() and vid == fleet.get_first_formation_vehicle_id():
		badge_row.add_child(_make_badge("单车速度目标", ThemePalette.WARNING_BG, ThemePalette.WARNING))

	if selected:
		badge_row.add_child(_make_badge("已选中", ThemePalette.ACCENT_BG, ThemePalette.ACCENT))

	if vid == 1:
		badge_row.add_child(_make_badge("不可删除", ThemePalette.NEUTRAL_BG, ThemePalette.TEXT_SECONDARY))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_vbox.add_child(spacer)

	var footer := Label.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.text = "点击卡片%s  |  单车遥测：待接入" % ("取消选中" if selected else "选中")
	footer.add_theme_font_size_override("font_size", 12)
	footer.add_theme_color_override("font_color", ThemePalette.ACCENT if selected else ThemePalette.TEXT_MUTED)
	body_vbox.add_child(footer)

	return card


func _make_badge(text: String, bg: Color, fg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", ThemePalette.make_pill_style(bg, fg, 10))
	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", fg)
	p.add_child(lbl)
	return p
