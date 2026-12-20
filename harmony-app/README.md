# 智能教室安防系统 · 鸿蒙 APP

ArkTS / ArkUI Stage 模型，原工程使用 HarmonyOS 6.1.0(23)、target 26.0.0。实时状态经 MQTT over WebSocket 订阅，认证、查询及控制统一调用 Spring Boot REST API。

## 运行

1. 在 DevEco Studio 打开当前 `harmony-app/` 目录，安装原工程 SDK、同步 oh-package 依赖。
2. 将 `entry/src/main/ets/common/LocalConfig.ets.example` 复制为同目录 `LocalConfig.ets`，填写主机地址、REST 和 WebSocket 端口，以及 `.env` 中 `CLASSGUARD_APP_PASSWORD`（MQTT 用户 `app`）。
3. 使用真机或模拟器，服务器需允许其访问；默认部署只绑定回环地址，局域网接入见 [部署指南](../deploy/README.md)。
4. DevEco 自动签名后 Run。登录账号 `admin` 的初始密码在 `.env` 中生成。普通用户可由管理员发放邀请码注册。

真实 MQTT 口令及签名配置属于开发环境，本地配置文件不得提交。

## 模块说明

- `MqttService`：轻量 WebSocket/MQTT 编解码、订阅、心跳及重连。
- `HttpService`：REST 统一响应解析及会话错误处理。
- `CommandService`：控制指令统一入口，根据真正回执刷新状态。
- `pages`：登录注册、安防总览、告警、设备、历史及个人中心。

服务端 MQTT ACL 将 APP 账户限制为订阅，控制命令经 REST 权限校验后发布。可通过设备模拟器与真实后端进行软件联调。
