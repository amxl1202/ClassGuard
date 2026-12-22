"""若 Java 镜像无法下载，通过本机 JAR 接入 Compose 的 MySQL 与 EMQX。"""
from pathlib import Path
import os
import subprocess

root = Path(__file__).resolve().parents[1]
config = root / ".env"
jar = root / "backend/target/ClassGuard-0.0.1-SNAPSHOT.jar"
if not config.exists():
    raise SystemExit("先运行 python deploy/prepare.py")
if not jar.exists():
    raise SystemExit("先在 backend 中运行 mvn -B clean verify")
env = os.environ.copy()
for line in config.read_text(encoding="utf-8").splitlines():
    if line.strip() and not line.startswith("#"):
        key, value = line.split("=",1)
        env.setdefault(key,value)
bind = env.get("CLASSGUARD_BIND_ADDRESS","127.0.0.1")
mqtt_host = "127.0.0.1" if bind == "0.0.0.0" else bind
env.update({
    "SPRING_DATASOURCE_URL": f"jdbc:mysql://127.0.0.1:{env.get('CLASSGUARD_DB_PORT','13306')}/classroom_security?useUnicode=true&characterEncoding=utf8&serverTimezone=Asia/Shanghai&allowPublicKeyRetrieval=true&useSSL=false",
    "SPRING_DATASOURCE_USERNAME": "classroom_app",
    "SPRING_DATASOURCE_PASSWORD": env["CLASSROOM_DB_PASSWORD"],
    "MQTT_BROKER": f"tcp://{mqtt_host}:{env.get('CLASSGUARD_MQTT_PORT','11883')}",
    "MQTT_USERNAME": "backend",
    "MQTT_PASSWORD": env["CLASSROOM_MQTT_PASSWORD"],
    "JWT_SECRET": env["CLASSROOM_JWT_SECRET"],
    "APP_ADMIN_INITIALPASSWORD": env["CLASSROOM_ADMIN_PASSWORD"],
    "CLASSROOM_MQTT_BROKER": f"tcp://{mqtt_host}:{env.get('CLASSGUARD_MQTT_PORT','11883')}",
    "CLASSROOM_MQTT_USERNAME": "backend",
    "SERVER_ADDRESS": bind,
    "SERVER_PORT": env.get("CLASSGUARD_API_PORT","8080"),
})
raise SystemExit(subprocess.call(["java","-jar",str(jar)],cwd=root/"backend",env=env))
