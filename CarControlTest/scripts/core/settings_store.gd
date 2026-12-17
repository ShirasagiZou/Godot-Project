class_name SettingsStore
extends RefCounted

const SECTION_CONNECTION := "connection"
const KEY_HOST := "host"
const KEY_PORT := "port"

const SECTION_FLEET := "fleet"
const KEY_VEHICLE_IDS := "vehicle_ids"
const KEY_FORMATION_IDS := "formation_ids"
const KEY_CONTROL_MODE := "control_mode"

var _file_path: String


func _init(file_path: String = AppDefaults.SETTINGS_PATH) -> void:
	_file_path = file_path


func load_connection_config() -> AppModels.ConnectionConfig:
	var cfg := ConfigFile.new()
	var err := cfg.load(_file_path)
	if err != OK:
		return AppModels.ConnectionConfig.new(AppDefaults.DEFAULT_HOST, AppDefaults.DEFAULT_PORT)

	var host := str(cfg.get_value(SECTION_CONNECTION, KEY_HOST, AppDefaults.DEFAULT_HOST)).strip_edges()
	var port_val: Variant = cfg.get_value(SECTION_CONNECTION, KEY_PORT, AppDefaults.DEFAULT_PORT)
	var port := int(port_val) if (typeof(port_val) == TYPE_INT or typeof(port_val) == TYPE_FLOAT) else AppDefaults.DEFAULT_PORT

	var loaded := AppModels.ConnectionConfig.new(host, port)
	if not loaded.is_valid():
		return AppModels.ConnectionConfig.new(AppDefaults.DEFAULT_HOST, AppDefaults.DEFAULT_PORT)
	return loaded


func save_connection_config(config: AppModels.ConnectionConfig) -> Error:
	if config == null or not config.is_valid():
		return ERR_INVALID_PARAMETER
	var cfg := ConfigFile.new()
	# 保留未来可能添加的其他配置节
	cfg.load(_file_path)
	cfg.set_value(SECTION_CONNECTION, KEY_HOST, config.host.strip_edges())
	cfg.set_value(SECTION_CONNECTION, KEY_PORT, config.port)
	return cfg.save(_file_path)


func load_fleet_state() -> Dictionary:
	var default_vehicles: Array[int] = [1]
	var default_formation: Array[int] = [1]
	var cfg := ConfigFile.new()
	if cfg.load(_file_path) != OK:
		return {
			"vehicle_ids": default_vehicles,
			"formation_ids": default_formation,
			"control_mode": "formation",
		}

	var raw_v: Variant = cfg.get_value(SECTION_FLEET, KEY_VEHICLE_IDS, [1])
	var raw_f: Variant = cfg.get_value(SECTION_FLEET, KEY_FORMATION_IDS, [1])
	var raw_mode := str(cfg.get_value(SECTION_FLEET, KEY_CONTROL_MODE, "formation")).strip_edges().to_lower()
	if raw_mode != "single":
		raw_mode = "formation"

	var vehicles := _sanitize_positive_int_array(raw_v)
	if not vehicles.has(1):
		vehicles.append(1)
	vehicles.sort()

	var formation_raw := _sanitize_positive_int_array(raw_f)
	var formation: Array[int] = []
	for vid in formation_raw:
		if vehicles.has(vid):
			formation.append(vid)
	if formation.is_empty():
		formation.append(1)
	formation.sort()

	return {
		"vehicle_ids": vehicles,
		"formation_ids": formation,
		"control_mode": raw_mode,
	}


func save_fleet_state(vehicle_ids: Array[int], formation_ids: Array[int], control_mode: String = "formation") -> Error:
	var vehicles := _sanitize_positive_int_array(vehicle_ids)
	if not vehicles.has(1):
		vehicles.append(1)
	vehicles.sort()

	var formation: Array[int] = []
	for vid in _sanitize_positive_int_array(formation_ids):
		if vehicles.has(vid):
			formation.append(vid)
	if formation.is_empty():
		formation.append(1)
	formation.sort()

	var mode_clean := "single" if control_mode == "single" else "formation"

	var cfg := ConfigFile.new()
	cfg.load(_file_path)
	cfg.set_value(SECTION_FLEET, KEY_VEHICLE_IDS, PackedInt32Array(vehicles))
	cfg.set_value(SECTION_FLEET, KEY_FORMATION_IDS, PackedInt32Array(formation))
	cfg.set_value(SECTION_FLEET, KEY_CONTROL_MODE, mode_clean)
	return cfg.save(_file_path)


func _sanitize_positive_int_array(raw: Variant) -> Array[int]:
	var out: Array[int] = []
	var seen: Dictionary = {}
	if typeof(raw) != TYPE_ARRAY and typeof(raw) != TYPE_PACKED_INT32_ARRAY:
		return out
	for item in raw:
		var t := typeof(item)
		if t != TYPE_INT and t != TYPE_FLOAT:
			continue
		var v := int(item)
		if v >= 1 and not seen.has(v):
			seen[v] = true
			out.append(v)
	out.sort()
	return out
