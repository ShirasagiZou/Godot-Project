class_name AppDefaults
extends RefCounted

## 默认连接配置（统一维护入口）
const DEFAULT_HOST: String = "192.168.1.100"
const DEFAULT_PORT: int = 9090

## 默认 ROS 2 话题与消息类型（无 namespace 时使用根话题名）
const NODE_MOTION: String = "motion_node"
const TOPIC_CMD_VEL: String = "/cmd_vel"
const TYPE_TWIST: String = "geometry_msgs/msg/Twist"
const TOPIC_CAR_STATUS: String = "/car_status"
const TYPE_PLC_STATUS: String = "motion_interface/msg/PlcStatus"

## 车队管理 ROS 2 参数服务契约
const NODE_GROUP_CAR_CONTROL: String = "group_car_control"
const SERVICE_SET_PARAMETERS: String = "/group_car_control/set_parameters"
const TYPE_SET_PARAMETERS: String = "rcl_interfaces/srv/SetParameters"
const PARAM_GROUP_CAR_NAMES: String = "group_car_names"
const ROS_PARAM_TYPE_STRING_ARRAY: int = 9

## 超时与周期（毫秒，基于本机单调时钟）
const CONNECT_TIMEOUT_MS: int = 5000
const FIRST_STATUS_TIMEOUT_MS: int = 2000
const HEARTBEAT_TIMEOUT_MS: int = 1000
const MOTION_SEND_INTERVAL_MS: int = 100 # 10 Hz

## 手柄映射默认参数
const DEFAULT_DEADZONE: float = 0.05
const TRIGGER_SCALE_MAX: float = 10.0

## 本地配置文件路径
const SETTINGS_PATH: String = "user://car_control_settings.cfg"

## 四轮索引名称（严格按文档顺序：0=左前、1=右前、2=左后、3=右后）
const WHEEL_NAMES: Array[String] = ["左前", "右前", "左后", "右后"]
