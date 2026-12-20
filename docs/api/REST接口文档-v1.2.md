# 智能教室安防系统 REST 接口文档

| 项 | 值 |
|---|---|
| 版本 | v1.2 |
| 日期 | 2026-09-16 |
| 状态 | 冻结版（2026-09-16） |
| 适用范围 | 鸿蒙 APP 端、Java 后端、联调工具 |
| 配套文档 | 《MQTT接口文档》v1.2（设备侧通信契约）、《需求分析说明书（第8组）》V0.6、《系统设计说明书（第8组）》V1.6 |

## 1. 概述
本文档是鸿蒙 APP 端与 Java 后端之间的 REST 通信契约，是两端开发与联调的唯一依据，接口变更必须同步通知并升级版本号。Base URL：`http://{本电脑局域网IP}:8080`（IP 为《MQTT接口文档》v1.2 §14 的待定项，与 broker 同机部署）。
指令链路与 MQTT 的关系：APP 调用 API-09 → 后端校验权限并发布 MQTT cmd（QoS1）→ 设备执行并回 cmd_resp → 后端匹配回执（≤3s）→ 同步返回 HTTP 结果。协议细节见《MQTT接口文档》v1.2 §8/§9。

## 2. 通用约定
- 数据格式：请求与响应均为 UTF-8 JSON，Content-Type: application/json。
- 认证：除 API-01/API-02 外均需请求头 `Authorization: Bearer <token>`；token 为 API-02 签发的 JWT，有效期 7 天（604800 秒）。
- 统一响应壳：`{"code":0,"message":"success","data":...}`；code=0 表示成功，非 0 见 §3 错误码表。
- 时间格式：所有时间字段格式 `yyyy-MM-dd HH:mm:ss`（服务端时区），一律由后端生成。
- 分页：query 参数 `page`（≥1，默认 1）、`size`（默认 20，上限 100）；分页响应 data 结构 `{"total":总数,"page":当前页,"size":每页条数,"list":[...]}`。
- 密码规则：6~20 位，无复杂度要求（注册与修改密码同规则）；用户名 4~20 位字母/数字/下划线，全局唯一。
- 权限：role=user（普通用户）/admin（管理员）；管理员专属接口非 admin 返回 2003；权限强制校验在后端，前端仅做界面裁剪。
- 安全边界：HTTP 明文仅限校园内网（与 MQTT 一致，本期不做 TLS）。

## 3. 错误码（与《系统设计说明书（第8组）》V1.6 §4.2 一致，新增须双向同步）
| code | 含义 |
|---|---|
| 0 | 成功 |
| 1001 | 参数错误 |
| 1002 | 账号不存在 |
| 1003 | 密码错误 |
| 1004 | 账号已存在 |
| 1005 | 邀请码无效 |
| 2001 | 未登录或 token 失效 |
| 2003 | 无权限（需要管理员） |
| 3001 | 告警不存在 |
| 3002 | 设备指令执行超时（后端 3 秒内未收到 cmd_resp） |
| 3003 | 邀请码不存在 |
| 5000 | 服务器内部错误 |

## 4. 接口明细

### API-01 注册（开放）
POST /api/auth/register
免登录公开接口；注册准入受邀请码约束（见《改进方案-邀请码注册》v1.1）。
请求体：
| 字段 | 类型 | 说明 |
|---|---|---|
| username | string | 4~20位字母/数字/下划线，唯一，重复返回 1004 |
| password | string | 6~20位 |
| inviteCode | string | 邀请码，8位，管理员生成（API-10），必填；不存在/已过期/已作废统一返回 1005 |
请求示例：`{"username":"user01","password":"abc123","inviteCode":"K7X4M2Q9"}`
处理：校验顺序 参数（1001）→ 邀请码查库懒校验（1005：存在、未作废 status=0、未过期 now < expires_at）→ 用户名唯一（1004）→ BCrypt 加盐哈希存储，role=user，users.used_invite_code 记录所用邀请码。
响应示例：`{"code":0,"message":"success","data":null}`

### API-02 登录（开放）
POST /api/auth/login
请求体：username、password（同上规则）。
校验失败：1002 账号不存在 / 1003 密码错误。
响应 data：
| 字段 | 类型 | 说明 |
|---|---|---|
| token | string | JWT，后续请求放入 Authorization 头 |
| username | string | 用户名 |
| role | string | user / admin |
| expiresIn | number | token 有效期秒数（604800） |
响应示例：`{"code":0,"message":"success","data":{"token":"eyJhbGciOi...","username":"admin","role":"admin","expiresIn":604800}}`

### API-03 修改密码（登录用户）
POST /api/user/password
请求体：`{"oldPassword":"<部署时生成的初始密码>","newPassword":"new123456"}`；oldPassword 错误返回 1003；newPassword 不符合规则返回 1001。
响应示例：`{"code":0,"message":"success","data":null}`
边界说明：本期不做 token 吊销（JWT 无状态），修改密码后旧 token 在有效期内仍有效，APP 应主动清除本地凭证引导重新登录。

### API-04 当前用户信息（登录用户）
GET /api/user/me
响应 data：`{"userId":1,"username":"admin","role":"admin","createdAt":"2026-09-14 10:00:00"}`

### API-05 告警列表（登录用户）
GET /api/alarms
query 参数：
| 参数 | 说明 |
|---|---|
| page / size | 分页，见 §2 |
| from / to | 时间范围（含边界），格式 yyyy-MM-dd HH:mm:ss，可只传其一 |
| status | 0未处理 / 1已处理；不传=全部 |
排序：createdAt 倒序。响应 data 为分页结构，list 元素（告警对象）：
`{"id":1,"alarmId":"alarm-20260914-0001","classroomId":"c101","deviceId":"dev-01","alarmType":"smoke","level":"critical","detail":"烟雾浓度 35.2% 超过阈值 30%","actionTaken":"[\"buzzer_on\",\"alarm_light_on\",\"ventilation_on\"]","status":0,"handledBy":null,"handledAt":null,"createdAt":"2026-09-14 10:00:00"}`
字段说明：id——数据库自增主键（API-06 使用它）；alarmId——设备生成的唯一标识（去重用）；alarmType——smoke/intrusion/break_in；level——critical/warning；actionTaken——设备本地动作 JSON 数组字符串（来自 MQTT alarm 消息原样入库）。

### API-06 告警标记已处理（登录用户）
POST /api/alarms/{id}/handle
路径参数 id 为 API-05 返回的数据库自增 id。处理：status 置 1，handled_by=当前用户名，handled_at=服务器当前时间；3001 告警不存在。
幂等说明：对已处理告警再次调用直接返回成功，不重复更新。
响应示例：`{"code":0,"message":"success","data":null}`

### API-07 设备执行历史（管理员）
GET /api/records
query：page / size / from / to（同 API-05）。排序 createdAt 倒序。list 元素：
`{"id":1,"cmdId":"cmd-20260914-0001","classroomId":"c101","deviceId":"dev-01","command":"door_unlock","issuedBy":"admin","result":"success","reason":null,"createdAt":"2026-09-14 10:00:05"}`
字段说明：数据来自 MQTT cmd_resp 入库（按 cmd_id 幂等）；result——success/fail/ignored；reason——E0x/I0x（含义见《MQTT接口文档》v1.2 §10）。

### API-08 设备列表与在线状态（管理员）
GET /api/devices
响应 data 为数组，元素：
`{"classroomId":"c101","deviceId":"dev-01","deviceName":"1号教室安防主机","online":true,"lastOnlineAt":"2026-09-14 10:00:00"}`
说明：online/lastOnlineAt 由 MQTT status/LWT 消息驱动（INSERT...ON DUPLICATE KEY UPDATE，设备首次上线自动建档）。

### API-09 设备指令下发（管理员）
POST /api/devices/{deviceId}/command
路径参数：deviceId（如 dev-01）；classroomId 由后端配置（本期 c101，多教室预留）。
请求体：
| 字段 | 类型 | 说明 |
|---|---|---|
| command | string | 枚举见《MQTT接口文档》§8：door_lock / door_unlock / alarm_silence / alarm_light_on / alarm_light_off / ventilation_on / ventilation_off / set_mode |
| paras | 对象 | set_mode 时为 {"value":"armed"或"disarmed"}，其余为 {} |
请求示例：`{"command":"door_unlock","paras":{}}`
处理：校验 role=admin（2003）→ 生成 cmd_id（cmd-YYYYMMDD-四位序号）→ issued_by 取自 JWT → 以 backend 账号发布 cmd（QoS1）→ 等待 cmd_resp 3 秒。
成功响应 data（result=success）：
`{"cmdId":"cmd-20260914-0001","result":"success","reason":null,"state":{"door_lock":"unlocked","buzzer":"off","alarm_light":"off","ventilation":"off"}}`
result=fail 时 reason 为 E0x；result=ignored 时 reason 为 I0x；state 为执行后最新执行器状态快照。
超时响应：`{"code":3002,"message":"设备未响应，请稍后重试","data":{"cmdId":"cmd-20260914-0001","result":null,"reason":null,"state":null}}`
设备离线场景：设备离线时同样等待 3 秒后返回 3002（cleanSession=true 无离线排队）。

### API-10 邀请码生成（管理员）
POST /api/invites
请求体：
| 字段 | 类型 | 说明 |
|---|---|---|
| validDays | number | 可选，有效期天数，1~30，缺省 7；越界返回 1001 |
处理：校验 role=admin（2003）→ 服务端生成 8 位随机大写字母/数字邀请码（全局唯一，冲突重试）→ expires_at = 当前时间 + validDays × 24h → 写入 invite_codes（status=0，created_by 取自 JWT 用户名）。
响应示例：`{"code":0,"message":"success","data":{"id":1,"code":"K7X4M2Q9","expiresAt":"2026-09-23 10:00:00"}}`

### API-11 邀请码列表（管理员）
GET /api/invites
query：page / size（见 §2）。排序 createdAt 倒序。list 元素：
`{"id":1,"code":"K7X4M2Q9","status":0,"expiresAt":"2026-09-23 10:00:00","createdBy":"admin","createdAt":"2026-09-16 10:00:00"}`
字段说明：status——0 有效 / 1 已作废（作废由管理员操作；过期不改动 status，由 expiresAt 判定）；"有效"判定 = status=0 且当前时间 < expiresAt，前端按此展示状态。

### API-12 邀请码作废（管理员）
POST /api/invites/{id}/disable
路径参数 id 为 API-11 返回的数据库自增 id。处理：status 置 1；幂等：对已作废邀请码再次调用直接返回成功；3003 邀请码不存在。
响应示例：`{"code":0,"message":"success","data":null}`

## 5. 已知边界
- token 吊销：本期不做（JWT 无状态），修改密码后旧 token 有效期内仍可用。
- 传输：HTTP 明文，仅限校园内网（本期不做 TLS）。
- API-09 同步等待上限 3 秒，设备执行超过 3 秒一律按超时返回。
- 分页 size 上限 100。
- 后端离线期间告警丢失为已接受边界（见《MQTT接口文档》v1.2 §11）。

## 6. 联调验收清单（D1）
1. 后端启动自检：MySQL 连接成功、EMQX 订阅成功。
2. MQTTX 按《MQTT接口文档》v1.2 模拟设备发布 alarm → GET /api/alarms 可查询到该记录（重复 alarm_id 不重复入库）。
3. POST /api/alarms/{id}/handle → status=1、handled_by/handled_at 落库正确。
4. MQTTX 模拟设备按 cmd_id 回 cmd_resp → API-09 返回 success 与 state；MQTTX 不回 → 3 秒返回 3002。
5. 非 admin token 调用 API-07/08/09 → 2003；无 token → 2001。
6. 邀请码链路：管理员经 API-10 生成邀请码 → 携带该码调用 API-01 注册成功且 users.used_invite_code 落库正确；错误/过期/已作废邀请码注册 → 1005；缺少 inviteCode → 1001。
7. 非 admin token 调用 API-10/11/12 → 2003；API-12 传入不存在 id → 3003；对已作废邀请码重复作废幂等返回成功。
8. 以上验收项通过并完成组内评审后，五份配套文档统一标记为冻结版（本次冻结日期 2026-09-16）；D1 联调仅验证契约，待定项（地址、密码、编号等）在部署时填写不视为契约变更、不升版本；冻结后任何契约内容变更须升级版本号并同步全部相关文档与开发成员。

## 7. 待定项（D1 联调日填写）
| 项 | 值 |
|---|---|
| 后端 Base URL | http://{本电脑局域网IP}:8080，IP 待定 |
| admin 初始密码 | <部署时生成的初始密码>（默认，首登修改） |
| 测试账号 | 预置普通用户账号待定 |

## 8. 变更记录
| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-09-14 | 初稿，待审定冻结 |
| v1.1 | 2026-09-15 | 冻结前一致性修订：更新配套文档版本引用；设备名称示例对齐数据库（1号教室安防主机）；统一冻结规则；定稿冻结 | 第8组 |
| v1.2 | 2026-09-16 | 邀请码注册改进（依据《改进方案-邀请码注册》v1.1）：API-01 请求体新增必填 inviteCode；新增管理员接口 API-10/11/12（邀请码生成/列表/作废）；错误码新增 1005 邀请码无效、3003 邀请码不存在；联调验收清单补邀请码链路条目；配套文档引用同步（需求 V0.6、设计 V1.6） | 第8组 |
| v1.2（文件名修订） | 2026-10-21 | 文件名由 `REST接口文档-v1.1.md` 更正为 `REST接口文档-v1.2.md`，与正文版本号一致；**接口契约无任何变更**，本次仅改文件名并同步 5 处引用（交接文档 §2/§7、md格式文件副本、评审记录） | 第8组 |
