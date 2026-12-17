class_name AppModels
extends RefCounted

enum ConnectionIntent {
	DISCONNECTED,
	CONNECT,
}

enum TransportState {
	DISCONNECTED,
	CONNECTING,
	CONNECTED,
	ERROR,
}

enum HeartbeatState {
	NONE,
	WAITING_FIRST,
	ALIVE,
	TIMEOUT,
}

enum DisplayConnectionStatus {
	DISCONNECTED,
	CONNECTING,
	WAITING_STATUS,
	ONLINE,
	STATUS_TIMEOUT,
	ERROR,
}

enum StopRequestStatus {
	IDLE,
	SENT,
	FAILED_NO_CONNECTION,
	FAILED_SEND,
}


class ConnectionConfig extends RefCounted:
	var host: String = AppDefaults.DEFAULT_HOST
	var port: int = AppDefaults.DEFAULT_PORT

	func _init(p_host: String = AppDefaults.DEFAULT_HOST, p_port: int = AppDefaults.DEFAULT_PORT) -> void:
		host = p_host.strip_edges()
		port = p_port

	func duplicate_config() -> ConnectionConfig:
		return ConnectionConfig.new(host, port)

	func build_ws_url() -> String:
		return "ws://%s:%d" % [host, port]

	func is_valid() -> bool:
		return is_valid_ipv4(host) and is_valid_port(port)

	func validation_error() -> String:
		if not is_valid_ipv4(host):
			return "IP 地址格式无效（仅支持 IPv4，如 192.168.1.100）"
		if not is_valid_port(port):
			return "端口号无效（范围 1～65535）"
		return ""

	static func is_valid_ipv4(text: String) -> bool:
		var s := text.strip_edges()
		var parts := s.split(".", true)
		if parts.size() != 4:
			return false
		for part in parts:
			if part.is_empty() or part.length() > 3:
				return false
			for i in range(part.length()):
				var c := part.unicode_at(i)
				if c < 48 or c > 57:
					return false
			if part.length() > 1 and part.begins_with("0"):
				return false
			var num := int(part)
			if num < 0 or num > 255:
				return false
		return true

	static func is_valid_port(p: int) -> bool:
		return p >= 1 and p <= 65535


class TwistCommand extends RefCounted:
	var linear_x: float = 0.0
	var linear_y: float = 0.0
	var linear_z: float = 0.0
	var angular_x: float = 0.0
	var angular_y: float = 0.0
	var angular_z: float = 0.0

	func _init(
		lx: float = 0.0,
		ly: float = 0.0,
		lz: float = 0.0,
		ax: float = 0.0,
		ay: float = 0.0,
		az: float = 0.0
	) -> void:
		linear_x = lx
		linear_y = ly
		linear_z = lz
		angular_x = ax
		angular_y = ay
		angular_z = az

	static func zero() -> TwistCommand:
		return TwistCommand.new(0.0, 0.0, 0.0, 0.0, 0.0, 0.0)

	func is_all_zero() -> bool:
		return (
			linear_x == 0.0
			and linear_y == 0.0
			and linear_z == 0.0
			and angular_x == 0.0
			and angular_y == 0.0
			and angular_z == 0.0
		)

	func to_ros_dict() -> Dictionary:
		return {
			"linear": {"x": linear_x, "y": linear_y, "z": linear_z},
			"angular": {"x": angular_x, "y": angular_y, "z": angular_z},
		}

	func duplicate_cmd() -> TwistCommand:
		return TwistCommand.new(linear_x, linear_y, linear_z, angular_x, angular_y, angular_z)


class PlcStatus extends RefCounted:
	## 严格保留 motion_interface/msg/PlcStatus 全部 20 个字段与数组顺序
	var wheel_dist: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var wheel_vel: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var wheel_cur: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var wheel_torque: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var slip_ratio: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var slip_ratio_avg: float = 0.0

	var body_vx: float = 0.0
	var body_vy: float = 0.0
	var body_wz: float = 0.0
	var odo_x: float = 0.0
	var odo_y: float = 0.0
	var odo_theta: float = 0.0

	var bus_voltage: float = 0.0
	var bus_current: float = 0.0
	var soc: float = 0.0

	var status_word: int = 0
	var error_code: int = 0
	var plc_counter: int = 0

	var din: Array[bool] = []
	var ain: PackedFloat32Array = PackedFloat32Array()

	func _init() -> void:
		din.resize(16)
		din.fill(false)
		ain.resize(8)
		ain.fill(0.0)

	static func from_ros_dict(data: Variant) -> PlcStatus:
		if typeof(data) != TYPE_DICTIONARY:
			return null
		var d: Dictionary = data
		var status := PlcStatus.new()

		var wd := _parse_float64_array(d, "wheel_dist", 4)
		if wd.is_empty():
			return null
		status.wheel_dist = wd

		var wv := _parse_float64_array(d, "wheel_vel", 4)
		if wv.is_empty():
			return null
		status.wheel_vel = wv

		var wc := _parse_float64_array(d, "wheel_cur", 4)
		if wc.is_empty():
			return null
		status.wheel_cur = wc

		var wt := _parse_float64_array(d, "wheel_torque", 4)
		if wt.is_empty():
			return null
		status.wheel_torque = wt

		var sr := _parse_float32_array(d, "slip_ratio", 4)
		if sr.is_empty():
			return null
		status.slip_ratio = sr

		var sra: Variant = _parse_float(d, "slip_ratio_avg")
		if sra == null:
			return null
		status.slip_ratio_avg = float(sra)

		var bvx: Variant = _parse_float(d, "body_vx")
		var bvy: Variant = _parse_float(d, "body_vy")
		var bwz: Variant = _parse_float(d, "body_wz")
		var ox: Variant = _parse_float(d, "odo_x")
		var oy: Variant = _parse_float(d, "odo_y")
		var ot: Variant = _parse_float(d, "odo_theta")
		var bv: Variant = _parse_float(d, "bus_voltage")
		var bc: Variant = _parse_float(d, "bus_current")
		var s: Variant = _parse_float(d, "soc")
		if (
			bvx == null or bvy == null or bwz == null
			or ox == null or oy == null or ot == null
			or bv == null or bc == null or s == null
		):
			return null
		status.body_vx = float(bvx)
		status.body_vy = float(bvy)
		status.body_wz = float(bwz)
		status.odo_x = float(ox)
		status.odo_y = float(oy)
		status.odo_theta = float(ot)
		status.bus_voltage = float(bv)
		status.bus_current = float(bc)
		status.soc = float(s)

		var sw := _parse_uint(d, "status_word", 65535)
		var ec := _parse_uint(d, "error_code", 4294967295)
		var pc := _parse_uint(d, "plc_counter", 4294967295)
		if sw < 0 or ec < 0 or pc < 0:
			return null
		status.status_word = sw
		status.error_code = ec
		status.plc_counter = pc

		var din_arr := _parse_bool_array(d, "din", 16)
		if din_arr.is_empty():
			return null
		status.din = din_arr

		var ain_arr := _parse_float32_array(d, "ain", 8)
		if ain_arr.is_empty():
			return null
		status.ain = ain_arr

		return status

	static func _is_valid_number(v: Variant) -> bool:
		var t := typeof(v)
		if t == TYPE_INT:
			return true
		if t == TYPE_FLOAT:
			return not is_nan(v) and not is_inf(v)
		return false

	static func _parse_float(d: Dictionary, key: String) -> Variant:
		if not d.has(key):
			return null
		var v: Variant = d[key]
		if not _is_valid_number(v):
			return null
		return float(v)

	static func _parse_uint(d: Dictionary, key: String, max_val: int) -> int:
		if not d.has(key):
			return -1
		var v: Variant = d[key]
		if not _is_valid_number(v):
			return -1
		var f := float(v)
		if f < 0.0 or f > float(max_val) or floor(f) != f:
			return -1
		return int(f)

	static func _parse_float64_array(d: Dictionary, key: String, expected_len: int) -> PackedFloat64Array:
		var out := PackedFloat64Array()
		if not d.has(key) or typeof(d[key]) != TYPE_ARRAY:
			return out
		var arr: Array = d[key]
		if arr.size() != expected_len:
			return out
		out.resize(expected_len)
		for i in range(expected_len):
			if not _is_valid_number(arr[i]):
				return PackedFloat64Array()
			out[i] = float(arr[i])
		return out

	static func _parse_float32_array(d: Dictionary, key: String, expected_len: int) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		if not d.has(key) or typeof(d[key]) != TYPE_ARRAY:
			return out
		var arr: Array = d[key]
		if arr.size() != expected_len:
			return out
		out.resize(expected_len)
		for i in range(expected_len):
			if not _is_valid_number(arr[i]):
				return PackedFloat32Array()
			out[i] = float(arr[i])
		return out

	static func _parse_bool_array(d: Dictionary, key: String, expected_len: int) -> Array[bool]:
		var out: Array[bool] = []
		if not d.has(key) or typeof(d[key]) != TYPE_ARRAY:
			return out
		var arr: Array = d[key]
		if arr.size() != expected_len:
			return out
		for i in range(expected_len):
			if typeof(arr[i]) != TYPE_BOOL:
				var empty: Array[bool] = []
				return empty
			out.append(bool(arr[i]))
		return out


class StatusObservation extends RefCounted:
	var has_data: bool = false
	var is_stale: bool = false
	var status: PlcStatus = null
	var received_mono_ms: int = -1
	var received_wall_time: String = ""

	func clear() -> void:
		has_data = false
		is_stale = false
		status = null
		received_mono_ms = -1
		received_wall_time = ""


class GamepadSnapshot extends RefCounted:
	var connected: bool = false
	var device_id: int = -1
	var device_name: String = ""
	var device_guid: String = ""
	var input_valid: bool = false

	## 已应用死区后的摇杆值 [-1.0, 1.0]；Y 保留 Android/Godot 上负下正
	var lx: float = 0.0
	var ly: float = 0.0
	var rx: float = 0.0
	var ry: float = 0.0

	## 扳机行程 [0.0, 1.0]
	var lt: float = 0.0
	var rt: float = 0.0

	## 按键瞬时状态（JoyButton -> bool），支持多键同时按下显示
	var buttons: Dictionary = {}
	## 原始轴与原始按键状态，供 G8 SE 真机核验
	var raw_axes: Dictionary = {}

	func trigger_scale() -> float:
		return clampf(rt, 0.0, 1.0) * AppDefaults.TRIGGER_SCALE_MAX

	func clear_inputs() -> void:
		input_valid = false
		lx = 0.0
		ly = 0.0
		rx = 0.0
		ry = 0.0
		lt = 0.0
		rt = 0.0
		buttons.clear()
		raw_axes.clear()

	func clear_all() -> void:
		connected = false
		device_id = -1
		device_name = ""
		device_guid = ""
		clear_inputs()

	func duplicate_snapshot() -> GamepadSnapshot:
		var copy := GamepadSnapshot.new()
		copy.connected = connected
		copy.device_id = device_id
		copy.device_name = device_name
		copy.device_guid = device_guid
		copy.input_valid = input_valid
		copy.lx = lx
		copy.ly = ly
		copy.rx = rx
		copy.ry = ry
		copy.lt = lt
		copy.rt = rt
		copy.buttons = buttons.duplicate()
		copy.raw_axes = raw_axes.duplicate()
		return copy


class MotionState extends RefCounted:
	var enabled: bool = false
	var is_transmitting: bool = false
	var last_command: TwistCommand = TwistCommand.zero()
	var last_send_mono_ms: int = -1
	var send_count: int = 0
	var stop_status: StopRequestStatus = StopRequestStatus.IDLE
	var stop_reason: String = ""
	var stop_detail: String = "尚未触发停车请求"
	var last_stop_mono_ms: int = -1


static func display_status_label(status: DisplayConnectionStatus) -> String:
	match status:
		DisplayConnectionStatus.DISCONNECTED:
			return "未连接"
		DisplayConnectionStatus.CONNECTING:
			return "连接中"
		DisplayConnectionStatus.WAITING_STATUS:
			return "已连接，等待状态"
		DisplayConnectionStatus.ONLINE:
			return "在线"
		DisplayConnectionStatus.STATUS_TIMEOUT:
			return "状态超时"
		DisplayConnectionStatus.ERROR:
			return "连接错误"
	return "未知"


static func stop_status_label(status: StopRequestStatus) -> String:
	match status:
		StopRequestStatus.IDLE:
			return "无"
		StopRequestStatus.SENT:
			return "已发送停车请求（等待 ROS 执行）"
		StopRequestStatus.FAILED_NO_CONNECTION:
			return "通信不可用，未发送停车请求"
		StopRequestStatus.FAILED_SEND:
			return "停车请求发送失败"
	return "未知"
