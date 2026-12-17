class_name FleetModule
extends RefCounted

## 车队管理业务模块（非运动配置/管理业务）
## 负责车辆清单增删（默认含不可删的 车1、补最小空号）、多选、单一编队直接替换、
## 本地持久化，以及在“确认编队”与“连接总控成功”时向 /group_car_control/set_parameters 下发 group_car_names

signal fleet_changed()
signal cmd_vel_topic_changed(old_topic: String, new_topic: String, reason: String)
signal log_emitted(message: String)

enum ControlMode {
	FORMATION, # 编队模式：向 /cmd_vel 下发速度
	SINGLE,    # 单车模式：仅向当前编队中第一台车 /carN/cmd_vel 下发速度
}

enum SyncState {
	NOT_SENT,
	SENDING,
	SYNCED,
	FAILED_OFFLINE,
	FAILED_ROS,
}

var _ros_client: RosClient
var _settings_store: SettingsStore

var _vehicle_ids: Array[int] = [1]
var _formation_ids: Array[int] = [1]
var _selected_ids: Array[int] = []
var _control_mode: ControlMode = ControlMode.FORMATION

var _sync_state: SyncState = SyncState.NOT_SENT
var _sync_message: String = "尚未向总控下发编队"
var _last_synced_names: PackedStringArray = PackedStringArray()
var _last_sync_wall_time: String = ""
var _active_request_seq: int = 0


func _init(ros_client: RosClient, settings_store: SettingsStore = null) -> void:
	_ros_client = ros_client
	_settings_store = settings_store
	load_from_store()


static func display_name_for(vehicle_id: int) -> String:
	return "车%d" % vehicle_id


static func ros_name_for(vehicle_id: int) -> String:
	return "car%d" % vehicle_id


func load_from_store() -> void:
	if _settings_store == null:
		_vehicle_ids = [1]
		_formation_ids = [1]
		_selected_ids.clear()
		return
	var loaded := _settings_store.load_fleet_state()
	var v_arr: Array = loaded.get("vehicle_ids", [1])
	var f_arr: Array = loaded.get("formation_ids", [1])
	_vehicle_ids.clear()
	for v in v_arr:
		_vehicle_ids.append(int(v))
	if not _vehicle_ids.has(1):
		_vehicle_ids.append(1)
	_vehicle_ids.sort()

	_formation_ids.clear()
	for f in f_arr:
		var fid := int(f)
		if _vehicle_ids.has(fid):
			_formation_ids.append(fid)
	if _formation_ids.is_empty():
		_formation_ids.append(1)
	_formation_ids.sort()

	var mode_str := str(loaded.get("control_mode", "formation"))
	_control_mode = ControlMode.SINGLE if mode_str == "single" else ControlMode.FORMATION

	_selected_ids.clear()


func get_control_mode() -> ControlMode:
	return _control_mode


func is_single_mode() -> bool:
	return _control_mode == ControlMode.SINGLE


func get_first_formation_vehicle_id() -> int:
	if _formation_ids.is_empty():
		return 1
	return _formation_ids[0]


func get_active_cmd_vel_topic() -> String:
	if _control_mode == ControlMode.SINGLE:
		return "/%s/cmd_vel" % ros_name_for(get_first_formation_vehicle_id())
	return AppDefaults.TOPIC_CMD_VEL


func get_control_mode_label() -> String:
	if _control_mode == ControlMode.SINGLE:
		var vid := get_first_formation_vehicle_id()
		return "单车模式（%s / %s）" % [display_name_for(vid), ros_name_for(vid)]
	return "编队模式"


func set_control_mode(mode: ControlMode) -> void:
	if _control_mode == mode:
		return
	var old_topic := get_active_cmd_vel_topic()
	_control_mode = mode
	var new_topic := get_active_cmd_vel_topic()
	_save_to_store()
	_emit_log("控制模式已切换为：%s（速度话题：%s）" % [get_control_mode_label(), new_topic])
	if old_topic != new_topic:
		cmd_vel_topic_changed.emit(old_topic, new_topic, "切换%s" % get_control_mode_label())
	fleet_changed.emit()


func toggle_control_mode() -> ControlMode:
	var next_mode := ControlMode.FORMATION if _control_mode == ControlMode.SINGLE else ControlMode.SINGLE
	set_control_mode(next_mode)
	return _control_mode


func get_vehicle_ids() -> Array[int]:
	return _vehicle_ids.duplicate()


func get_formation_ids() -> Array[int]:
	return _formation_ids.duplicate()


func get_selected_ids() -> Array[int]:
	return _selected_ids.duplicate()


func is_in_formation(vehicle_id: int) -> bool:
	return _formation_ids.has(vehicle_id)


func is_selected(vehicle_id: int) -> bool:
	return _selected_ids.has(vehicle_id)


func get_formation_ros_names() -> Array[String]:
	var names: Array[String] = []
	for vid in _formation_ids:
		names.append(ros_name_for(vid))
	return names


func get_formation_display_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for vid in _formation_ids:
		parts.append("%s (%s)" % [display_name_for(vid), ros_name_for(vid)])
	return "、".join(parts)


func get_sync_state() -> SyncState:
	return _sync_state


func get_sync_message() -> String:
	return _sync_message


func get_last_synced_names() -> PackedStringArray:
	return _last_synced_names


func get_last_sync_wall_time() -> String:
	return _last_sync_wall_time


func can_delete_vehicle(vehicle_id: int) -> Dictionary:
	if not _vehicle_ids.has(vehicle_id):
		return {"ok": false, "reason": "车辆不存在"}
	if vehicle_id == 1:
		return {"ok": false, "reason": "默认车辆 车1 不可删除"}
	if _formation_ids.has(vehicle_id):
		return {"ok": false, "reason": "编队中的车辆不允许删除"}
	return {"ok": true, "reason": ""}


## 添加车辆：自动补回最小未使用正整数编号并持久化
func add_vehicle() -> int:
	var candidate := 1
	while _vehicle_ids.has(candidate):
		candidate += 1
	_vehicle_ids.append(candidate)
	_vehicle_ids.sort()
	_save_to_store()
	_emit_log("车队管理：已添加 %s (%s)" % [display_name_for(candidate), ros_name_for(candidate)])
	fleet_changed.emit()
	return candidate


## 删除车辆：严格校验 车1 与编队中车辆不可删除
func delete_vehicle(vehicle_id: int) -> Dictionary:
	var check := can_delete_vehicle(vehicle_id)
	if not bool(check.get("ok", false)):
		return check
	_vehicle_ids.erase(vehicle_id)
	_selected_ids.erase(vehicle_id)
	_save_to_store()
	_emit_log("车队管理：已删除 %s (%s)" % [display_name_for(vehicle_id), ros_name_for(vehicle_id)])
	fleet_changed.emit()
	return {"ok": true, "reason": "已删除 %s" % display_name_for(vehicle_id)}


func toggle_select(vehicle_id: int) -> void:
	if not _vehicle_ids.has(vehicle_id):
		return
	if _selected_ids.has(vehicle_id):
		_selected_ids.erase(vehicle_id)
	else:
		_selected_ids.append(vehicle_id)
		_selected_ids.sort()
	fleet_changed.emit()


func clear_selection() -> void:
	if _selected_ids.is_empty():
		return
	_selected_ids.clear()
	fleet_changed.emit()


## 确认编队：至少选中 1 台，直接替换当前唯一编队并持久化；若已连接总控立即下发一次
func confirm_formation() -> Dictionary:
	var valid_sel: Array[int] = []
	for vid in _selected_ids:
		if _vehicle_ids.has(vid) and not valid_sel.has(vid):
			valid_sel.append(vid)
	valid_sel.sort()
	if valid_sel.is_empty():
		return {"ok": false, "message": "请至少选中 1 台车辆后再编队"}

	var old_topic := get_active_cmd_vel_topic()
	_formation_ids = valid_sel
	_selected_ids.clear()
	_save_to_store()
	var new_topic := get_active_cmd_vel_topic()

	var ros_names := get_formation_ros_names()
	_emit_log("车队管理：确认编队 -> [%s]" % ", ".join(PackedStringArray(ros_names)))

	if old_topic != new_topic:
		cmd_vel_topic_changed.emit(old_topic, new_topic, "编队首车变更")

	if _ros_client != null and _ros_client.is_transport_connected():
		var err := dispatch_current_formation("确认编队")
		if err != OK:
			return {"ok": true, "dispatched": false, "message": _sync_message}
		return {"ok": true, "dispatched": true, "message": "已保存编队并正在向总控下发..."}

	_active_request_seq += 1
	_sync_state = SyncState.FAILED_OFFLINE
	_sync_message = "已保存本地编队（%s），当前未连接总控，连接成功后将自动下发" % ", ".join(PackedStringArray(ros_names))
	fleet_changed.emit()
	return {"ok": true, "dispatched": false, "message": _sync_message}


## 与总控建立 WebSocket 连接成功后自动下发一次当前编队
func on_ros_connected(generation: int) -> void:
	dispatch_current_formation("连接总控成功 [代次 #%d]" % generation)


func on_ros_disconnected() -> void:
	_active_request_seq += 1
	if _sync_state == SyncState.SENDING:
		_sync_state = SyncState.FAILED_OFFLINE
		_sync_message = "总控连接已断开，编队下发未确认（下次连接成功后将自动下发）"
		fleet_changed.emit()


func dispatch_current_formation(trigger_reason: String) -> Error:
	var ros_names := get_formation_ros_names()
	if _ros_client == null or not _ros_client.is_transport_connected():
		_active_request_seq += 1
		_sync_state = SyncState.FAILED_OFFLINE
		_sync_message = "未连接总控，暂未下发（连接成功后将自动下发）"
		fleet_changed.emit()
		return ERR_CONNECTION_ERROR

	_active_request_seq += 1
	var req_seq := _active_request_seq
	var req_gen := _ros_client.get_generation()

	var args := {
		"parameters": [
			{
				"name": AppDefaults.PARAM_GROUP_CAR_NAMES,
				"value": {
					"type": AppDefaults.ROS_PARAM_TYPE_STRING_ARRAY,
					"string_array_value": ros_names,
				},
			}
		]
	}

	_sync_state = SyncState.SENDING
	_sync_message = "正在下发 %s = [%s]（%s）..." % [
		AppDefaults.PARAM_GROUP_CAR_NAMES,
		", ".join(PackedStringArray(ros_names)),
		trigger_reason,
	]
	_emit_log("车队下发：%s -> %s = [%s]（%s）" % [
		AppDefaults.SERVICE_SET_PARAMETERS,
		AppDefaults.PARAM_GROUP_CAR_NAMES,
		", ".join(PackedStringArray(ros_names)),
		trigger_reason,
	])
	fleet_changed.emit()

	var names_copy := PackedStringArray(ros_names)
	var err := _ros_client.call_service(
		AppDefaults.SERVICE_SET_PARAMETERS,
		args,
		func(protocol_ok: bool, values: Variant) -> void:
			_on_set_parameters_response(req_seq, req_gen, names_copy, protocol_ok, values),
		AppDefaults.TYPE_SET_PARAMETERS
	)
	if err != OK:
		_sync_state = SyncState.FAILED_ROS
		_sync_message = "编队参数下发发送失败（错误码 %d）" % err
		_emit_log("车队下发失败：%s" % _sync_message)
		fleet_changed.emit()
	return err


func _on_set_parameters_response(
	req_seq: int,
	req_gen: int,
	sent_names: PackedStringArray,
	protocol_ok: bool,
	values: Variant
) -> void:
	# 隔离旧请求或旧连接代次的晚到回包
	if req_seq != _active_request_seq:
		return
	if _ros_client != null and req_gen != _ros_client.get_generation():
		return

	if not protocol_ok:
		var err_detail := str(values) if values != null and not str(values).is_empty() else "rosbridge 服务调用失败"
		_sync_state = SyncState.FAILED_ROS
		_sync_message = "编队下发失败：%s" % err_detail
		_emit_log("车队下发失败 [代次 #%d]：%s" % [req_gen, err_detail])
		fleet_changed.emit()
		return

	var param_ok := false
	var param_reason := ""
	if typeof(values) == TYPE_DICTIONARY:
		var d: Dictionary = values
		var results_val: Variant = d.get("results", null)
		if typeof(results_val) == TYPE_ARRAY and (results_val as Array).size() >= 1:
			var first_item: Variant = (results_val as Array)[0]
			if typeof(first_item) == TYPE_DICTIONARY:
				var r0: Dictionary = first_item
				param_ok = bool(r0.get("successful", false))
				param_reason = str(r0.get("reason", "")).strip_edges()

	if param_ok:
		_sync_state = SyncState.SYNCED
		_last_synced_names = sent_names
		_last_sync_wall_time = Time.get_time_string_from_system()
		_sync_message = "已生效：%s = [%s]（%s）" % [
			AppDefaults.PARAM_GROUP_CAR_NAMES,
			", ".join(sent_names),
			_last_sync_wall_time,
		]
		_emit_log("车队下发已生效 [代次 #%d]：%s = [%s]" % [req_gen, AppDefaults.PARAM_GROUP_CAR_NAMES, ", ".join(sent_names)])
	else:
		_sync_state = SyncState.FAILED_ROS
		var reason_txt := param_reason if not param_reason.is_empty() else "ROS 节点拒绝参数设置或响应格式异常"
		_sync_message = "编队下发被 ROS 拒绝：%s" % reason_txt
		_emit_log("车队下发被拒绝 [代次 #%d]：%s" % [req_gen, reason_txt])

	fleet_changed.emit()


func _save_to_store() -> void:
	if _settings_store != null:
		var mode_str := "single" if _control_mode == ControlMode.SINGLE else "formation"
		_settings_store.save_fleet_state(_vehicle_ids, _formation_ids, mode_str)


func _emit_log(msg: String) -> void:
	log_emitted.emit(msg)
