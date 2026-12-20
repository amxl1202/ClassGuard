# RK2206 正式安防设备模块

基于实习资料中的 `烧录/intelligent_classroom_security`，使用与 APP、后端一致的 `classroom/{cid}/device/{did}/{msg_type}` 主题。原智慧农业例程改造版对应 `agriculture/agri-01` 协议，作为历史实验资料保存在原实习目录。

## 编译与配置

此目录是 OpenHarmony LiteOS-M 应用模块，需要原厂 RK2206 源码树（`isoftstone-rk2206` 产品），不是完整独立 SDK。复制 `include/app_local_config.h.example` 为 `include/app_local_config.h`，填写 Wi-Fi、服务器地址、MQTT 端口（默认 11883）、设备账号 `dev-01` 与 `.env` 的 `CLASSGUARD_DEVICE_PASSWORD`。`app_config.h` 保留教室、设备、引脚及传感器配置。

将整个目录加入厂商 SDK 对应应用路径（以 SDK 的构建入口为准），使用 SDK 原构建流程 `hb build -f`，生成 `Firmware.img` 与对应 loader 并按硬件工具流程烧录。每块板卡须使用唯一 MAC 地址。

现有默认配置采用 E10 套件可用的 ADC、门禁等效继电器、PWM 通风和 LCD；红外、门磁、蜂鸣器及告警灯的硬件开关仍按实际接线选择。软件上报或模拟状态不构成实际传感器验收证据。

## 本次修正

- 连接地址和口令外置；TCP 端口与统一部署一致。
- 保留 MQTT v1.2 安防报文，将告警计数从 4 位滚动改为完整 32 位计数。后端按教室、设备与 alarm_id 做时间窗口去重。
- 补齐 24/32 像素 LCD 字库，使用完整三字节 UTF-8 键，解决前两字节碰撞。生成工具位于 `tools/generate_font.py`（需要 Python Pillow 及 OFL 许可的 Noto Sans SC 字体，本次使用本机该字体）。生成表已随源码交付，构建固件无需 Python 字体生成步骤。字体许可见 `FONT-LICENSE.txt`。

硬件编译、烧录、真实传感器标定与 LCD 实际显示仍需完整 SDK 与设备验证。
