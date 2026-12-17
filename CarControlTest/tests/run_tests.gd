extends SceneTree

## 自动化无头验证测试套件（通过 Godot 4.7 --headless --script res://tests/run_tests.gd 运行）
## 覆盖：配置持久化、20字段 PlcStatus 严格校验、rosbridge 协议与心跳、连接代次隔离、
## 手柄死区/映射/多键/MENU防重、10 Hz 周期发送、掉线/后台/失焦立即停车、四页签主场景加载

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


class MockTransport extends RosTransport:
	var connected_url: String = ""
	var state: ReadyState = ReadyState.CLOSED
	var sent_texts: Array[String] = []
	var incoming_queue: Array[String] = []
	var poll_count: int = 0
	var close_called: bool = false
	var close_code_val: int = 1000
	var close_reason_val: String = ""
	var fail_connect_err: Error = OK

	func connect_url(url: String) -> Error:
		connected_url = url
		if fail_connect_err != OK:
			state = ReadyState.CLOSED
			return fail_connect_err
		state = ReadyState.CONNECTING
		return OK

	func close(code: int = 1000, reason: String = "") -> void:
		close_called = true
		close_code_val = code
		close_reason_val = reason
		state = ReadyState.CLOSED

	func poll() -> void:
		poll_count += 1

	func get_ready_state() -> ReadyState:
		return state

	func send_text(text: String) -> Error:
		if state != ReadyState.OPEN:
			return ERR_CONNECTION_ERROR
		sent_texts.append(text)
		return OK

	func pop_incoming_texts() -> Array[String]:
		var out := incoming_queue.duplicate()
		incoming_queue.clear()
		return out

	func get_close_code() -> int:
		return close_code_val

	func get_close_reason() -> String:
		return close_reason_val

	func simulate_open() -> void:
		state = ReadyState.OPEN

	func simulate_remote_close(code: int = 1006, reason: String = "remote_closed") -> void:
		close_code_val = code
		close_reason_val = reason
		state = ReadyState.CLOSED

	func push_incoming_dict(d: Dictionary) -> void:
		incoming_queue.append(JSON.stringify(d))

	func pop_sent_dicts() -> Array[Dictionary]:
		var out: Array[Dictionary] = []
		for t in sent_texts:
			out.append(RosBridgeProtocol.decode_message(t))
		sent_texts.clear()
		return out


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== CarControlTest Godot 4.7 Automated Verification ===")

	_run("test_settings_store_and_validation", _test_settings_store_and_validation)
	_run("test_plc_status_20_fields_strict_parsing", _test_plc_status_20_fields_strict_parsing)
	_run("test_ros_connect_timeout_and_no_retry", _test_ros_connect_timeout_and_no_retry)
	_run("test_ros_heartbeat_lifecycle_and_generation_isolation", _test_ros_heartbeat_lifecycle_and_generation_isolation)
	_run("test_gamepad_mapping_deadzone_multikey_and_menu_debounce", _test_gamepad_mapping_deadzone_multikey_and_menu_debounce)
	_run("test_motion_10hz_and_immediate_stop_on_disable_disconnect_background", _test_motion_10hz_and_immediate_stop_on_disable_disconnect_background)
	_run("test_ros_disconnect_disables_motion_without_false_stop", _test_ros_disconnect_disables_motion_without_false_stop)
	_run("test_fleet_management_rules_persistence_and_ros_param_dispatch", _test_fleet_management_rules_persistence_and_ros_param_dispatch)
	_run("test_formation_single_mode_topic_switching_and_safe_stop", _test_formation_single_mode_topic_switching_and_safe_stop)
	_run("test_main_scene_loads_and_tabs_order", _test_main_scene_loads_and_tabs_order)
	_run("test_status_tab_rendering_empty_live_and_stale", _test_status_tab_rendering_empty_live_and_stale)

	print("=== Result: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
	return true


func _run(name: String, fn: Callable) -> void:
	var before_fail := _failed
	fn.call()
	if _failed == before_fail:
		_passed += 1
		print("[PASS] %s" % name)
	else:
		print("[FAIL] %s" % name)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failed += 1
		printerr("  ASSERT FAILED: %s" % msg)


func _assert_approx(a: float, b: float, eps: float, msg: String) -> void:
	if absf(a - b) > eps:
		_failed += 1
		printerr("  ASSERT APPROX FAILED: %s (got %.6f, expected %.6f)" % [msg, a, b])


func _make_valid_plc_dict(plc_counter: int = 42) -> Dictionary:
	return {
		"wheel_dist": [1.1, 2.2, 3.3, 4.4],
		"wheel_vel": [0.5, 0.6, 0.7, 0.8],
		"wheel_cur": [1.0, 1.5, 2.0, 2.5],
		"wheel_torque": [10.0, 11.0, 12.0, 13.0],
		"slip_ratio": [0.01, 0.02, 0.03, 0.04],
		"slip_ratio_avg": 0.025,
		"body_vx": 0.45,
		"body_vy": -0.15,
		"body_wz": 0.25,
		"odo_x": 12.34,
		"odo_y": -5.67,
		"odo_theta": 1.57,
		"bus_voltage": 48.6,
		"bus_current": 12.3,
		"soc": 86.5,
		"status_word": 65535,
		"error_code": 4294967295,
		"plc_counter": plc_counter,
		"din": [true, false, true, false, false, false, false, false, false, false, false, false, false, false, false, true],
		"ain": [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8],
	}


func _test_settings_store_and_validation() -> void:
	var tmp_path := "user://test_car_control_settings.cfg"
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))

	var store := SettingsStore.new(tmp_path)
	var def := store.load_connection_config()
	_assert(def.host == "192.168.1.100" and def.port == 9090, "Default config should be 192.168.1.100:9090")

	var custom := AppModels.ConnectionConfig.new("10.0.0.25", 9095)
	_assert(custom.is_valid(), "10.0.0.25:9095 should be valid")
	_assert(store.save_connection_config(custom) == OK, "Save valid config should return OK")

	var reloaded := store.load_connection_config()
	_assert(reloaded.host == "10.0.0.25" and reloaded.port == 9095, "Reloaded config should match saved values")

	_assert(not AppModels.ConnectionConfig.new("999.1.1.1", 9090).is_valid(), "Octet > 255 must be rejected")
	_assert(not AppModels.ConnectionConfig.new("01.2.3.4", 9090).is_valid(), "Leading zero octet must be rejected")
	_assert(not AppModels.ConnectionConfig.new("192.168.1.1", 0).is_valid(), "Port 0 must be rejected")
	_assert(not AppModels.ConnectionConfig.new("192.168.1.1", 70000).is_valid(), "Port > 65535 must be rejected")

	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))


func _test_plc_status_20_fields_strict_parsing() -> void:
	var valid_dict := _make_valid_plc_dict(100)
	var parsed := AppModels.PlcStatus.from_ros_dict(valid_dict)
	_assert(parsed != null, "Valid 20-field PlcStatus must parse")
	if parsed != null:
		_assert_approx(parsed.wheel_dist[0], 1.1, 1e-5, "LF wheel_dist[0]")
		_assert_approx(parsed.wheel_dist[3], 4.4, 1e-5, "RR wheel_dist[3]")
		_assert_approx(parsed.soc, 86.5, 1e-4, "soc")
		_assert(parsed.status_word == 65535, "uint16 max status_word")
		_assert(parsed.error_code == 4294967295, "uint32 max error_code")
		_assert(parsed.plc_counter == 100, "plc_counter")
		_assert(parsed.din.size() == 16 and parsed.din[0] == true and parsed.din[15] == true, "din[16]")
		_assert(parsed.ain.size() == 8 and absf(parsed.ain[7] - 0.8) < 1e-5, "ain[8]")

	# 缺少字段、数组长度不对、越界整数都必须返回 null
	var missing := _make_valid_plc_dict()
	missing.erase("bus_voltage")
	_assert(AppModels.PlcStatus.from_ros_dict(missing) == null, "Missing field must be rejected")

	var bad_din := _make_valid_plc_dict()
	bad_din["din"] = [true, false]
	_assert(AppModels.PlcStatus.from_ros_dict(bad_din) == null, "din length != 16 must be rejected")

	var bad_uint := _make_valid_plc_dict()
	bad_uint["status_word"] = 70000
	_assert(AppModels.PlcStatus.from_ros_dict(bad_uint) == null, "status_word > 65535 must be rejected")

	var frac_uint := _make_valid_plc_dict()
	frac_uint["plc_counter"] = 12.5
	_assert(AppModels.PlcStatus.from_ros_dict(frac_uint) == null, "Fractional plc_counter must be rejected")


func _test_ros_connect_timeout_and_no_retry() -> void:
	var created: Array[MockTransport] = []
	var client := RosClient.new(func() -> RosTransport:
		var t := MockTransport.new()
		created.append(t)
		return t
	, true)

	var cfg := AppModels.ConnectionConfig.new("192.168.1.100", 9090)
	_assert(client.connect_to(cfg, 1000) == OK, "connect_to should start connecting")
	_assert(created.size() == 1, "Exactly one transport created")
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.CONNECTING, "Status should be CONNECTING")

	client.poll(5999)
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.CONNECTING, "Still connecting before 5000 ms")

	client.poll(6000)
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.ERROR, "Should timeout at 5000 ms")

	# 持续 poll 不会自动重试
	client.poll(20000)
	_assert(created.size() == 1, "Must NEVER auto-retry after connect timeout")


func _test_ros_heartbeat_lifecycle_and_generation_isolation() -> void:
	var transports: Array[MockTransport] = []
	var client := RosClient.new(func() -> RosTransport:
		var t := MockTransport.new()
		transports.append(t)
		return t
	, true)

	var cfg := AppModels.ConnectionConfig.new("192.168.1.100", 9090)
	client.connect_to(cfg, 1000)
	var t1: MockTransport = transports[0]
	t1.simulate_open()
	client.poll(1100)

	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.WAITING_STATUS, "Opened -> WAITING_STATUS")
	var sent := t1.pop_sent_dicts()
	_assert(sent.size() >= 2, "Should send subscribe /car_status and advertise /cmd_vel")
	_assert(sent[0].get("op") == "subscribe" and sent[0].get("topic") == "/car_status", "First op subscribes /car_status")
	_assert(sent[1].get("op") == "advertise" and sent[1].get("topic") == "/cmd_vel", "Second op advertises /cmd_vel")

	# 无关话题或无效载荷不得刷新心跳
	t1.push_incoming_dict({"op": "publish", "topic": "/other_topic", "msg": _make_valid_plc_dict(1)})
	t1.push_incoming_dict({"op": "publish", "topic": "/car_status", "msg": {"broken": true}})
	client.poll(2500)
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.WAITING_STATUS, "Unrelated/invalid packets must not make status online")

	# 首包超时 2000 ms (1100 + 2000 = 3100) -> STATUS_TIMEOUT，保留 WebSocket
	client.poll(3100)
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.STATUS_TIMEOUT, "First status timeout -> STATUS_TIMEOUT")
	_assert(client.is_transport_connected(), "Heartbeat timeout must keep WebSocket open")

	# 收到有效 car_status 后恢复 ONLINE
	t1.push_incoming_dict({"op": "publish", "topic": "/car_status", "msg": _make_valid_plc_dict(77)})
	client.poll(3200)
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.ONLINE, "Valid car_status recovers ONLINE")
	_assert(client.get_status_observation().has_data and not client.get_status_observation().is_stale, "Observation fresh")

	# 内容与 plc_counter 完全相同也必须刷新心跳
	t1.push_incoming_dict({"op": "publish", "topic": "/car_status", "msg": _make_valid_plc_dict(77)})
	client.poll(4000) # 距上次 800 ms < 1000 ms，刷新至 4000
	client.poll(4800) # 距 4000 仅 800 ms，应仍在线（若未刷新则 4800-3200=1600 早已超时）
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.ONLINE, "Identical payload with unchanged plc_counter must refresh heartbeat")

	# 超过 1000 ms 未收到有效消息 -> STATUS_TIMEOUT，保留最后一帧并标记过期
	client.poll(5000)
	_assert(client.get_display_status() == AppModels.DisplayConnectionStatus.STATUS_TIMEOUT, "Subsequent heartbeat timeout at 1000 ms")
	_assert(client.get_status_observation().has_data and client.get_status_observation().is_stale, "Timeout retains last frame marked stale")
	_assert(client.is_transport_connected(), "Timeout does not close WebSocket or reconnect")

	# 修改端点重新连接：清除旧状态，新代次隔离旧连接
	var cfg2 := AppModels.ConnectionConfig.new("192.168.1.200", 9091)
	client.connect_to(cfg2, 5100)
	_assert(t1.close_called, "Old transport closed on reconnect")
	_assert(not client.get_status_observation().has_data, "New connection clears old status observation")
	_assert(client.get_generation() == 2, "Generation incremented to 2")

	# 模拟旧传输收到晚到包不会被处理（新传输尚未打开）
	t1.push_incoming_dict({"op": "publish", "topic": "/car_status", "msg": _make_valid_plc_dict(999)})
	client.poll(5200)
	_assert(not client.get_status_observation().has_data, "Stale generation packets must not pollute new session")


func _test_gamepad_mapping_deadzone_multikey_and_menu_debounce() -> void:
	var gp := GamepadManager.new()
	var menu_count := [0]
	gp.menu_toggle_requested.connect(func() -> void:
		menu_count[0] += 1
	)

	gp.on_joy_connection_changed(0, true, "GameSir G8 SE")
	_assert(gp.is_gamepad_connected(), "Gamepad connected")

	# 死区校验：默认 0.05
	gp.handle_axis_event(0, JOY_AXIS_LEFT_X, 0.049)
	_assert_approx(gp.get_snapshot().lx, 0.0, 1e-6, "Below deadzone 0.05 -> 0")

	# ROS 坐标系转换校验：
	# 左摇杆：右推 lx>0 -> -y，左推 lx<0 -> +y，上推 ly<0 -> +x，下推 ly>0 -> -x
	# 右摇杆：右推 rx>0 -> -angular.z（顺时针/右转），左推 rx<0 -> +angular.z（逆时针/左转）
	gp.handle_axis_event(0, JOY_AXIS_LEFT_X, 0.6) # 向右 0.6 -> ros linear.y = -3.0
	gp.handle_axis_event(0, JOY_AXIS_LEFT_Y, -0.8) # 向上 0.8 -> ros linear.x = +4.0
	gp.handle_axis_event(0, JOY_AXIS_RIGHT_X, 0.2) # 向右 0.2 -> ros angular.z = -1.0
	gp.handle_axis_event(0, JOY_AXIS_RIGHT_Y, 0.95) # 无运动功能
	gp.handle_axis_event(0, JOY_AXIS_TRIGGER_LEFT, 1.0) # 无运动功能
	gp.handle_axis_event(0, JOY_AXIS_TRIGGER_RIGHT, 0.5) # s = 5.0

	var mc := MotionController.new(null, gp)
	var twist := mc.compute_twist_from_snapshot(gp.get_snapshot())
	_assert_approx(twist.linear_x, 4.0, 1e-5, "Up (ly=-0.8) -> linear.x = 5 * 0.8 = +4.0")
	_assert_approx(twist.linear_y, -3.0, 1e-5, "Right (lx=+0.6) -> linear.y = 5 * -0.6 = -3.0")
	_assert_approx(twist.linear_z, 0.0, 1e-6, "linear.z = 0")
	_assert_approx(twist.angular_x, 0.0, 1e-6, "angular.x = 0")
	_assert_approx(twist.angular_y, 0.0, 1e-6, "angular.y = 0")
	_assert_approx(twist.angular_z, -1.0, 1e-5, "Right stick right (rx=+0.2) -> angular.z = -1.0 (CW)")

	# 左推与下推方向校验（含右摇杆向左 -> 逆时针左转 +z）
	gp.handle_axis_event(0, JOY_AXIS_LEFT_X, -0.4) # 向左 -> linear.y = +2.0
	gp.handle_axis_event(0, JOY_AXIS_LEFT_Y, 0.5) # 向下 -> linear.x = -2.5
	gp.handle_axis_event(0, JOY_AXIS_RIGHT_X, -0.6) # 向左 -> angular.z = +3.0 (CCW)
	var twist_ld := mc.compute_twist_from_snapshot(gp.get_snapshot())
	_assert_approx(twist_ld.linear_x, -2.5, 1e-5, "Down (ly=+0.5) -> linear.x = -2.5")
	_assert_approx(twist_ld.linear_y, 2.0, 1e-5, "Left (lx=-0.4) -> linear.y = +2.0")
	_assert_approx(twist_ld.angular_z, 3.0, 1e-5, "Right stick left (rx=-0.6) -> angular.z = +3.0 (CCW)")

	# 右扳机归零 -> 全零
	gp.handle_axis_event(0, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	var zero_twist := mc.compute_twist_from_snapshot(gp.get_snapshot())
	_assert(zero_twist.is_all_zero(), "Right trigger 0 -> all components 0")

	# 多键同时按下与单独松开
	gp.handle_button_event(0, JOY_BUTTON_A, true, false)
	gp.handle_button_event(0, JOY_BUTTON_X, true, false)
	_assert(gp.get_snapshot().buttons.get(JOY_BUTTON_A, false) and gp.get_snapshot().buttons.get(JOY_BUTTON_X, false), "Multi-key pressed simultaneously")
	gp.handle_button_event(0, JOY_BUTTON_A, false, false)
	_assert(not gp.get_snapshot().buttons.has(JOY_BUTTON_A) and gp.get_snapshot().buttons.get(JOY_BUTTON_X, false), "Releasing A keeps X pressed")

	# MENU 长按重复不得重复触发
	gp.handle_button_event(0, JOY_BUTTON_START, true, false)
	gp.handle_button_event(0, JOY_BUTTON_START, true, true)
	gp.handle_button_event(0, JOY_BUTTON_START, true, false) # 未松开前的重复 press
	_assert(menu_count[0] == 1, "MENU press held/echo must trigger exactly once")
	gp.handle_button_event(0, JOY_BUTTON_START, false, false)
	gp.handle_button_event(0, JOY_BUTTON_START, true, false)
	_assert(menu_count[0] == 2, "Second distinct MENU press triggers again")


func _test_motion_10hz_and_immediate_stop_on_disable_disconnect_background() -> void:
	var t := MockTransport.new()
	var ros := RosClient.new(func() -> RosTransport:
		return t
	, true)
	var gp := GamepadManager.new()
	var mc := MotionController.new(ros, gp)

	# 连接 ROS 与手柄
	ros.connect_to(AppModels.ConnectionConfig.new("192.168.1.100", 9090), 100)
	t.simulate_open()
	ros.poll(150)
	t.pop_sent_dicts() # 清空 subscribe/advertise

	# 无手柄时按 MENU 不能使能且不挂起
	mc.on_menu_toggle_requested(160)
	_assert(not mc.is_enabled(), "Cannot enable without gamepad")

	# 接入手柄后仍保持未使能
	gp.on_joy_connection_changed(0, true, "GameSir G8 SE")
	_assert(not mc.is_enabled(), "Attaching gamepad must not auto-enable")

	# 设置输入并按 MENU 开启使能（左摇杆向上 ly=-0.5，右扳机 0.4 -> s=4.0 -> linear.x=+2.0）
	gp.handle_axis_event(0, JOY_AXIS_LEFT_Y, -0.5)
	gp.handle_axis_event(0, JOY_AXIS_TRIGGER_RIGHT, 0.4) # s = 4.0 -> linear.x = +2.0
	mc.on_menu_toggle_requested(200)
	_assert(mc.is_enabled(), "MENU enables motion when foreground+gamepad+ROS ready")

	# 10 Hz 发送调度验证：200ms 立即发送第1帧，250ms 不发，300ms 发送第2帧
	mc.tick(200)
	var p1 := t.pop_sent_dicts()
	_assert(p1.size() == 1 and absf(float(p1[0]["msg"]["linear"]["x"]) - 2.0) < 1e-5, "First 10 Hz frame sent at t=200")

	gp.handle_axis_event(0, JOY_AXIS_LEFT_Y, -0.25) # 中间更新为 +1.0，但未到 300ms
	mc.tick(250)
	_assert(t.pop_sent_dicts().is_empty(), "No extra frame between 100 ms ticks")

	gp.handle_axis_event(0, JOY_AXIS_LEFT_Y, -0.75) # 覆盖为最新值 +3.0
	mc.tick(300)
	var p2 := t.pop_sent_dicts()
	_assert(p2.size() == 1 and absf(float(p2[0]["msg"]["linear"]["x"]) - 3.0) < 1e-5, "Second 10 Hz frame uses latest value 3.0 without backlog")

	# 两个周期之间按 MENU 关闭使能 -> 立即发送全零 Twist，不等待 400ms
	mc.on_menu_toggle_requested(330)
	_assert(not mc.is_enabled(), "Second MENU disables motion")
	var stop_pkts := t.pop_sent_dicts()
	_assert(stop_pkts.size() == 1, "Stop Twist sent immediately without waiting next 100 ms tick")
	_assert(
		float(stop_pkts[0]["msg"]["linear"]["x"]) == 0.0 and float(stop_pkts[0]["msg"]["angular"]["z"]) == 0.0,
		"Stop Twist must be all zeros"
	)
	_assert(mc.get_state().stop_status == AppModels.StopRequestStatus.SENT, "Stop status SENT")

	# 后续 tick 不再发送任何运动指令
	mc.tick(500)
	_assert(t.pop_sent_dicts().is_empty(), "No motion frames after disable")

	# 再次使能后测试切后台/失焦停车（保留 WebSocket）
	mc.on_menu_toggle_requested(600)
	mc.tick(600)
	t.pop_sent_dicts()
	gp.set_capture_enabled(false)
	mc.set_foreground_active(false)
	mc.disable_and_stop("应用进入后台/锁屏", 640)
	_assert(not mc.is_enabled(), "Background disables motion")
	_assert(gp.get_snapshot().lx == 0.0 and gp.get_snapshot().rt == 0.0, "Background clears cached gamepad input")
	var bg_stop := t.pop_sent_dicts()
	_assert(bg_stop.size() == 1 and float(bg_stop[0]["msg"]["linear"]["x"]) == 0.0, "Background immediately sends all-zero Twist")
	_assert(ros.is_transport_connected(), "Scheme 2 keeps WebSocket open on background")

	# 返回前台不自动使能、不复用旧输入
	gp.set_capture_enabled(true)
	mc.set_foreground_active(true)
	_assert(not mc.is_enabled(), "Return to foreground stays disabled until MENU pressed")

	# 重新使能后测试手柄掉线立即停车
	mc.on_menu_toggle_requested(800)
	gp.handle_axis_event(0, JOY_AXIS_LEFT_X, 1.0)
	gp.handle_axis_event(0, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	mc.tick(800)
	t.pop_sent_dicts()

	gp.on_joy_connection_changed(0, false)
	mc.on_gamepad_disconnected("GameSir G8 SE", 830)
	_assert(not gp.is_gamepad_connected() and not mc.is_enabled(), "Gamepad disconnect disables motion")
	var disc_stop := t.pop_sent_dicts()
	_assert(disc_stop.size() == 1 and float(disc_stop[0]["msg"]["linear"]["x"]) == 0.0, "Gamepad disconnect immediately sends all-zero Twist")


func _test_ros_disconnect_disables_motion_without_false_stop() -> void:
	var t := MockTransport.new()
	var ros := RosClient.new(func() -> RosTransport:
		return t
	, true)
	var gp := GamepadManager.new()
	var mc := MotionController.new(ros, gp)

	ros.connect_to(AppModels.ConnectionConfig.new("192.168.1.100", 9090), 100)
	t.simulate_open()
	ros.poll(120)
	gp.on_joy_connection_changed(0, true, "GameSir G8 SE")
	mc.on_menu_toggle_requested(150)
	_assert(mc.is_enabled(), "Enabled before ROS drop")

	# ROS 意外断开
	t.simulate_remote_close(1006, "network_lost")
	ros.poll(200)
	mc.on_ros_disconnected("network_lost", 200)

	_assert(not mc.is_enabled(), "ROS disconnect disables motion")
	_assert(mc.get_state().stop_status == AppModels.StopRequestStatus.FAILED_NO_CONNECTION, "Must NOT falsely report stop completed when disconnected")
	_assert(ros.get_display_status() == AppModels.DisplayConnectionStatus.DISCONNECTED, "ROS stays disconnected without auto-reconnect")


func _test_fleet_management_rules_persistence_and_ros_param_dispatch() -> void:
	var tmp_path := "user://test_car_control_fleet.cfg"
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))

	var store := SettingsStore.new(tmp_path)
	var transports: Array[MockTransport] = []
	var ros := RosClient.new(func() -> RosTransport:
		var t := MockTransport.new()
		transports.append(t)
		return t
	, true)
	var fleet := FleetModule.new(ros, store)
	var on_conn := func(gen: int) -> void:
		fleet.on_ros_connected(gen)
	var on_disc := func(_gen: int, _reason: String) -> void:
		fleet.on_ros_disconnected()
	ros.transport_connected.connect(on_conn)
	ros.transport_disconnected.connect(on_disc)

	# 1. 默认态：仅 车1，且默认编队即为 ["car1"]，车1 不可删
	_assert(fleet.get_vehicle_ids() == [1], "Default vehicle list must contain [1]")
	_assert(fleet.get_formation_ros_names() == ["car1"], "Default formation must be ['car1']")
	_assert(not bool(fleet.delete_vehicle(1).get("ok", false)), "Vehicle 1 must NEVER be deletable")

	# 2. 自动编号与补最小空号
	_assert(fleet.add_vehicle() == 2, "Second vehicle gets id 2")
	_assert(fleet.add_vehicle() == 3, "Third vehicle gets id 3")
	_assert(fleet.get_vehicle_ids() == [1, 2, 3], "Vehicles sorted [1, 2, 3]")
	_assert(bool(fleet.delete_vehicle(2).get("ok", false)), "Unformed vehicle 2 can be deleted")
	_assert(fleet.add_vehicle() == 2, "Adding after deleting 2 must reuse smallest gap 2")
	_assert(fleet.add_vehicle() == 4, "Next vehicle gets id 4")

	# 3. 多选与直接替换编队；编队中的车不可删除
	_assert(not bool(fleet.confirm_formation().get("ok", false)), "Confirm formation requires >=1 selected")
	fleet.toggle_select(1)
	fleet.toggle_select(2)
	fleet.toggle_select(3)
	var off_res := fleet.confirm_formation()
	_assert(bool(off_res.get("ok", false)) and not bool(off_res.get("dispatched", true)), "Offline confirm saves locally without connecting")
	_assert(fleet.get_formation_ros_names() == ["car1", "car2", "car3"], "Formation updated to car1..car3")
	_assert(fleet.get_sync_state() == FleetModule.SyncState.FAILED_OFFLINE, "Offline confirm sets FAILED_OFFLINE")
	_assert(not bool(fleet.delete_vehicle(2).get("ok", false)), "In-formation vehicle 2 must NOT be deletable")
	_assert(bool(fleet.delete_vehicle(4).get("ok", false)), "Non-formation vehicle 4 can be deleted")

	# 4. 本地持久化重启恢复校验
	var fleet_reloaded := FleetModule.new(ros, store)
	_assert(fleet_reloaded.get_vehicle_ids() == [1, 2, 3], "Reloaded vehicles match saved [1, 2, 3]")
	_assert(fleet_reloaded.get_formation_ros_names() == ["car1", "car2", "car3"], "Reloaded formation matches ['car1', 'car2', 'car3']")

	# 5. 连接成功后自动通过 /group_car_control/set_parameters 下发 group_car_names
	ros.connect_to(AppModels.ConnectionConfig.new("192.168.1.100", 9090), 100)
	var t1: MockTransport = transports[0]
	t1.simulate_open()
	ros.poll(150)

	var sent1 := t1.pop_sent_dicts()
	var svc_req: Dictionary = {}
	for msg in sent1:
		if msg.get("op") == "call_service" and msg.get("service") == "/group_car_control/set_parameters":
			svc_req = msg
			break
	_assert(not svc_req.is_empty(), "Connect success must auto-call /group_car_control/set_parameters")
	_assert(svc_req.get("type") == "rcl_interfaces/srv/SetParameters", "Service type must be rcl_interfaces/srv/SetParameters")
	var params_arr: Array = svc_req.get("args", {}).get("parameters", [])
	_assert(params_arr.size() == 1 and params_arr[0].get("name") == "group_car_names", "Parameter name must be group_car_names")
	_assert(int(params_arr[0].get("value", {}).get("type", 0)) == 9, "Parameter type must be 9 (STRING_ARRAY)")
	_assert(params_arr[0].get("value", {}).get("string_array_value", []) == ["car1", "car2", "car3"], "string_array_value matches formation")
	_assert(fleet.get_sync_state() == FleetModule.SyncState.SENDING, "Waiting for service_response -> SENDING")

	# 模拟成功响应
	t1.push_incoming_dict({
		"op": "service_response",
		"id": str(svc_req.get("id", "")),
		"service": "/group_car_control/set_parameters",
		"result": true,
		"values": {"results": [{"successful": true, "reason": ""}]},
	})
	ros.poll(180)
	_assert(fleet.get_sync_state() == FleetModule.SyncState.SYNCED, "successful=true -> SYNCED")

	# 6. 在线重新选车并点击编队：直接替换编队，立即下发一次，且被移出编队的 车2 变为可删除
	fleet.toggle_select(1)
	fleet.toggle_select(3)
	var on_res := fleet.confirm_formation()
	_assert(bool(on_res.get("ok", false)) and bool(on_res.get("dispatched", false)), "Online confirm dispatches immediately")
	_assert(fleet.get_formation_ros_names() == ["car1", "car3"], "Formation directly replaced by ['car1', 'car3']")
	_assert(bool(fleet.can_delete_vehicle(2).get("ok", false)), "Vehicle 2 removed from formation is now deletable")

	var sent2 := t1.pop_sent_dicts()
	_assert(sent2.size() == 1 and sent2[0].get("op") == "call_service", "Online confirm emits one call_service")
	var p2: Array = sent2[0].get("args", {}).get("parameters", [])
	_assert(p2[0].get("value", {}).get("string_array_value", []) == ["car1", "car3"], "Dispatched updated formation ['car1', 'car3']")

	# 模拟 ROS 节点拒绝设置参数 -> FAILED_ROS（不能误报已生效）
	t1.push_incoming_dict({
		"op": "service_response",
		"id": str(sent2[0].get("id", "")),
		"service": "/group_car_control/set_parameters",
		"result": true,
		"values": {"results": [{"successful": false, "reason": "parameter not declared"}]},
	})
	ros.poll(220)
	_assert(fleet.get_sync_state() == FleetModule.SyncState.FAILED_ROS, "successful=false must set FAILED_ROS")

	ros.transport_connected.disconnect(on_conn)
	ros.transport_disconnected.disconnect(on_disc)
	ros.disconnect_manual()

	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))


func _test_formation_single_mode_topic_switching_and_safe_stop() -> void:
	var tmp_path := "user://test_car_control_mode.cfg"
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))

	var store := SettingsStore.new(tmp_path)
	var t := MockTransport.new()
	var ros := RosClient.new(func() -> RosTransport:
		return t
	, true)
	var gp := GamepadManager.new()
	var mc := MotionController.new(ros, gp)
	var fleet := FleetModule.new(ros, store)

	var on_topic_changed := func(_old_t: String, new_t: String, reason: String) -> void:
		if mc.is_enabled():
			mc.disable_and_stop(reason, 400)
		ros.set_cmd_vel_topic(new_t)
	fleet.cmd_vel_topic_changed.connect(on_topic_changed)

	# 准备车 1、2、3，编队设为 [车2, 车3]
	fleet.add_vehicle() # 2
	fleet.add_vehicle() # 3
	fleet.toggle_select(2)
	fleet.toggle_select(3)
	fleet.confirm_formation()

	# 默认编队模式 -> /cmd_vel
	_assert(not fleet.is_single_mode(), "Default control mode must be FORMATION")
	_assert(fleet.get_active_cmd_vel_topic() == "/cmd_vel", "Formation mode topic must be /cmd_vel")

	# 连接 ROS 与手柄并开启使能，以编队模式向 /cmd_vel 发送速度
	ros.connect_to(AppModels.ConnectionConfig.new("192.168.1.100", 9090), 100)
	t.simulate_open()
	ros.poll(120)
	t.pop_sent_dicts()

	gp.on_joy_connection_changed(0, true, "GameSir G8 SE")
	gp.handle_axis_event(0, JOY_AXIS_LEFT_Y, -0.5) # 向上 -> linear.x > 0
	gp.handle_axis_event(0, JOY_AXIS_TRIGGER_RIGHT, 0.5)
	mc.on_menu_toggle_requested(200)
	mc.tick(200)
	var p_form := t.pop_sent_dicts()
	_assert(p_form.size() == 1 and p_form[0].get("topic") == "/cmd_vel", "Formation mode publishes to /cmd_vel")

	# 运行中切换为单车模式 -> 先向旧话题 /cmd_vel 发全零停车并关闭使能，再切换到编队首车 /car2/cmd_vel
	fleet.toggle_control_mode()
	_assert(fleet.is_single_mode(), "Toggled to SINGLE mode")
	_assert(fleet.get_active_cmd_vel_topic() == "/car2/cmd_vel", "Single mode targets first vehicle in formation (/car2/cmd_vel)")
	_assert(not mc.is_enabled(), "Switching mode while enabled must safely disable motion")
	var handoff := t.pop_sent_dicts()
	var saw_old_stop := false
	var saw_new_adv := false
	for m in handoff:
		if m.get("op") == "publish" and m.get("topic") == "/cmd_vel" and float(m["msg"]["linear"]["x"]) == 0.0:
			saw_old_stop = true
		if m.get("op") == "advertise" and m.get("topic") == "/car2/cmd_vel":
			saw_new_adv = true
	_assert(saw_old_stop, "Must flush all-zero stop Twist to old /cmd_vel before switching")
	_assert(saw_new_adv, "Must advertise new /car2/cmd_vel topic")

	# 重新按 MENU 使能 -> 10 Hz 速度发布至 /car2/cmd_vel
	mc.on_menu_toggle_requested(500)
	mc.tick(500)
	var p_single := t.pop_sent_dicts()
	_assert(p_single.size() == 1 and p_single[0].get("topic") == "/car2/cmd_vel", "Single mode publishes Twist to /car2/cmd_vel")

	# 单车模式下修改编队为 [车1, 车3] -> 首车变为 车1，自动停旧话题 /car2/cmd_vel 并切到 /car1/cmd_vel
	fleet.toggle_select(1)
	fleet.toggle_select(3)
	fleet.confirm_formation()
	_assert(fleet.get_active_cmd_vel_topic() == "/car1/cmd_vel", "Updating formation first car updates single-mode topic to /car1/cmd_vel")
	_assert(not mc.is_enabled(), "Changing first car in single mode while enabled must disable motion")
	var handoff2 := t.pop_sent_dicts()
	var saw_car2_stop := false
	var saw_car1_adv := false
	for m in handoff2:
		if m.get("op") == "publish" and m.get("topic") == "/car2/cmd_vel" and float(m["msg"]["linear"]["x"]) == 0.0:
			saw_car2_stop = true
		if m.get("op") == "advertise" and m.get("topic") == "/car1/cmd_vel":
			saw_car1_adv = true
	_assert(saw_car2_stop, "Must stop old /car2/cmd_vel before switching to /car1/cmd_vel")
	_assert(saw_car1_adv, "Must advertise new /car1/cmd_vel")

	# 验证模式本地持久化
	var fleet_reloaded := FleetModule.new(ros, store)
	_assert(fleet_reloaded.is_single_mode(), "Persisted SINGLE mode must reload")
	_assert(fleet_reloaded.get_active_cmd_vel_topic() == "/car1/cmd_vel", "Reloaded single-mode topic must be /car1/cmd_vel")

	fleet.cmd_vel_topic_changed.disconnect(on_topic_changed)
	ros.disconnect_manual()
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))


func _ensure_app_controller() -> Node:
	var existing := root.get_node_or_null("AppController")
	if existing != null:
		return existing
	var script := load("res://scripts/control/app_controller.gd") as GDScript
	var ctrl := Node.new()
	ctrl.name = "AppController"
	ctrl.set_script(script)
	root.add_child(ctrl)
	return ctrl


func _test_main_scene_loads_and_tabs_order() -> void:
	var app_ctrl := _ensure_app_controller()
	var packed := ResourceLoader.load("res://scenes/main.tscn") as PackedScene
	_assert(packed != null, "main.tscn must load cleanly")
	if packed == null:
		return
	var instance := packed.instantiate()
	_assert(instance != null, "main.tscn must instantiate")
	if instance == null:
		return

	root.add_child(instance)
	var btn0 := instance.get_node("%TabConnectionBtn") as Button
	var btn_fleet := instance.get_node("%TabFleetBtn") as Button
	var btn1 := instance.get_node("%TabParamsBtn") as Button
	var btn2 := instance.get_node("%TabStatusBtn") as Button
	var btn3 := instance.get_node("%TabGamepadBtn") as Button
	_assert(btn0.text == "通讯配置", "Tab 0 must be 通讯配置")
	_assert(btn_fleet.text == "车队管理", "Tab 1 must be 车队管理")
	_assert(btn1.text == "设备参数", "Tab 2 must be 设备参数")
	_assert(btn2.text == "设备状态", "Tab 3 must be 设备状态")
	_assert(btn3.text == "手柄测试", "Tab 4 must be 手柄测试")

	# 验证右侧抽屉默认收起、可打开、点击菜单项后切换页面并自动收起，且不影响 ROS 连接代次
	var open_btn := instance.get_node("%DrawerOpenBtn") as Button
	var page_label := instance.get_node("%CurrentPageLabel") as Label
	_assert(not instance.is_drawer_open(), "Drawer should be closed initially")
	open_btn.pressed.emit()
	_assert(instance.is_drawer_open(), "Drawer should open when menu button pressed")

	var gen_before: int = app_ctrl.ros_client.get_generation()
	btn_fleet.pressed.emit()
	_assert(not instance.is_drawer_open(), "Selecting Fleet page from drawer should close drawer")
	_assert(page_label.text == "车队管理", "Header page label updates to 车队管理")
	open_btn.pressed.emit()
	btn2.pressed.emit()
	_assert(not instance.is_drawer_open(), "Selecting a page from drawer should close drawer")
	_assert(page_label.text == "设备状态", "Header page label updates to selected page")
	open_btn.pressed.emit()
	btn3.pressed.emit()
	_assert(page_label.text == "手柄测试", "Header page label updates to 手柄测试")
	btn1.pressed.emit()
	btn0.pressed.emit()
	_assert(app_ctrl.ros_client.get_generation() == gen_before, "Drawer navigation must not recreate ROS connection")
	_assert(not app_ctrl.parameter_module.has_implemented_interfaces(), "Params module must remain unimplemented placeholder")

	instance.queue_free()


func _test_status_tab_rendering_empty_live_and_stale() -> void:
	_ensure_app_controller()
	var packed := ResourceLoader.load("res://scenes/tabs/status_tab.tscn") as PackedScene
	_assert(packed != null, "status_tab.tscn must load")
	if packed == null:
		return
	var tab := packed.instantiate()
	root.add_child(tab)

	# 首次未收到数据时必须显示“—”，不能显示零值
	_assert(tab.get_node("%BusVoltageValue").text == "—", "Empty bus_voltage displays —")
	_assert(tab.get_node("%StatusWordValue").text == "—", "Empty status_word displays —")
	_assert(tab.get_node("%FreshnessLabel").text.contains("未收到"), "Freshness banner indicates no data")

	# 推送有效 20 字段数据
	var obs := AppModels.StatusObservation.new()
	obs.has_data = true
	obs.is_stale = false
	obs.status = AppModels.PlcStatus.from_ros_dict(_make_valid_plc_dict(123))
	obs.received_mono_ms = Time.get_ticks_msec()
	obs.received_wall_time = "12:00:00"
	tab._on_status_updated(obs)

	_assert(tab.get_node("%BusVoltageValue").text == "48.60 V", "Rendered bus_voltage with unit V")
	_assert(tab.get_node("%StatusWordValue").text.contains("65535") and tab.get_node("%StatusWordValue").text.contains("0xFFFF"), "Rendered raw uint16 + hex")
	_assert(tab.get_node("%PlcCounterValue").text == "123", "Rendered plc_counter")

	# 标记过期后保留数值但提示过期
	obs.is_stale = true
	tab._on_status_updated(obs)
	_assert(tab.get_node("%FreshnessLabel").text.contains("过期") or tab.get_node("%FreshnessLabel").text.contains("断开"), "Stale banner clearly marked")
	_assert(tab.get_node("%PlcCounterValue").text == "123", "Stale retains last frame values")

	tab.queue_free()
