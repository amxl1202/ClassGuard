"""生成本地随机凭据及初始化配置。已存在的部署配置保持原样。"""
from pathlib import Path
import hashlib
import secrets

ROOT = Path(__file__).resolve().parents[1]
ENV = ROOT / ".env"
GENERATED = ROOT / "deploy" / "generated"
if ENV.exists() or GENERATED.exists():
    raise SystemExit("配置已存在，请继续使用原配置（不会覆盖现有部署凭据）。")

values = {
    "MYSQL_ROOT_PASSWORD": secrets.token_hex(24),
    "CLASSROOM_DB_PASSWORD": secrets.token_hex(24),
    "EMQX_DB_PASSWORD": secrets.token_hex(24),
    "CLASSROOM_MQTT_PASSWORD": secrets.token_hex(24),
    "CLASSGUARD_APP_PASSWORD": secrets.token_hex(24),
    "CLASSGUARD_DEVICE_PASSWORD": secrets.token_hex(24),
    "CLASSROOM_JWT_SECRET": secrets.token_hex(32),
    "CLASSROOM_ADMIN_PASSWORD": secrets.token_hex(8),
    "CLASSGUARD_BIND_ADDRESS": "127.0.0.1",
    "CLASSGUARD_API_PORT": "8080",
    "CLASSGUARD_DB_PORT": "13306",
    "CLASSGUARD_MQTT_PORT": "11883",
    "CLASSGUARD_WS_PORT": "8083",
}
GENERATED.mkdir()
rows = []
for username, password_key in (("backend", "CLASSROOM_MQTT_PASSWORD"), ("app", "CLASSGUARD_APP_PASSWORD"), ("dev-01", "CLASSGUARD_DEVICE_PASSWORD")):
    salt = secrets.token_hex(16)
    digest = hashlib.sha256((values[password_key] + salt).encode()).hexdigest()
    rows.append(f"('{username}', '{digest}', '{salt}', 0)")
credentials = ",\n".join(rows)
(GENERATED / "02-accounts.sql").write_text(f"""CREATE USER 'classroom_app'@'%' IDENTIFIED BY '{values['CLASSROOM_DB_PASSWORD']}';
GRANT SELECT, INSERT, UPDATE ON classroom_security.* TO 'classroom_app'@'%';
CREATE DATABASE mqtt_auth;
CREATE TABLE mqtt_auth.mqtt_user (username VARCHAR(100) PRIMARY KEY, password_hash VARCHAR(64) NOT NULL, salt VARCHAR(32) NOT NULL, is_superuser TINYINT NOT NULL DEFAULT 0);
INSERT INTO mqtt_auth.mqtt_user VALUES {credentials};
CREATE USER 'emqx_auth'@'%' IDENTIFIED BY '{values['EMQX_DB_PASSWORD']}';
GRANT SELECT ON mqtt_auth.mqtt_user TO 'emqx_auth'@'%';
""", encoding="utf-8")
(GENERATED / "emqx.conf").write_text(f"""node {{ name = "emqx@emqx", cookie = "{secrets.token_hex(24)}", data_dir = "/opt/emqx/data" }}
cluster {{ discovery_strategy = manual }}
authentication = [{{
  mechanism = password_based
  backend = mysql
  server = "mysql:3306"
  database = "mqtt_auth"
  username = "emqx_auth"
  password = "{values['EMQX_DB_PASSWORD']}"
  password_hash_algorithm {{ name = sha256, salt_position = suffix }}
  query = "SELECT password_hash, salt, is_superuser FROM mqtt_user WHERE username = ${{username}} LIMIT 1"
}}]
authorization {{ no_match = deny, sources = [{{type = file, enable = true, path = "/opt/emqx/etc/classguard-acl.conf"}}] }}
listeners.tcp.default.bind = "0.0.0.0:1883"
listeners.ws.default {{ bind = "0.0.0.0:8083", websocket.mqtt_path = "/mqtt" }}
""", encoding="utf-8")
ENV.write_text("".join(f"{key}={value}\n" for key,value in values.items()), encoding="utf-8")
print("已生成 .env 和 deploy/generated（含本地秘密，请勿上传）。")
print("运行 docker compose up --build -d；若要连接真机，请修改 LAN 绑定与 App/设备本地配置。")
