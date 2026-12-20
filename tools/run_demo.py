"""从已生成的 .env 启动模拟器，不显示凭据。"""
from pathlib import Path
import os
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
config = root / ".env"
if not config.exists():
    raise SystemExit("请先从项目根目录运行 python deploy/prepare.py。")
env = os.environ.copy()
for line in config.read_text(encoding="utf-8").splitlines():
    if line.strip() and not line.startswith("#"):
        key, value = line.split("=", 1)
        env.setdefault(key, value)
bind = env.get("CLASSGUARD_BIND_ADDRESS", "127.0.0.1")
env.setdefault("CLASSGUARD_HOST", "127.0.0.1" if bind == "0.0.0.0" else bind)
mode = sys.argv[1] if len(sys.argv) > 1 else "full"
if mode not in ("device", "full"):
    raise SystemExit("用法: python tools/run_demo.py [device|full] [持续秒数]")
script = "device_sim.js" if mode == "device" else "full_loop_sim.js"
raise SystemExit(subprocess.call(["node", str(root / "tools" / script), *sys.argv[2:]], env=env))
