-- ============================================================
-- 智能教室安防系统 数据库初始化脚本 V0.5（第8组）
-- 依据：《数据库设计说明书（第8组）》V0.5 第 7.1、7.2 节
-- 变更：V0.4 新增 invite_codes 邀请码表及 users.used_invite_code 列（V0.4 §4.5/§7.1）
--       V0.5 alarms 唯一索引由 uk_alarm_id(alarm_id) 调整为
--            uk_alarm_id_created(alarm_id, created_at)：设备无 RTC、alarm_seq 仅存 RAM，
--            重启后 alarm_id 会与上一轮重复，单列唯一键会把新告警误判为重复而丢弃；
--            联合唯一键保留 QoS1 重传去重能力，同时允许设备重启后复用编号。
-- 升级已有库：执行 sql/upgrade_v0.5_alarm_dedup.sql（后端工程内），无需重建；
--            本脚本仅用于全新部署（CREATE TABLE IF NOT EXISTS 不会修改已存在的表结构）。
-- 适用：MySQL 8.x，字符集 utf8mb4，排序规则 utf8mb4_0900_ai_ci
-- 说明：预置管理员 admin 由后端首次启动自动初始化（说明书 7.2 第 1 条），
--       本脚本不插入任何用户数据。
-- 说明：邀请码不预置，演示前由管理员经 API-10 现场生成（DB V0.4 §7.2 第 4 条）。
-- 幂等性：本脚本可重复执行，不会报错、不会产生重复数据。
-- ============================================================

CREATE DATABASE IF NOT EXISTS classroom_security
  DEFAULT CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;

USE classroom_security;

-- 1. 用户表
CREATE TABLE IF NOT EXISTS users (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '用户ID，自增主键',
  username    VARCHAR(32)  NOT NULL COMMENT '用户名，唯一，登录凭据',
  password    VARCHAR(100) NOT NULL COMMENT '密码，BCrypt 加盐哈希，禁止明文',
  role        VARCHAR(10)  NOT NULL DEFAULT 'user' COMMENT '角色：admin-管理员（预置）；user-普通用户（注册默认）',
  used_invite_code VARCHAR(16) DEFAULT NULL COMMENT '注册所用邀请码，逻辑关联 invite_codes.code；预置管理员为 NULL',
  created_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '注册时间（服务端时间）',
  PRIMARY KEY (id),
  UNIQUE KEY uk_username (username)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='用户表';

-- 2. 告警表
CREATE TABLE IF NOT EXISTS alarms (
  id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '自增主键',
  alarm_id     VARCHAR(32) NOT NULL COMMENT '告警唯一标识（设备生成），用于去重',
  classroom_id VARCHAR(16) NOT NULL COMMENT '教室编号，本期 c101，多教室预留',
  device_id    VARCHAR(32) NOT NULL COMMENT '设备编号，本期 dev-01',
  alarm_type   VARCHAR(16) NOT NULL COMMENT '告警类型：smoke-烟雾；intrusion-入侵；break_in-闯入',
  level        VARCHAR(16) NOT NULL DEFAULT 'critical' COMMENT '告警级别：critical-严重（本期全部）；warning-警告（预留）',
  detail       VARCHAR(255) NOT NULL COMMENT '告警人类可读描述',
  action_taken VARCHAR(255) DEFAULT NULL COMMENT '设备本地已自动执行的动作列表，JSON 数组字符串',
  status       TINYINT NOT NULL DEFAULT 0 COMMENT '处理状态：0-未处理；1-已处理',
  handled_by   VARCHAR(32) DEFAULT NULL COMMENT '处理人用户名，逻辑关联 users.username',
  handled_at   DATETIME DEFAULT NULL COMMENT '处理时间（服务端时间）',
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '告警时间=服务端接收时间（设备端无RTC）',
  PRIMARY KEY (id),
  UNIQUE KEY uk_alarm_device_created (classroom_id, device_id, alarm_id, created_at),
  KEY idx_status_created (status, created_at),
  KEY idx_created_at (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='告警表';

-- 3. 设备执行记录表
CREATE TABLE IF NOT EXISTS device_records (
  id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '自增主键',
  cmd_id       VARCHAR(32) NOT NULL COMMENT '指令唯一标识（后端生成），用于回执幂等（唯一索引 + INSERT IGNORE）',
  classroom_id VARCHAR(16) NOT NULL COMMENT '教室编号，本期 c101，多教室预留',
  device_id    VARCHAR(32) NOT NULL COMMENT '设备编号，本期 dev-01',
  command      VARCHAR(32) NOT NULL COMMENT '指令名：door_lock/door_unlock/alarm_silence/alarm_light_on/alarm_light_off/ventilation_on/ventilation_off/set_mode',
  issued_by    VARCHAR(32) NOT NULL COMMENT '指令发起人用户名，逻辑关联 users.username',
  result       VARCHAR(16) NOT NULL COMMENT '执行结果：success-成功；fail-失败；ignored-忽略',
  reason       VARCHAR(64) DEFAULT NULL COMMENT '错误码：result=fail 填 E0x；result=ignored 填 I0x；success 为空；可附加英文补充说明',
  created_at   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '记录时间=服务端接收回执时间（设备端无RTC）',
  PRIMARY KEY (id),
  UNIQUE KEY uk_cmd_id (cmd_id),
  KEY idx_created_at (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='设备执行记录表';

-- 4. 设备表
CREATE TABLE IF NOT EXISTS devices (
  classroom_id   VARCHAR(16) NOT NULL COMMENT '教室编号，本期 c101，多教室预留',
  device_id      VARCHAR(32) NOT NULL COMMENT '设备编号，本期 dev-01',
  device_name    VARCHAR(64) NOT NULL DEFAULT '' COMMENT '设备名称',
  online         TINYINT NOT NULL DEFAULT 0 COMMENT '在线状态：0-离线；1-在线（由 status 消息与 LWT 遗嘱更新）',
  last_online_at DATETIME DEFAULT NULL COMMENT '最近一次 status/LWT 状态更新时间（服务端时间）',
  PRIMARY KEY (classroom_id, device_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='设备档案与在线状态表';

-- 5. 邀请码表（V0.4 新增，REST v1.2 API-10/11/12 / DB V0.4 §4.5）
CREATE TABLE IF NOT EXISTS invite_codes (
  id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '邀请码ID，自增主键',
  code       VARCHAR(16) NOT NULL COMMENT '邀请码，8位随机大写字母/数字，服务端生成，唯一',
  status     TINYINT NOT NULL DEFAULT 0 COMMENT '状态：0-有效；1-已作废（过期由 expires_at 懒校验判定，不改 status）',
  expires_at DATETIME NOT NULL COMMENT '失效时间 = created_at + validDays × 24h',
  created_by VARCHAR(32) NOT NULL COMMENT '签发人用户名，逻辑关联 users.username（取自 JWT）',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '生成时间（服务端时间）',
  PRIMARY KEY (id),
  UNIQUE KEY uk_code (code),
  KEY idx_created_at (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='邀请码表';

-- ============================================================
-- 预置数据（说明书 7.2 第 3 条：本期单教室单设备）
-- INSERT IGNORE 依赖联合主键 (classroom_id, device_id)，重跑自动跳过
-- ============================================================
INSERT IGNORE INTO devices (classroom_id, device_id, device_name, online)
VALUES ('c101', 'dev-01', '1号教室安防主机', 0);

-- 6. 指令下发上下文（V0.6）
CREATE TABLE IF NOT EXISTS command_dispatches (
  cmd_id VARCHAR(32) NOT NULL,
  classroom_id VARCHAR(16) NOT NULL,
  device_id VARCHAR(32) NOT NULL,
  command VARCHAR(32) NOT NULL,
  issued_by VARCHAR(32) NOT NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  completed_at DATETIME DEFAULT NULL,
  PRIMARY KEY (cmd_id),
  KEY idx_dispatch_created (created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='指令下发上下文与审计';
