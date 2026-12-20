# ClassGuard Java 后端

## 运行

推荐从仓库根目录执行 `python deploy/prepare.py` 与 `docker compose up --build -d`。本机手工部署请先导入 `../database/classroom_security_init.sql`（全新库），已有库应按 `../database/migrations/` 版本升级。复制 `application-local.properties.example` 为 `application-local.properties` 后填入本地口令或通过外部环境变量配置。

| 环境变量 | 用途 |
|---|---|
| `CLASSROOM_DB_PASSWORD` | MySQL 应用账号密码 |
| `CLASSROOM_MQTT_BROKER` | 本机默认 `tcp://localhost:11883` |
| `CLASSROOM_MQTT_USERNAME` | 默认 `backend` |
| `CLASSROOM_MQTT_PASSWORD` | MQTT 后端账号密码 |
| `CLASSROOM_JWT_SECRET` | JWT 随机签名字符串，至少 32 字符 |
| `CLASSROOM_ADMIN_PASSWORD` | 新数据库首次管理员登录密码，10～20 字符 |

MySQL 应用账号默认为 `classroom_app`，授予当前业务库 SELECT/INSERT/UPDATE。首次启动管理员账号为 `admin`，已有账号跳过初始化。启动自检成功日志出现后再开始联调，API 端口开始监听可能早于 MQTT 完成连接。

```bash
mvn -B verify
mvn spring-boot:run
```

## 主要模块

- `controller`、`dto`：REST API 契约、参数校验及统一响应。
- `config`：JWT 鉴权、启动自检、MQTT 配置。
- `service/impl/DeviceServiceImpl`：随机指令 ID、持久化指令下发审计、同步 Future 等待。
- `service/impl/MqttMessageProcessor`：校验消息来源及字段、保存回执后唤醒请求。
- `service/impl/MqttServiceImpl`：Paho 关键消息先处理后确认，后端持久会话，重连重新确认订阅。
- `mapper`：MyBatis、告警与执行记录去重、命令上下文。

### 设计边界

`cmd_id` 为 `cmd-` 与 28 位随机十六进制字符，旧 ID 仍可查询。指令记录以 cmd_id 唯一；等待 Future 为本地 JVM 状态，下发上下文存入 `command_dispatches`。回执入库后标记完成，服务重启后的迟到回执也可查询持久化上下文。

告警按教室、设备、alarm_id 在 10 秒窗口内去重，并有联合唯一索引兜底。由于旧固件无 RTC/持久化启动标识，此方案仍会在窗口边缘或极短设备重启时产生歧义；工程当前为单后端实例。

详见 [V0.6 契约变更](../docs/api/变化说明-v0.6.md)。
