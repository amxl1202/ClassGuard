# 模拟联调工具

从根目录运行 `python tools/run_demo.py device 30`（遥测、烟雾告警、上下线）或 `python tools/run_demo.py full 45`（管理员 REST 指令、虚拟设备回执、执行历史）。读取根目录 `.env` 的凭据与端口，也支持环境变量覆盖，直接运行 JS 时需预先配置 `CLASSGUARD_DEVICE_PASSWORD`，全链路还需 `CLASSROOM_ADMIN_PASSWORD`。MQTT 账号默认 `dev-01`，REST 管理员默认 `admin`；二者权限分离。

模拟器使用 QoS0 data、QoS1 alarm/status/cmd_resp、retain status、LWT，遵循 V0.6 约定。两个工具占用同一虚拟设备编号，分开运行。运行结果只能用于软件闭环测试；真机执行状态必须另外验收。

独立测试部署可运行 `python tools/integration_smoke.py`（需预装 `paho-mqtt>=2.0`），该脚本会实际写入模拟告警与指令记录，验证上线、5 次指令往返、重复回执、超时迟到回执、告警去重与下线。
