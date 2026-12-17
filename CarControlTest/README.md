# CarControlTest（Godot 4.7 地坪车控制终端）

基于 `docs/需求与架构讨论.md` 与 `docs/测试版UI与交互需求.md` 使用 **Godot 4.7 (GDScript)** 实现的 Android 横屏测试版应用，面向 **Xiaomi 2409BRN2CC (Android 15 / API 35)** + **盖世小鸡 G8 SE (Type-C)** + **Ubuntu 22.04 / ROS 2 Humble / `rosbridge_server`**。

---

## 1. 模块划分与文件说明

| 职责 | 路径 | 说明 |
| --- | --- | --- |
| 默认参数与契约入口 | `scripts/core/app_defaults.gd` | 统一维护默认 IP/端口（`192.168.1.100:9090`）、话题名（`/cmd_vel`、`/car_status`）、超时（连接 5s / 首包 2s / 心跳 1s）、10 Hz 发送周期与 0.05 死区 |
| 数据模型与校验 | `scripts/core/models.gd` | IPv4/Port 校验、`TwistCommand`、`PlcStatus`（严格校验全部 20 个字段与数组长度/无符号整数范围）、`GamepadSnapshot`、`MotionState` |
| 本地配置持久化 | `scripts/core/settings_store.gd` | 使用 Godot `ConfigFile` 读写 `user://car_control_settings.cfg`（Android 覆盖安装更新时保留数据） |
| rosbridge 协议与会话 | `scripts/ros/rosbridge_protocol.gd`<br>`scripts/ros/ros_transport.gd`<br>`scripts/ros/ros_client.gd` | 基于内置 `WebSocketPeer` 实现 JSON 编解码、连接代次隔离（防止旧连接回包污染）、`car_status` 本机单调时钟心跳、共享话题引用计数订阅及 Service 扩展入口 |
| 手柄采集与映射 | `scripts/input/gamepad_manager.gd` | 采集物理手柄摇杆/扳机/按键（含多键同时按下、0.05 死区、MENU 按下边沿防长按重复、掉线检测）；独立于 UI 页签 |
| 单车运动业务 | `scripts/control/motion_controller.gd` | 唯一维护控制使能状态与 10 Hz 周期发送；提供独立停车入口（立即向 `/cmd_vel` 发送六分量全零 `Twist`，不受使能关闭或手柄断开限制）；不向 UI 暴露运动触发接口 |
| 参数业务占位 | `scripts/control/parameter_module.gd` | 预留后续“重连读取远端值 / 本地编辑留草稿 / 点击应用统一提交”的扩展边界，测试版不伪造读写 |
| 全局协调器 (Autoload) | `scripts/control/app_controller.gd` | 协调启动单次连接、主循环轮询、阻止手柄误触 UI 焦点导航，以及前后台/失焦/锁屏生命周期 |
| 四页签横屏 UI | `scenes/main.tscn`<br>`scenes/tabs/*.tscn`<br>`scripts/ui/*.gd` | 按顺序提供 `通讯配置 / 设备参数 / 设备状态 / 手柄测试` 四页签；支持安全区适配（避让挖孔屏/手势条）与 `GamepadVisualizer` 矢量手柄图示 |
| 中文字体主题 | `ui/theme/app_theme.tres` | 通过 `SystemFont` 回退链（`MiSans / Noto Sans CJK SC / Microsoft YaHei`）确保小米 Android 15 与 Windows 桌面均正常渲染中文，无需额外打入大体积字库 |
| 自动化验证测试 | `tests/run_tests.gd` | 无头自动化测试套件（Mock 传输 + 场景/UI 加载验证） |

---

## 2. 结合 Godot 特性的关键实现说明

1. **内置 `WebSocketPeer` 与连接代次隔离**：无需第三方网络插件，Windows 桌面调试与 Android 真机共用同一套通信代码；每次重连递增代次，彻底隔离旧连接回调与状态，严格禁止自动重连。
2. **阻止物理手柄劫持 Godot GUI 焦点**：`AppController._input()` 在采集完 `InputEventJoypadMotion` / `InputEventJoypadButton` 后主动调用 `get_viewport().set_input_as_handled()`，避免推摇杆或按 A/B 键时误操作界面按钮。
3. **纯 Godot 方案 2（切后台/失焦/锁屏立即停车，不主动断连）**：监听 `NOTIFICATION_APPLICATION_PAUSED`、`NOTIFICATION_APPLICATION_FOCUS_OUT`、`NOTIFICATION_WM_WINDOW_FOCUS_OUT`，立即关闭控制使能、清零输入快照并立即向 `/cmd_vel` 发送且 `poll()` 刷出全零 `Twist`，不主动关闭 WebSocket。短时切后台可保持会话；若系统后台回收导致连接断开，回前台后显示断连并等待用户手动连接，且保持控制未使能，需重新按物理 `MENU` 开启。
4. **横屏与前台常亮**：`project.godot` 已配置 `display/window/handheld/orientation=4`（`sensor_landscape`，支持左右横屏旋转且禁止竖屏）和 `display/window/energy_saving/keep_screen_on=true`，并在前后台切换时同步更新屏幕常亮状态；用户手动按电源键锁屏仍正常触发停车流程。

---

## 3. 运行与测试

### 3.1 在 Godot 编辑器中预览
1. 使用 **Godot 4.7.x** 打开项目目录 `project.godot`。
2. 直接点击运行（F5）即可在桌面横屏窗口中预览全部四页签，并可直接接入 USB 手柄验证“手柄测试”页签及本地 `rosbridge_server` 联调。

### 3.2 运行无头自动化测试
在项目根目录运行（将路径替换为本机 Godot 控制台程序路径）：

```powershell
& "C:/Software/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe" --headless --path . --script res://tests/run_tests.gd
```

测试覆盖：配置持久化与 IPv4/Port 校验、20 字段 `PlcStatus` 严格解析、连接超时不自动重试、`car_status` 心跳（含相同载荷与未递增 `plc_counter` 刷新、首包 2s / 后续 1s 超时保活、代次隔离）、手柄死区/映射/多键/MENU 防重、10 Hz 周期发送、关闭使能/手柄掉线/切后台立即全零停车、四页签加载与状态页空/实时/过期渲染。

---

## 4. 导出 Android APK（针对 Xiaomi 2409BRN2CC / Android 15）

在 Godot 编辑器中进入 **项目 → 导出 → 添加 → Android**，按以下参数配置：

1. **架构（Architectures）**：勾选 `arm64-v8a`（目标小米真机为 64 位架构；如需兼容旧机可同时勾选 `armeabi-v7a`）。
2. **包名与版本（Package）**：
   - `Unique Name`：正式内部发布前确定固定包名（如 `com.company.carcontrol`），后续更新保持不变并递增 `Version Code`。
   - `Name`：`地坪车控制`（或正式应用名称）。
3. **SDK 版本（Gradle Build / Export）**：
   - `Min SDK`：`24`
   - `Target SDK`：`35`（对应 Android 15）
4. **屏幕方向（Screen）**：
   - 勾选 `Support Landscape` / `Sensor Landscape`（与 `project.godot` 的 `orientation=4` 一致），取消勾选竖屏。
5. **权限（Permissions）**：
   - 勾选 `INTERNET`
   - 勾选 `ACCESS_NETWORK_STATE`
6. **签名（Keystore）**：
   - 内部长期手动覆盖更新时，请使用固定的正式 Release Keystore 签名，确保覆盖安装保留 `user://car_control_settings.cfg` 中已保存的 IP 和端口。
7. **小米手机 ADB 安装提示**：
   - 如遇 `INSTALL_FAILED_USER_RESTRICTED`，请在手机“开发者选项”中同时开启 **USB 调试** 与 **USB 安装**，或直接将生成的 `.apk` 拷贝至手机本地手动安装。

---

## 5. 真机与 ROS 2 联调待核验项

以下硬件与部署细节需在实际接入 PC 与盖世小鸡 G8 SE 后核对：
- PC 端 `rosbridge_server` 实际 IP、端口（默认 `ws://192.168.1.100:9090`）及 ROS 2 Humble QoS 兼容性；若部署使用 namespace/remap，请在 `scripts/core/app_defaults.gd` 修改 `TOPIC_CMD_VEL` / `TOPIC_CAR_STATUS`。
- 盖世小鸡 G8 SE 在小米 Android 15 上的实际摇杆正方向（当前保留 Android/Godot 上负下正）、右扳机行程及 `MENU` 键映射（可在“手柄测试”页直接观察）。
- `status_word` 位定义、`error_code` 对照表、`ain` 单位以及后续具体车辆参数/Service/Action 接口契约。
