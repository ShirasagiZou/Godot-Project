class_name RosClient
extends RefCounted

## ROS 2 rosbridge 会话、连接代次隔离、心跳及可扩展 Topic/Service 管理

signal state_changed()
signal status_updated(observation: AppModels.StatusObservation)
signal transport_connected(generation: int)
signal transport_disconnected(generation: int, reason: String)
signal log_emitted(message: String)

var _transport_factory: Callable
var _transport: RosTransport = null
var _transport_generation: int = 0

var _config: AppModels.ConnectionConfig = AppModels.ConnectionConfig.new()
var _intent: AppModels.ConnectionIntent = AppModels.ConnectionIntent.DISCONNECTED
var _transport_state: AppModels.TransportState = AppModels.TransportState.DISCONNECTED
var _heartbeat_state: AppModels.HeartbeatState = AppModels.HeartbeatState.NONE

var _generation: int = 0
var _connect_started_mono_ms: int = -1
var _connected_mono_ms: int = -1
var _last_heartbeat_mono_ms: int = -1
var _last_reason: String = "尚未连接"
var _is_simulated: bool = false

var _status_observation: AppModels.StatusObservation = AppModels.StatusObservation.new()

## 话题配置（支持在 AppDefaults 或实例化时覆盖）
var _cmd_vel_topic: String = AppDefaults.TOPIC_CMD_VEL
var _car_status_topic: String = AppDefaults.TOPIC_CAR_STATUS

## 扩展业务订阅表：topic -> { "type": String, "owners": Dictionary(owner_id -> Callable) }
var _topic_subscriptions: Dictionary = {}
## Service 请求关联表（供后续 Parameter / Service 模块复用）：req_id -> { "generation": int, "callback": Callable }
var _pending_services: Dictionary = {}
var _next_req_seq: int = 1


func _init(transport_factory: Callable = Callable(), is_simulated: bool = false) -> void:
	if transport_factory.is_valid():
		_transport_factory = transport_factory
	else:
		_transport_factory = func() -> RosTransport:
			return RosTransport.WebSocketRosTransport.new()
	_is_simulated = is_simulated


func get_generation() -> int:
	return _generation


func is_simulated() -> bool:
	return _is_simulated


func get_config() -> AppModels.ConnectionConfig:
	return _config.duplicate_config()


func get_intent() -> AppModels.ConnectionIntent:
	return _intent


func get_transport_state() -> AppModels.TransportState:
	return _transport_state


func get_heartbeat_state() -> AppModels.HeartbeatState:
	return _heartbeat_state


func get_last_reason() -> String:
	return _last_reason


func get_status_observation() -> AppModels.StatusObservation:
	return _status_observation


func get_last_heartbeat_mono_ms() -> int:
	return _last_heartbeat_mono_ms


func is_transport_connected() -> bool:
	return (
		_transport_state == AppModels.TransportState.CONNECTED
		and _transport != null
		and _transport_generation == _generation
		and _transport.get_ready_state() == RosTransport.ReadyState.OPEN
	)


func get_display_status() -> AppModels.DisplayConnectionStatus:
	match _transport_state:
		AppModels.TransportState.DISCONNECTED:
			return AppModels.DisplayConnectionStatus.DISCONNECTED
		AppModels.TransportState.CONNECTING:
			return AppModels.DisplayConnectionStatus.CONNECTING
		AppModels.TransportState.ERROR:
			return AppModels.DisplayConnectionStatus.ERROR
		AppModels.TransportState.CONNECTED:
			match _heartbeat_state:
				AppModels.HeartbeatState.WAITING_FIRST:
					return AppModels.DisplayConnectionStatus.WAITING_STATUS
				AppModels.HeartbeatState.ALIVE:
					return AppModels.DisplayConnectionStatus.ONLINE
				AppModels.HeartbeatState.TIMEOUT:
					return AppModels.DisplayConnectionStatus.STATUS_TIMEOUT
				_:
					return AppModels.DisplayConnectionStatus.WAITING_STATUS
	return AppModels.DisplayConnectionStatus.DISCONNECTED


func connect_to(config: AppModels.ConnectionConfig, now_ms: int = -1) -> Error:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()
	if config == null or not config.is_valid():
		_last_reason = config.validation_error() if config != null else "连接配置为空"
		_emit_log("连接参数无效：%s" % _last_reason)
		state_changed.emit()
		return ERR_INVALID_PARAMETER

	var prev_gen := _generation
	var was_connected := (_transport_state == AppModels.TransportState.CONNECTED)

	# 结束旧连接并递增代次，彻底隔离旧回调、旧订阅与旧请求
	_close_transport_only()
	_pending_services.clear()
	_generation += 1

	# 新连接清除旧状态（按文档 2.3）
	_status_observation.clear()
	status_updated.emit(_status_observation)

	if was_connected:
		transport_disconnected.emit(prev_gen, "切换连接配置或重新连接")

	_config = config.duplicate_config()
	_intent = AppModels.ConnectionIntent.CONNECT
	_transport_state = AppModels.TransportState.CONNECTING
	_heartbeat_state = AppModels.HeartbeatState.NONE
	_connect_started_mono_ms = now_ms
	_connected_mono_ms = -1
	_last_heartbeat_mono_ms = -1
	_last_reason = "正在连接 %s" % _config.build_ws_url()

	_transport = _transport_factory.call()
	_transport_generation = _generation

	var err := _transport.connect_url(_config.build_ws_url())
	if err != OK:
		_close_transport_only()
		_intent = AppModels.ConnectionIntent.DISCONNECTED
		_transport_state = AppModels.TransportState.ERROR
		_heartbeat_state = AppModels.HeartbeatState.NONE
		_last_reason = "无法发起 WebSocket 连接（错误码 %d）" % err
		_emit_log(_last_reason)
		state_changed.emit()
		return err

	_emit_log("发起连接 [代次 #%d]：%s" % [_generation, _config.build_ws_url()])
	state_changed.emit()
	return OK


func disconnect_manual() -> void:
	var prev_gen := _generation
	var was_connected := (_transport_state == AppModels.TransportState.CONNECTED)
	var was_connecting := (_transport_state == AppModels.TransportState.CONNECTING)

	_close_transport_only()
	_pending_services.clear()
	_generation += 1

	_intent = AppModels.ConnectionIntent.DISCONNECTED
	_transport_state = AppModels.TransportState.DISCONNECTED
	_heartbeat_state = AppModels.HeartbeatState.NONE
	_connect_started_mono_ms = -1
	_connected_mono_ms = -1
	_last_heartbeat_mono_ms = -1
	_last_reason = "已主动断开连接"

	# 断线保留最后一帧并标记过期
	if _status_observation.has_data:
		_status_observation.is_stale = true
		status_updated.emit(_status_observation)

	if was_connected:
		_emit_log("用户主动断开连接 [代次 #%d]" % prev_gen)
		transport_disconnected.emit(prev_gen, _last_reason)
	elif was_connecting:
		_emit_log("用户取消正在进行的连接 [代次 #%d]" % prev_gen)
	else:
		_emit_log("连接保持断开")

	state_changed.emit()


func poll(now_ms: int = -1) -> void:
	if now_ms < 0:
		now_ms = Time.get_ticks_msec()

	if _transport == null or _transport_generation != _generation:
		return

	_transport.poll()
	var ready := _transport.get_ready_state()

	if _transport_state == AppModels.TransportState.CONNECTING:
		if ready == RosTransport.ReadyState.OPEN:
			_handle_transport_opened(now_ms)
		elif ready == RosTransport.ReadyState.CLOSED:
			var close_reason := _format_close_reason("连接失败或被远端拒绝")
			_handle_connect_failure(close_reason)
			return
		elif _connect_started_mono_ms >= 0 and (now_ms - _connect_started_mono_ms) >= AppDefaults.CONNECT_TIMEOUT_MS:
			_handle_connect_failure("连接超时（%d ms），请检查网络与 rosbridge_server" % AppDefaults.CONNECT_TIMEOUT_MS)
			return

	if _transport_state == AppModels.TransportState.CONNECTED:
		if ready == RosTransport.ReadyState.OPEN:
			var packets := _transport.pop_incoming_texts()
			for text in packets:
				_handle_incoming_packet(_generation, text, now_ms)
			_check_heartbeat_timeout(now_ms)
		elif ready == RosTransport.ReadyState.CLOSED or ready == RosTransport.ReadyState.CLOSING:
			var reason := _format_close_reason("WebSocket 连接已断开")
			_handle_unexpected_disconnect(reason)


func get_cmd_vel_topic() -> String:
	return _cmd_vel_topic


func set_cmd_vel_topic(new_topic: String) -> void:
	var clean := new_topic.strip_edges()
	if clean.is_empty() or clean == _cmd_vel_topic:
		return
	var old_topic := _cmd_vel_topic
	_cmd_vel_topic = clean
	if is_transport_connected():
		_transport.send_text(RosBridgeProtocol.encode_unadvertise(old_topic))
		_transport.send_text(RosBridgeProtocol.encode_advertise(_cmd_vel_topic, AppDefaults.TYPE_TWIST, "adv_cmd_vel_%d" % _generation))
	_emit_log("速度指令话题已切换：%s -> %s" % [old_topic, _cmd_vel_topic])
	state_changed.emit()


func publish_twist(cmd: AppModels.TwistCommand, flush_immediately: bool = false, topic_override: String = "") -> Error:
	if cmd == null:
		return ERR_INVALID_PARAMETER
	var target_topic := topic_override if not topic_override.is_empty() else _cmd_vel_topic
	return publish_topic(target_topic, cmd.to_ros_dict(), flush_immediately)


func publish_topic(topic: String, msg: Dictionary, flush_immediately: bool = false) -> Error:
	if not is_transport_connected():
		return ERR_CONNECTION_ERROR
	var payload := RosBridgeProtocol.encode_publish(topic, msg)
	var err := _transport.send_text(payload)
	if err == OK and flush_immediately:
		_transport.poll()
	return err


## 扩展入口：按模块登记共享话题订阅（带引用计数，不互相破坏）
func register_topic_subscription(owner_id: String, topic: String, msg_type: String, callback: Callable) -> void:
	if owner_id.is_empty() or topic.is_empty() or not callback.is_valid():
		return
	var is_new_topic := not _topic_subscriptions.has(topic)
	if is_new_topic:
		_topic_subscriptions[topic] = {
			"type": msg_type,
			"owners": {},
		}
	var entry: Dictionary = _topic_subscriptions[topic]
	entry["owners"][owner_id] = callback

	if is_new_topic and is_transport_connected() and topic != _car_status_topic:
		_transport.send_text(RosBridgeProtocol.encode_subscribe(topic, msg_type, "sub_%s" % topic))


func unregister_topic_subscription(owner_id: String, topic: String) -> void:
	if not _topic_subscriptions.has(topic):
		return
	var entry: Dictionary = _topic_subscriptions[topic]
	var owners: Dictionary = entry["owners"]
	owners.erase(owner_id)
	if owners.is_empty():
		_topic_subscriptions.erase(topic)
		if is_transport_connected() and topic != _car_status_topic:
			_transport.send_text(RosBridgeProtocol.encode_unsubscribe(topic))


## 扩展入口：通用 Service 调用（为 Parameter / Fleet / Service 模块复用，按代次隔离回包）
func call_service(service: String, args: Dictionary, callback: Callable, service_type: String = "") -> Error:
	if not is_transport_connected():
		return ERR_CONNECTION_ERROR
	var req_id := "svc_%d_%d" % [_generation, _next_req_seq]
	_next_req_seq += 1
	_pending_services[req_id] = {
		"generation": _generation,
		"callback": callback,
	}
	var err := _transport.send_text(RosBridgeProtocol.encode_call_service(service, args, req_id, service_type))
	if err != OK:
		_pending_services.erase(req_id)
	return err


## 扩展入口占位：Action 接口尚未提供，返回明确未实现错误
func send_action_goal(_action_name: String, _goal: Dictionary) -> Error:
	return ERR_UNAVAILABLE


func _handle_transport_opened(now_ms: int) -> void:
	_transport_state = AppModels.TransportState.CONNECTED
	_heartbeat_state = AppModels.HeartbeatState.WAITING_FIRST
	_connected_mono_ms = now_ms
	_last_heartbeat_mono_ms = -1
	_last_reason = "已连接，等待 %s 首条状态" % _car_status_topic

	# 优先订阅心跳话题 /car_status，再宣告 /cmd_vel 与恢复其他已登记业务订阅
	_transport.send_text(RosBridgeProtocol.encode_subscribe(_car_status_topic, AppDefaults.TYPE_PLC_STATUS, "sub_car_status_%d" % _generation))
	_transport.send_text(RosBridgeProtocol.encode_advertise(_cmd_vel_topic, AppDefaults.TYPE_TWIST, "adv_cmd_vel_%d" % _generation))
	for topic in _topic_subscriptions.keys():
		if topic == _car_status_topic:
			continue
		var entry: Dictionary = _topic_subscriptions[topic]
		_transport.send_text(RosBridgeProtocol.encode_subscribe(topic, str(entry["type"]), "sub_%s_%d" % [topic, _generation]))

	_emit_log("WebSocket 已连接 [代次 #%d]，已订阅 %s" % [_generation, _car_status_topic])
	transport_connected.emit(_generation)
	state_changed.emit()


func _handle_connect_failure(reason: String) -> void:
	_close_transport_only()
	_pending_services.clear()
	_intent = AppModels.ConnectionIntent.DISCONNECTED
	_transport_state = AppModels.TransportState.ERROR
	_heartbeat_state = AppModels.HeartbeatState.NONE
	_last_reason = reason
	_emit_log("连接失败 [代次 #%d]：%s（不自动重试）" % [_generation, reason])
	state_changed.emit()


func _handle_unexpected_disconnect(reason: String) -> void:
	var gen := _generation
	_close_transport_only()
	_pending_services.clear()
	_intent = AppModels.ConnectionIntent.DISCONNECTED
	_transport_state = AppModels.TransportState.DISCONNECTED
	_heartbeat_state = AppModels.HeartbeatState.NONE
	_last_reason = reason

	if _status_observation.has_data:
		_status_observation.is_stale = true
		status_updated.emit(_status_observation)

	_emit_log("连接意外断开 [代次 #%d]：%s（等待手动连接）" % [gen, reason])
	transport_disconnected.emit(gen, reason)
	state_changed.emit()


func _handle_incoming_packet(packet_generation: int, text: String, now_ms: int) -> void:
	# 旧连接代次回包一律丢弃，不得刷新心跳或覆盖状态
	if packet_generation != _generation:
		return

	var msg := RosBridgeProtocol.decode_message(text)
	if msg.is_empty():
		return

	var op: String = str(msg.get("op", ""))
	if op == "publish":
		var topic: String = str(msg.get("topic", ""))
		var payload: Variant = msg.get("msg", null)

		if topic == _car_status_topic:
			var parsed := AppModels.PlcStatus.from_ros_dict(payload)
			if parsed == null:
				# 解析失败不得刷新心跳
				return

			# 先使用本机单调时钟刷新心跳（即使内容或 plc_counter 未变化也刷新）
			var prev_hb := _heartbeat_state
			_last_heartbeat_mono_ms = now_ms
			_heartbeat_state = AppModels.HeartbeatState.ALIVE
			_last_reason = "在线"

			_status_observation.has_data = true
			_status_observation.is_stale = false
			_status_observation.status = parsed
			_status_observation.received_mono_ms = now_ms
			_status_observation.received_wall_time = Time.get_time_string_from_system()

			status_updated.emit(_status_observation)
			if prev_hb != AppModels.HeartbeatState.ALIVE:
				if prev_hb == AppModels.HeartbeatState.TIMEOUT:
					_emit_log("收到有效 %s，心跳恢复在线" % _car_status_topic)
				else:
					_emit_log("收到首条有效 %s，状态在线" % _car_status_topic)
				state_changed.emit()

		# 分发给已登记的业务模块订阅者（不影响心跳）
		if _topic_subscriptions.has(topic) and typeof(payload) == TYPE_DICTIONARY:
			var owners: Dictionary = _topic_subscriptions[topic]["owners"]
			for cb in owners.values():
				if cb.is_valid():
					cb.call(topic, payload)

	elif op == "service_response":
		var req_id: String = str(msg.get("id", ""))
		if _pending_services.has(req_id):
			var rec: Dictionary = _pending_services[req_id]
			_pending_services.erase(req_id)
			if int(rec["generation"]) == _generation:
				var cb: Callable = rec["callback"]
				if cb.is_valid():
					cb.call(bool(msg.get("result", false)), msg.get("values", {}))


func _check_heartbeat_timeout(now_ms: int) -> void:
	if _heartbeat_state == AppModels.HeartbeatState.WAITING_FIRST:
		if _connected_mono_ms >= 0 and (now_ms - _connected_mono_ms) >= AppDefaults.FIRST_STATUS_TIMEOUT_MS:
			_heartbeat_state = AppModels.HeartbeatState.TIMEOUT
			_last_reason = "等待首条 %s 超时（>%d ms），保留连接" % [_car_status_topic, AppDefaults.FIRST_STATUS_TIMEOUT_MS]
			if _status_observation.has_data:
				_status_observation.is_stale = true
				status_updated.emit(_status_observation)
			_emit_log(_last_reason)
			state_changed.emit()
	elif _heartbeat_state == AppModels.HeartbeatState.ALIVE:
		if _last_heartbeat_mono_ms >= 0 and (now_ms - _last_heartbeat_mono_ms) >= AppDefaults.HEARTBEAT_TIMEOUT_MS:
			_heartbeat_state = AppModels.HeartbeatState.TIMEOUT
			_last_reason = "%s 心跳超时（>%d ms），保留连接与最后一帧" % [_car_status_topic, AppDefaults.HEARTBEAT_TIMEOUT_MS]
			if _status_observation.has_data:
				_status_observation.is_stale = true
				status_updated.emit(_status_observation)
			_emit_log(_last_reason)
			state_changed.emit()


func _close_transport_only() -> void:
	if _transport != null:
		_transport.close(1000, "client_close")
		_transport = null
	_transport_generation = 0


func _format_close_reason(fallback: String) -> String:
	if _transport == null:
		return fallback
	var code := _transport.get_close_code()
	var reason := _transport.get_close_reason().strip_edges()
	if code > 0 and not reason.is_empty():
		return "%s（code=%d: %s）" % [fallback, code, reason]
	if code > 0:
		return "%s（code=%d）" % [fallback, code]
	return fallback


func _emit_log(msg: String) -> void:
	log_emitted.emit(msg)
