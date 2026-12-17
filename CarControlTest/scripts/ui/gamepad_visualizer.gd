class_name GamepadVisualizer
extends Control

## 标准手柄矢量图示（仅用于物理输入展示，不提供任何触摸控制功能）
## 支持多键同时亮起、摇杆偏转与死区环、扳机行程、MENU 瞬时状态独立显示

var _snapshot: AppModels.GamepadSnapshot = AppModels.GamepadSnapshot.new()
var _deadzone: float = AppDefaults.DEFAULT_DEADZONE


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(560, 340)


func update_snapshot(snapshot: AppModels.GamepadSnapshot, deadzone: float = AppDefaults.DEFAULT_DEADZONE) -> void:
	_snapshot = snapshot if snapshot != null else AppModels.GamepadSnapshot.new()
	_deadzone = deadzone
	queue_redraw()


func _is_pressed(btn: int) -> bool:
	return _snapshot.connected and bool(_snapshot.buttons.get(btn, false))


func _draw() -> void:
	var rect := get_rect()
	var w := rect.size.x
	var h := rect.size.y
	if w < 10.0 or h < 10.0:
		return

	# 按 760x420 逻辑画布等比居中缩放
	var logical_w := 760.0
	var logical_h := 420.0
	var scale_f := minf((w - 24.0) / logical_w, (h - 24.0) / logical_h)
	var ox := (w - logical_w * scale_f) * 0.5
	var oy := (h - logical_h * scale_f) * 0.5

	var font := get_theme_default_font()
	var fsize := maxi(11, int(round(13.0 * scale_f)))
	var fsize_sm := maxi(10, int(round(11.0 * scale_f)))

	var p := func(lx: float, ly: float) -> Vector2:
		return Vector2(ox + lx * scale_f, oy + ly * scale_f)
	var r := func(lx: float, ly: float, lw: float, lh: float) -> Rect2:
		return Rect2(ox + lx * scale_f, oy + ly * scale_f, lw * scale_f, lh * scale_f)

	var connected := _snapshot.connected
	var body_bg := Color("#151D28") if connected else Color("#12171F")
	var body_border := Color("#33455C") if connected else Color("#232E3D")

	# 1. 扳机行程条（LT / RT，位于顶部左右两侧）
	_draw_trigger_bar(r.call(70, 12, 210, 32), "LT (无运动功能)", _snapshot.lt if connected else 0.0, false, font, fsize_sm)
	var rt_val := _snapshot.rt if connected else 0.0
	_draw_trigger_bar(r.call(480, 12, 210, 32), "RT 缩放 ×%.2f" % (rt_val * AppDefaults.TRIGGER_SCALE_MAX), rt_val, true, font, fsize_sm)

	# 2. 肩键（LB / RB）
	_draw_pill_button(r.call(86, 56, 178, 34), "LB", _is_pressed(JOY_BUTTON_LEFT_SHOULDER), font, fsize)
	_draw_pill_button(r.call(496, 56, 178, 34), "RB", _is_pressed(JOY_BUTTON_RIGHT_SHOULDER), font, fsize)

	# 3. 手柄主体轮廓（圆角矩形 + 左右握把视觉块）
	var body_rect: Rect2 = r.call(46, 98, 668, 286)
	var body_sb := StyleBoxFlat.new()
	body_sb.bg_color = body_bg
	body_sb.border_color = body_border
	body_sb.set_border_width_all(2)
	body_sb.set_corner_radius_all(int(round(36.0 * scale_f)))
	draw_style_box(body_sb, body_rect)

	# 4. 左摇杆（LS + L3）
	_draw_stick(
		p.call(176, 186),
		56.0 * scale_f,
		_snapshot.lx if connected else 0.0,
		_snapshot.ly if connected else 0.0,
		_is_pressed(JOY_BUTTON_LEFT_STICK),
		"LS (平移 X/Y)",
		font,
		fsize_sm
	)

	# 5. 十字方向键（D-Pad）
	_draw_dpad(p.call(266, 300), 26.0 * scale_f, font, fsize_sm)

	# 6. 中央功能键（BACK / HOME / MENU）
	_draw_round_or_pill(r.call(298, 170, 56, 28), "BACK", _is_pressed(JOY_BUTTON_BACK), font, fsize_sm)
	_draw_circle_button(p.call(380, 146), 19.0 * scale_f, "H", _is_pressed(JOY_BUTTON_GUIDE), font, fsize_sm, Color("#64748B"))
	_draw_round_or_pill(r.call(406, 170, 56, 28), "MENU", _is_pressed(JOY_BUTTON_START), font, fsize_sm, true)

	# 中央底部提示（强调 MENU 亮灭仅表示物理瞬时按键）
	var hint_pos: Vector2 = p.call(380, 224)
	_draw_centered_text(font, hint_pos, "MENU 仅显示物理按下", fsize_sm, ThemePalette.TEXT_MUTED)

	# 7. 面部按键（A / B / X / Y，Xbox/G8 SE 布局）
	var face_center: Vector2 = p.call(584, 186)
	var face_off := 42.0 * scale_f
	var face_r := 21.0 * scale_f
	_draw_circle_button(face_center + Vector2(0, -face_off), face_r, "Y", _is_pressed(JOY_BUTTON_Y), font, fsize, Color("#F59E0B"))
	_draw_circle_button(face_center + Vector2(0, face_off), face_r, "A", _is_pressed(JOY_BUTTON_A), font, fsize, Color("#22C55E"))
	_draw_circle_button(face_center + Vector2(-face_off, 0), face_r, "X", _is_pressed(JOY_BUTTON_X), font, fsize, Color("#38BDF8"))
	_draw_circle_button(face_center + Vector2(face_off, 0), face_r, "B", _is_pressed(JOY_BUTTON_B), font, fsize, Color("#EF4444"))

	# 8. 右摇杆（RS + R3）
	_draw_stick(
		p.call(494, 300),
		52.0 * scale_f,
		_snapshot.rx if connected else 0.0,
		_snapshot.ry if connected else 0.0,
		_is_pressed(JOY_BUTTON_RIGHT_STICK),
		"RS (X旋转 / Y无效)",
		font,
		fsize_sm
	)

	# 9. 未连接遮罩提示
	if not connected:
		var badge_rect: Rect2 = r.call(245, 245, 270, 54)
		var badge_sb := ThemePalette.make_pill_style(Color(0.08, 0.11, 0.15, 0.94), ThemePalette.WARNING, 12)
		draw_style_box(badge_sb, badge_rect)
		_draw_centered_text(font, badge_rect.get_center(), "手柄未连接 — 请接入 Type-C 手柄", fsize, ThemePalette.WARNING)


func _draw_trigger_bar(rect: Rect2, label: String, value: float, is_active_motion: bool, font: Font, fsize: int) -> void:
	var v := clampf(value, 0.0, 1.0)
	var bg_sb := ThemePalette.make_pill_style(Color("#121923"), Color("#2D3B4E"), 8)
	draw_style_box(bg_sb, rect)

	if v > 0.001:
		var fill_rect := Rect2(rect.position + Vector2(2, 2), Vector2((rect.size.x - 4.0) * v, rect.size.y - 4.0))
		var fill_color := ThemePalette.ACCENT if is_active_motion else Color("#64748B")
		var fill_sb := StyleBoxFlat.new()
		fill_sb.bg_color = fill_color
		fill_sb.set_corner_radius_all(6)
		draw_style_box(fill_sb, fill_rect)

	var text_col := Color.WHITE if v > 0.35 else ThemePalette.TEXT_SECONDARY
	_draw_centered_text(font, rect.get_center(), "%s  [%.2f]" % [label, v], fsize, text_col)


func _draw_pill_button(rect: Rect2, label: String, pressed: bool, font: Font, fsize: int) -> void:
	var bg := ThemePalette.ACCENT if pressed else Color("#1A2432")
	var border := Color("#7DD3FC") if pressed else Color("#33455C")
	var sb := ThemePalette.make_pill_style(bg, border, 10)
	draw_style_box(sb, rect)
	var text_col := Color("#081018") if pressed else ThemePalette.TEXT_PRIMARY
	_draw_centered_text(font, rect.get_center(), label, fsize, text_col)


func _draw_round_or_pill(rect: Rect2, label: String, pressed: bool, font: Font, fsize: int, highlight_menu: bool = false) -> void:
	var bg := ThemePalette.ACCENT if pressed else Color("#1A2432")
	var border := Color("#7DD3FC") if pressed else (Color("#3B82F6") if highlight_menu else Color("#33455C"))
	var sb := ThemePalette.make_pill_style(bg, border, 12)
	draw_style_box(sb, rect)
	var text_col := Color("#081018") if pressed else ThemePalette.TEXT_PRIMARY
	_draw_centered_text(font, rect.get_center(), label, fsize, text_col)


func _draw_circle_button(center: Vector2, radius: float, label: String, pressed: bool, font: Font, fsize: int, accent: Color) -> void:
	if pressed:
		draw_circle(center, radius + 4.0, Color(accent.r, accent.g, accent.b, 0.28))
		draw_circle(center, radius, accent)
		draw_arc(center, radius, 0.0, TAU, 32, Color.WHITE, 2.0, true)
		_draw_centered_text(font, center, label, fsize, Color("#081018"))
	else:
		draw_circle(center, radius, Color("#1A2432"))
		draw_arc(center, radius, 0.0, TAU, 32, accent.darkened(0.25), 2.0, true)
		_draw_centered_text(font, center, label, fsize, accent.lightened(0.15))


func _draw_stick(center: Vector2, radius: float, ax: float, ay: float, clicked: bool, title: String, font: Font, fsize: int) -> void:
	# 外圈底座
	draw_circle(center, radius, Color("#101720"))
	draw_arc(center, radius, 0.0, TAU, 48, ThemePalette.ACCENT if clicked else Color("#33455C"), 2.5 if clicked else 1.8, true)

	# 十字准线
	draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color(1, 1, 1, 0.08), 1.0)
	draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color(1, 1, 1, 0.08), 1.0)

	# 死区环（默认 0.05，最小可视 5 px）
	var dz_r := maxf(radius * _deadzone, 5.0)
	draw_arc(center, dz_r, 0.0, TAU, 24, Color(0.96, 0.62, 0.04, 0.45), 1.2, true)

	# 摇杆偏转点
	var vec := Vector2(clampf(ax, -1.0, 1.0), clampf(ay, -1.0, 1.0))
	if vec.length() > 1.0:
		vec = vec.normalized()
	var dot_pos := center + vec * (radius - 10.0)
	var active := (absf(ax) > 0.001 or absf(ay) > 0.001 or clicked)

	if active:
		draw_line(center, dot_pos, ThemePalette.ACCENT, 2.5, true)
	draw_circle(dot_pos, 11.0, ThemePalette.ACCENT if active else Color("#475569"))
	draw_arc(dot_pos, 11.0, 0.0, TAU, 24, Color.WHITE if clicked else Color("#94A3B8"), 1.6, true)

	# 标题与数值
	_draw_centered_text(font, center + Vector2(0, radius + 16.0), "%s  (%.2f, %.2f)" % [title, ax, ay], fsize, ThemePalette.TEXT_SECONDARY)


func _draw_dpad(center: Vector2, arm: float, font: Font, fsize: int) -> void:
	var thick := arm * 0.92
	var dirs := [
		{"btn": JOY_BUTTON_DPAD_UP, "rect": Rect2(center.x - thick * 0.5, center.y - arm * 1.55, thick, arm), "txt": "▲"},
		{"btn": JOY_BUTTON_DPAD_DOWN, "rect": Rect2(center.x - thick * 0.5, center.y + arm * 0.55, thick, arm), "txt": "▼"},
		{"btn": JOY_BUTTON_DPAD_LEFT, "rect": Rect2(center.x - arm * 1.55, center.y - thick * 0.5, arm, thick), "txt": "◀"},
		{"btn": JOY_BUTTON_DPAD_RIGHT, "rect": Rect2(center.x + arm * 0.55, center.y - thick * 0.5, arm, thick), "txt": "▶"},
	]
	draw_rect(Rect2(center.x - thick * 0.5, center.y - thick * 0.5, thick, thick), Color("#1A2432"))
	for d in dirs:
		var pressed := _is_pressed(d["btn"])
		var sb := ThemePalette.make_pill_style(
			ThemePalette.ACCENT if pressed else Color("#1A2432"),
			Color("#7DD3FC") if pressed else Color("#33455C"),
			5
		)
		draw_style_box(sb, d["rect"])
		_draw_centered_text(font, d["rect"].get_center(), d["txt"], fsize, Color("#081018") if pressed else ThemePalette.TEXT_SECONDARY)


func _draw_centered_text(font: Font, center: Vector2, text: String, font_size: int, color: Color) -> void:
	if font == null or text.is_empty():
		return
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	var baseline := Vector2(center.x - sz.x * 0.5, center.y + sz.y * 0.30)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
