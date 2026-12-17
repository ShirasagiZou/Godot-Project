class_name ParameterModule
extends RefCounted

## 车辆参数业务占位模块
## 测试版设备参数页为空：保留“先编辑再应用 / 离开保留草稿 / 重连读取远端值”的扩展边界，
## 在用户提供实际 ROS 参数接口前不发起伪造读写请求

var _remote_values: Dictionary = {}
var _local_draft: Dictionary = {}
var _last_loaded_generation: int = -1


func has_implemented_interfaces() -> bool:
	return false


func on_ros_connected(_generation: int) -> void:
	# 后续接入实际参数服务（如 /motion_node/get_parameters）后，在此触发读取远端实际值
	pass


func get_remote_values() -> Dictionary:
	return _remote_values.duplicate(true)


func get_local_draft() -> Dictionary:
	return _local_draft.duplicate(true)


func get_last_loaded_generation() -> int:
	return _last_loaded_generation
