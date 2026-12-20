-- 手工部署：由管理员执行；先在会话中安全地设置 @app_password 为实际随机口令。
-- 例如 MySQL 客户端输入 SET @app_password = '填写你的随机密码';
-- 只创建专用账户并授予业务库增改查权限。
SET @ddl=CONCAT('CREATE USER IF NOT EXISTS ''classroom_app''@''localhost'' IDENTIFIED BY ', QUOTE(@app_password));
PREPARE stmt FROM @ddl; EXECUTE stmt; DEALLOCATE PREPARE stmt;
GRANT SELECT, INSERT, UPDATE ON classroom_security.* TO 'classroom_app'@'localhost';
