class_name MotionController
extends RefCounted

## 单车运动业务：维护手柄控制使能、摇杆/扳机 Twist 映射、10 Hz 周期发送与独立停车入口
## 严格约束：仅接入手柄输入，不向 UI 暴露任何发起或维持运动的入口

signal motion_state_changed(state: AppModels.MotionState)
signal log_emitted(message: String)

var _ros_client: RosClient
var _gamepad: GamepadManager
var _state: AppModels.MotionState = AppModels.MotionState.new()
var _foreground_active: bool = true
var _next_send_mono_ms: int = -1


func _init(ros_client: RosClient, gamepad: GamepadManager) -> void:
	_ros_client = ros_client
	_gamepad = gamepad


func get_state() -> AppModels.MotionState:
	return _state


func is_enabled() -> bool:
	return _state.enabled


func is_foreground_active() -> bool:
	return _foreground_active


func can_enable() -> bool:
	return (
		_foreground_active
		and _gamepad != null
		and _gamepad.is_gamepad_connected()
		and _ros_client != null
		and _ros_client.is_transport_connected()
	)


func compute_twist_from_snapshot(snapshot: AppModels.GamepadSnapshot) -> AppModels.TwistCommand:
	if snapshot == null or not snapshot.connected:
		return AppModels.TwistCommand.zero()
	var s := snapshot.trigger_scale()
	# 手柄向 ROS cmd_vel (REP-103: 前/上为 +x，左为 +y，逆时针/左转为 +angular.z) 转换：
	# Godot/Android 原始轴符号为 右=+lx/+rx、左=-lx/-rx、上=-ly、下=+ly，
	# 因此左摇杆向上推 (ly<0) -> linear.x = +s*|ly|，向下推 (ly>0) -> linear.x = -s*|ly|；
	# 左摇杆向左推 (lx<0) -> linear.y = +s*|lx|，向右推 (lx>0) -> linear.y = -s*|lx|；
	# 右摇杆向左推 (rx<0) -> angular.z = +s*|rx|（逆时针/左转），向右推 (rx>0) -> angular.z = -s*|rx|（顺时针/右转）。
	# 右摇杆 Y 与左扳机严格不参与任何运动分量计算；linear.z / angular.x / angular.y 恒为 0。
	var ros_x := 0.0 if is_zero_approx(snapshot.ly) else -snapshot.ly
	var ros_y := 0.0 if is_zero_approx(snapshot.lx) else -snapshot.lx
	var ros_wz := 0.0 if is_zero_approx(snapshot.rx) else -snapshot.rx
	return AppModels.TwistCommand.new(
		s * ros_x,
		s * ros_y,
		0.0,
		0.0,
		0.0,
		s * ros_wz
	)


func set_foreground_active(active: bool) -> void:
	_foreground_active = active


func on_menu_toggle_requested(now_ms: int = -1) -> void:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()

	if _state.enabled:
		disable_and_stop("MENU 键关闭手柄控制使能", now_ms)
		return

	if not can_enable():
		var reason := "无法开启控制使能："
		if not _foreground_active:
			reason += "应用未在前台"
		elif _gamepad == null or not _gamepad.is_gamepad_connected():
			reason += "未连接手柄"
		elif _ros_client == null or not _ros_client.is_transport_connected():
			reason += "ROS 未连接"
		_emit_log(reason + "（不挂起开启请求）")
		motion_state_changed.emit(_state)
		return

	_state.enabled = true
	_state.is_transmitting = true
	_next_send_mono_ms = now_ms # 开启后立即按当前有效输入（或零向量）进入 10 Hz 周期
	_emit_log("MENU 键开启手柄控制使能（10 Hz 发送至 %s）" % _get_active_cmd_vel_topic())
	motion_state_changed.emit(_state)


func tick(now_ms: int = -1) -> void:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()

	if not _state.enabled:
		return

	# 发送前统一校验使能、前台、手柄与传输有效性
	if not _foreground_active or _gamepad == null or not _gamepad.is_gamepad_connected():
		disable_and_stop("运动输入来源失效", now_ms)
		return

	if _ros_client == null or not _ros_client.is_transport_connected():
		on_ros_disconnected("ROS 传输不可用", now_ms)
		return

	if _next_send_mono_ms >= 0 and now_ms < _next_send_mono_ms:
		return

	var cmd := compute_twist_from_snapshot(_gamepad.get_snapshot())
	var err := _ros_client.publish_twist(cmd, false)
	if err != OK:
		on_ros_disconnected("发送运动指令失败（错误码 %d）" % err, now_ms)
		return

	_state.last_command = cmd
	_state.last_send_mono_ms = now_ms
	_state.send_count += 1
	_state.is_transmitting = true

	# 固定 100 ms 周期，不因卡顿补发积压的历史目标
	_next_send_mono_ms = now_ms + AppDefaults.MOTION_SEND_INTERVAL_MS
	motion_state_changed.emit(_state)


## 独立停车入口：立即关闭使能、清理待发送目标，并直接向 /cmd_vel 发送六分量全零 Twist
## 不受使能关闭或手柄已断开限制，不等待普通 10 Hz 发送周期
func disable_and_stop(reason: String, now_ms: int = -1) -> AppModels.StopRequestStatus:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()

	_state.enabled = false
	_state.is_transmitting = false
	_next_send_mono_ms = -1
	_state.last_command = AppModels.TwistCommand.zero()
	_state.stop_reason = reason
	_state.last_stop_mono_ms = now_ms

	var stop_cmd := AppModels.TwistCommand.zero()
	if _ros_client == null or not _ros_client.is_transport_connected():
		_state.stop_status = AppModels.StopRequestStatus.FAILED_NO_CONNECTION
		_state.stop_detail = "触发停车（%s）：通信不可用，未发送停车请求" % reason
		_emit_log(_state.stop_detail)
		motion_state_changed.emit(_state)
		return _state.stop_status

	var target_topic := _get_active_cmd_vel_topic()
	var err := _ros_client.publish_twist(stop_cmd, true, target_topic)
	if err == OK:
		_state.stop_status = AppModels.StopRequestStatus.SENT
		_state.stop_detail = "触发停车（%s）：已向 %s 发送全零 Twist（等待 ROS 执行）" % [reason, target_topic]
		_emit_log(_state.stop_detail)
	else:
		_state.stop_status = AppModels.StopRequestStatus.FAILED_SEND
		_state.stop_detail = "触发停车（%s）：发送全零 Twist 失败（错误码 %d）" % [reason, err]
		_emit_log(_state.stop_detail)

	motion_state_changed.emit(_state)
	return _state.stop_status


func _get_active_cmd_vel_topic() -> String:
	if _ros_client != null:
		return _ros_client.get_cmd_vel_topic()
	return AppDefaults.TOPIC_CMD_VEL


func on_gamepad_disconnected(device_name: String, now_ms: int = -1) -> void:
	disable_and_stop("手柄掉线（%s）" % device_name, now_ms)


func on_ros_disconnected(reason: String, now_ms: int = -1) -> void:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()
	var was_enabled := _state.enabled
	_state.enabled = false
	_state.is_transmitting = false
	_next_send_mono_ms = -1
	_state.last_command = AppModels.TwistCommand.zero()
	if was_enabled:
		_state.stop_reason = "ROS 断开（%s）" % reason
		_state.stop_status = AppModels.StopRequestStatus.FAILED_NO_CONNECTION
		_state.stop_detail = "ROS 已断开，已关闭手柄使能；通信不可用，无法确认停车"
		_state.last_stop_mono_ms = now_ms
		_emit_log(_state.stop_detail)
	motion_state_changed.emit(_state)


func _emit_log(msg: String) -> void:
	log_emitted.emit(msg)
