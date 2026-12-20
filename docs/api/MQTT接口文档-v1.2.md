# 智能教室安防系统 MQTT 接口文档

| 项 | 值 |
|---|---|
| 版本 | v1.2 |
| 日期 | 2026-09-15 |
| 状态 | 冻结版（2026-09-15） |
| 适用范围 | 南向设备端（小凌派 RK2206）、鸿蒙 APP 端、Java 后端、联调工具（MQTTX） |

## 1. 概述

本文档是南向设备端、鸿蒙 APP 端与 Java 后端之间的 MQTT 通信契约，是三方开发与联调的唯一依据。接口变更必须同步通知全体开发成员并升级版本号（如 v1.2、v2.0）。系统按多教室架构预留：所有主题与消息均携带教室编号，本期固定部署单教室。

## 2. 接入约定

- Broker：EMQX 5.x（选型已确认，见《系统设计说明书（第8组）》V1.6 §2.2），部署于本电脑；地址与端口待定（建议标准端口 1883），D1 联调日填写。
- 认证：用户名/密码；无 TLS，仅限校园内网可信环境使用（本期明确不做 TLS）。
- ClientID 规则（必须全局唯一，重复会互踢）：设备端 `dev-{设备编号}`；APP 端 `app-{用户标识}`；后端 `backend-service`。
- WiFi 层：每块板卡 MAC 地址必须唯一（多板共用热点时尤其注意）。
- KeepAlive 60s；Clean Session true。

账号规划：

| 账号 | 用途 | 密码 |
|---|---|---|
| dev-01 | 1 号板卡 | 待定（D1 联调日填写） |
| dev-02… | 预留多板 | 待定 |
| app | APP 端（仅订阅：数据/状态/告警/回执展示；不发布任何主题） | 待定 |
| backend | Java 后端服务 | 待定 |

ACL 建议（broker 配置）：设备账号仅可发布与订阅自己的主题（见第 3 节）；app 账号仅可订阅 `classroom/{cid}/device/+/#`，不可发布；backend 账号可订阅全部主题并发布 cmd 主题。

## 3. 主题规划

占位符约定：`{cid}` = 教室编号（本期固定 `c101`）；`{did}` = 设备编号（如 `dev-01`）。

| 主题 | 方向 | 发布者 | 订阅者 | QoS | retain |
|---|---|---|---|---|---|
| `classroom/{cid}/device/{did}/data` | 传感器数据上报 | 设备 | APP、后端 | 0 | 否 |
| `classroom/{cid}/device/{did}/status` | 设备状态与在线状态 | 设备（online=true）；broker 代发 LWT（online=false） | APP、后端 | 1 | 是 |
| `classroom/{cid}/device/{did}/alarm` | 告警事件 | 设备 | APP、后端 | 1 | 否 |
| `classroom/{cid}/device/{did}/cmd` | 控制指令下发 | 后端 | 设备 | 1 | 否 |
| `classroom/{cid}/device/{did}/cmd_resp` | 指令执行回执 | 设备 | APP、后端 | 1 | 否 |

订阅关系：设备订阅 `classroom/{cid}/device/{did}/cmd`；APP 订阅 `classroom/{cid}/device/{did}/#`（仅接收，不发布）；后端订阅 `classroom/+/device/+/#` 并发布 cmd。

## 4. 消息公共约定

- 所有消息为 UTF-8 JSON 单对象。顶层公共字段：

| 字段 | 类型 | 说明 |
|---|---|---|
| v | number | 协议版本，当前为 1 |
| classroom_id | string | 教室编号，本期固定 `c101` |
| device_id | string | 设备编号 |
| seq | number | 设备自增序号（每次开机从 0 重新计数），用于排序与排重辅助；LWT 消息无 seq |
| msg_type | string | data / status / alarm / cmd / cmd_resp |

- 时间约定：设备端无 RTC，所有消息不携带绝对时间。告警时间与历史记录时间一律以后端接收时间为准，APP 展示时间使用后端返回值。
- 唯一标识：`cmd_id` 由后端生成（建议 `cmd-YYYYMMDD-四位序号`，后端从 JWT 解析 `issued_by` 填入信封）；`alarm_id` 由设备生成（建议 `alarm-YYYYMMDD-四位序号`）；两者用于幂等与去重。
- 状态时序：APP 与后端对 `status`/`cmd_resp` 中的执行器状态一律按“后到覆盖”处理（以最新到达消息为准）；LWT 消息无 seq，不参与时序比较。

## 5. data —— 传感器数据上报

周期 2 秒固定上报；门磁、红外状态变化时立即额外上报一帧。

```json
{
  "v": 1,
  "classroom_id": "c101",
  "device_id": "dev-01",
  "seq": 123,
  "msg_type": "data",
  "smoke": 12.5,
  "pir": "none",
  "door": "closed",
  "work_mode": "armed"
}
```

| 字段 | 类型 | 取值 | 说明 |
|---|---|---|---|
| smoke | number | 0~100 | 烟雾浓度相对值（%），ADC 换算 |
| pir | string | person / none | 人体红外：有人 / 无人 |
| door | string | open / closed | 门磁：开启 / 闭合 |
| work_mode | string | armed / disarmed | 当前布防 / 撤防模式 |

## 6. status —— 设备状态上报与在线检测

触发时机：① MQTT 连接建立后立即发布一条（online=true）；② 任一执行器状态或工作模式变化时；③ 设备异常掉线时由 broker 代发 LWT（online=false）。

```json
{
  "v": 1,
  "classroom_id": "c101",
  "device_id": "dev-01",
  "seq": 124,
  "msg_type": "status",
  "online": true,
  "work_mode": "armed",
  "actuators": {
    "door_lock": "locked",
    "buzzer": "off",
    "alarm_light": "off",
    "ventilation": "off"
  }
}
```

LWT 消息（broker 代发，无 seq）：

```json
{ "v": 1, "classroom_id": "c101", "device_id": "dev-01", "msg_type": "status", "online": false }
```

- actuator 取值：door_lock = locked/unlocked；buzzer = on/off；alarm_light = on/off；ventilation = on/off。
- status 主题 retain=true：后接入的订阅者（如 APP 重启后）立即获得最新设备状态。
- 设备重连后的固定动作：重新订阅 cmd 主题 → 立即发布 status（online=true）→ 恢复 data 周期上报。
- 明确边界：断网期间不缓存、不补传任何数据。

## 7. alarm —— 告警事件

触发规则（与需求 FR-05 一致）：

| 编号 | 条件 | 设备本地动作与上报 |
|---|---|---|
| R1 | smoke > 阈值（默认 30%，任意模式） | 本地蜂鸣器+告警灯启动，自动开通风，上报 smoke 告警 |
| R2 | 布防状态下 pir=person | 上报 intrusion 告警 |
| R3 | 布防状态下 door=open | 上报 break_in 告警 |
| R4 | 撤防状态下 pir/door 变化 | 仅随 data 上报，不产生告警 |

去抖与节流：烟雾需连续 3 个采样周期（约 6 秒）超阈值才判定告警；同一 type 的告警在冷却期 60 秒内不重复上报（不产生新 alarm_id）。冷却语义：冷却期 60 秒后若触发条件仍满足，则产生新 alarm_id 再次上报（持续告警按 60 秒周期重复提醒）；条件恢复后不再告警。

```json
{
  "v": 1,
  "classroom_id": "c101",
  "device_id": "dev-01",
  "seq": 130,
  "msg_type": "alarm",
  "alarm_id": "alarm-20260910-0001",
  "type": "smoke",
  "level": "critical",
  "detail": "烟雾浓度 35.2% 超过阈值 30%",
  "action_taken": ["buzzer_on", "alarm_light_on", "ventilation_on"]
}
```

| 字段 | 说明 |
|---|---|
| type | smoke / intrusion / break_in |
| level | critical（本期全部告警默认）/ warning（预留） |
| detail | 人类可读描述，APP 与后端直接展示或入库 |
| action_taken | 设备本地已自动执行的动作列表 |

## 8. cmd —— 控制指令下发（APP → 设备）

```json
{
  "v": 1,
  "classroom_id": "c101",
  "device_id": "dev-01",
  "msg_type": "cmd",
  "cmd_id": "cmd-20260910-0001",
  "issued_by": "user01",
  "command": "door_unlock",
  "paras": {}
}
```

字段说明：`issued_by` 由后端从 JWT 解析填入。

指令链路：APP 调用后端 REST 接口（POST /api/devices/{deviceId}/command，管理员权限），后端校验 JWT 与角色后生成 cmd_id 并以 backend 账号发布 cmd；APP 不直接发布 MQTT 指令，设备控制的权限校验收敛在后端（见 §12）。

指令表：

| command | paras | 作用 | 模式限制 |
|---|---|---|---|
| door_lock | 无 | 门禁上锁 | 无限制 |
| door_unlock | 无 | 门禁开锁（安全类） | 无限制 |
| alarm_silence | 无 | 消音：蜂鸣器与告警灯关闭（安全类） | 无限制 |
| alarm_light_on / alarm_light_off | 无 | 告警灯开 / 关 | 无限制 |
| ventilation_on / ventilation_off | 无 | 通风开 / 关 | 无限制 |
| set_mode | {"value": "armed"} 或 {"value": "disarmed"} | 布防 / 撤防切换 | 无限制 |

说明：工作模式只影响本地自动告警判定（第 7 节 R1~R4），不影响任何远程指令的执行；消音、开门等安全类指令在任何模式下均立即执行。

## 9. cmd_resp —— 指令执行回执（设备 → APP/后端）

指令执行完成后 1 秒内发布（对应性能要求“指令响应≤1s”）。

```json
{
  "v": 1,
  "classroom_id": "c101",
  "device_id": "dev-01",
  "seq": 131,
  "msg_type": "cmd_resp",
  "cmd_id": "cmd-20260910-0001",
  "result": "success",
  "reason": "",
  "state": {
    "door_lock": "unlocked",
    "buzzer": "off",
    "alarm_light": "off",
    "ventilation": "off"
  }
}
```

| 字段 | 说明 |
|---|---|
| result | success / fail / ignored |
| reason | fail 或 ignored 时的原因错误码（见第 10 节） |
| state | 执行后的最新执行器状态，结构与 status.actuators 一致 |

幂等规则：收到重复 cmd_id 时不重复执行，直接重发上次回执。
后端发布 cmd 后等待 cmd_resp 3 秒，超时向 APP 返回“设备未响应，请稍后重试”（HTTP 错误码 3002；覆盖设备断线场景）；APP 同时仍订阅 cmd_resp 刷新设备状态。

## 10. 错误码

| 码 | 含义 |
|---|---|
| E01 | 不支持的命令 |
| E02 | 参数非法 |
| E03 | 执行失败（硬件操作异常） |
| E04 | 设备忙（预留） |
| I01 | 忽略：当前无进行中的告警（执行消音时） |
| I02 | 忽略：预留 |

result=fail 时 reason 填 E0x；result=ignored 时 reason 填 I0x；均可附加英文补充说明。无法解析的 JSON 消息：设备直接丢弃并记录串口日志，不回执。

## 11. 可靠性汇总

| 项 | 约定 |
|---|---|
| 数据上报 | QoS 0，周期 2s，状态变化即报 |
| 状态 / 告警 / 指令 / 回执 | QoS 1 |
| 断线重连 | 设备自动重连（WiFi + MQTT），重连后重新订阅 cmd 并立即发布 status |
| 断网补传 | 不支持（明确边界）：断网期间产生的数据不缓存 |
| 消息去重 | 后端按 alarm_id 对告警去重、按 cmd_id 对回执幂等；data 以最新一条为准 |
| 后端离线告警丢失 | 已知边界（接受）：cleanSession=true，后端离线期间 QoS1 消息不排队，期间产生的告警丢失且不补传；演示前预检后端在线 |

## 12. 安全约定

- broker 启用用户名/密码认证；设备、APP、后端分账号。
- ACL 建议：设备账号仅可发布 `classroom/{cid}/device/{自己的did}/#`、订阅 `classroom/{cid}/device/{自己的did}/cmd`。
- 传输为明文 MQTT，仅限校园内网使用（TLS 为本期明确不做项）。
- 告警与历史数据的用户级权限（谁能查看、标记已处理等）由后端接口层控制，与 MQTT 层无关。设备控制指令的权限校验在后端（管理员专属）；app 账号仅订阅、无发布权限。

## 13. 联调验收清单（D1）

1. MQTTX 以 dev-01 账号连接 broker 成功。
2. 按 §5 每 2 秒发布一条 data，MQTTX 以 backend 账号订阅可见。
3. 模拟 LWT：强制断开设备网络，backend 账号收到 online=false 的 status。
4. MQTTX 以 backend 账号按 §8 发布一条 cmd（模拟后端下发），设备（或模拟端）收到并按 §9 回 cmd_resp。
5. 以上验收项通过并完成组内评审后，五份配套文档统一标记为冻结版（本次冻结日期 2026-09-15）；D1 联调仅验证契约，待定项（地址、密码、编号等）在部署时填写不视为契约变更、不升版本；冻结后任何契约内容变更须升级版本号并同步全部相关文档与开发成员。

## 14. 待定项（D1 联调日填写）

| 项 | 值 |
|---|---|
| Broker 选型 | EMQX 5.x（已确认） |
| broker 地址:端口 | 待定 |
| 各账号密码 | 待定 |
| 教室编号 | c101（默认，可改） |
| 设备编号 | dev-01（默认，可改） |
| 烟雾告警阈值 | 30%（默认，实测后可调） |

## 15. 变更记录

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-09-10 | 初稿，待审定冻结 |
| v1.1 | 2026-09-14 | 指令链路改为后端转发（cmd 发布者/生成方改为后端，app 账号只读）；补充告警冷却语义与状态“后到覆盖”约定；记录后端离线告警丢失已知边界 |
| v1.2 | 2026-09-15 | 冻结前一致性修订：Broker 选型确认为 EMQX，部署表述统一为“本电脑”；补充冻结规则与待定项填写说明；本文档定稿冻结（与其余四份文档对齐） | 第8组 |