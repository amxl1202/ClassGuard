-- 已有 V0.5 数据库升级，先备份后执行；重复执行安全。
USE classroom_security;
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

SET @old_idx=(SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema=DATABASE() AND table_name='alarms' AND index_name='uk_alarm_id_created');
SET @new_idx=(SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema=DATABASE() AND table_name='alarms' AND index_name='uk_alarm_device_created');
SET @sql=IF(@new_idx=0,'ALTER TABLE alarms ADD UNIQUE KEY uk_alarm_device_created (classroom_id, device_id, alarm_id, created_at)','SELECT 1');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
SET @sql=IF(@old_idx>0,'ALTER TABLE alarms DROP INDEX uk_alarm_id_created','SELECT 1');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;
