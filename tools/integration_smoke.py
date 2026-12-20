"""Use only on a disposable demo deployment: creates test commands and alarm records.
Requires Python paho-mqtt >= 2.0; normal application/simulators do not require it.
"""
import json
import os
from pathlib import Path
import statistics
import threading
import time
from urllib.request import Request, urlopen
import uuid

import paho.mqtt.client as mqtt

ROOT = Path(__file__).resolve().parents[1]
config = ROOT / ".env"
if config.exists():
    for line in config.read_text(encoding="utf-8").splitlines():
        if line.strip() and not line.startswith("#"):
            key, value = line.split("=", 1)
            os.environ.setdefault(key, value)
bind = os.environ.get("CLASSGUARD_BIND_ADDRESS", "127.0.0.1")
HOST = os.environ.get("CLASSGUARD_HOST", "127.0.0.1" if bind == "0.0.0.0" else bind)
API = f"http://{HOST}:{os.environ.get('CLASSGUARD_API_PORT','8080')}"
PORT = int(os.environ.get("CLASSGUARD_MQTT_PORT", "11883"))
TOPIC = "classroom/c101/device/dev-01/"
PASSWORD = os.environ["CLASSGUARD_DEVICE_PASSWORD"]
ADMIN = os.environ["CLASSROOM_ADMIN_PASSWORD"]


def request(path, body=None, token=None):
    headers = {"Content-Type":"application/json"}
    if token:
        headers["Authorization"] = "Bearer " + token
    req = Request(API + path, data=json.dumps(body).encode() if body is not None else None, headers=headers)
    with urlopen(req, timeout=12) as response:
        return json.load(response)


def require_ok(response):
    if response.get("code") != 0:
        raise AssertionError(f"API code={response.get('code')}, message={response.get('message')}")
    return response["data"]


def envelope(kind, **fields):
    return json.dumps(dict(v=1, classroom_id="c101", device_id="dev-01", msg_type=kind, **fields))


def wait_until(predicate, timeout=8):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.15)
    raise AssertionError("timed out waiting for persisted response")


def run():
    token = require_ok(request("/api/auth/login", {"username":"admin", "password":ADMIN}))["token"]
    ready = threading.Event()
    connected = threading.Event()
    receipts = {}
    delayed = threading.Event()
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="classguard-check-" + uuid.uuid4().hex[:12], clean_session=True, protocol=mqtt.MQTTv311)
    client.username_pw_set("dev-01", PASSWORD)
    client.will_set(TOPIC + "status", envelope("status", online=False), qos=1, retain=True)

    def on_connect(c, userdata, flags, reason, properties):
        if not reason.is_failure:
            connected.set()
            c.subscribe(TOPIC + "cmd", qos=1)

    def on_subscribe(c, userdata, mid, reasons, properties):
        if all(not reason.is_failure for reason in reasons):
            ready.set()

    def on_message(c, userdata, message):
        cmd = json.loads(message.payload)
        cmd_id = cmd["cmd_id"]
        resp = envelope("cmd_resp", cmd_id=cmd_id, result="success", seq=1, reason=None,
                        state={"door_lock":"locked", "buzzer":"off", "alarm_light":"off", "ventilation":"off"})
        receipts[cmd_id] = resp
        if delayed.is_set():
            delayed.clear()
            threading.Timer(3.6, lambda: c.publish(TOPIC + "cmd_resp", resp, qos=1)).start()
        else:
            c.publish(TOPIC + "cmd_resp", resp, qos=1)

    client.on_connect = on_connect
    client.on_subscribe = on_subscribe
    client.on_message = on_message
    client.connect(HOST, PORT, 30)
    client.loop_start()
    try:
        assert connected.wait(8) and ready.wait(8), "MQTT connection/ACL subscription failed"
        client.publish(TOPIC + "status", envelope("status", online=True, seq=1), qos=1, retain=True).wait_for_publish(5)
        wait_until(lambda: any(d["deviceId"]=="dev-01" and d["online"] in (1, True) for d in require_ok(request("/api/devices",token=token))))
        print("PASS device_online")
        ids, durations = [], []
        for _ in range(5):
            before=time.monotonic()
            response=require_ok(request("/api/devices/dev-01/command",{"command":"door_lock","paras":{}},token))
            assert response["result"]=="success"
            ids.append(response["cmdId"])
            durations.append(round((time.monotonic()-before)*1000,1))
        assert len(set(ids))==5 and all(x.startswith("cmd-") and len(x)==32 for x in ids)
        def records():
            return require_ok(request("/api/records?page=1&size=100",token=token))["list"]
        assert set(ids) <= {r["cmdId"] for r in records()}
        print(f"PASS command_roundtrip count=5 median_ms={statistics.median(durations)} max_ms={max(durations)}")
        client.publish(TOPIC + "cmd_resp", receipts[ids[0]], qos=1).wait_for_publish(5)
        time.sleep(0.4)
        assert sum(r["cmdId"]==ids[0] for r in records())==1
        print("PASS duplicate_receipt")
        delayed.set()
        timeout=request("/api/devices/dev-01/command",{"command":"door_lock","paras":{}},token)
        assert timeout["code"]==3002 and timeout["data"]["cmdId"]
        late_id=timeout["data"]["cmdId"]
        wait_until(lambda: any(r["cmdId"]==late_id for r in records()))
        print("PASS late_receipt_after_timeout")
        alarm_id="alarm-check-"+uuid.uuid4().hex[:16]
        alarm=envelope("alarm", alarm_id=alarm_id, type="smoke",level="critical",detail="integration smoke test",seq=2,action_taken=[])
        for _ in range(2):
            client.publish(TOPIC+"alarm",alarm,qos=1).wait_for_publish(5)
        def alarms():
            return require_ok(request("/api/alarms?page=1&size=100",token=token))["list"]
        wait_until(lambda: any(a["alarmId"]==alarm_id for a in alarms()))
        time.sleep(0.4)
        assert sum(a["alarmId"]==alarm_id for a in alarms())==1
        print("PASS alarm_dedup")
    finally:
        if connected.is_set():
            client.publish(TOPIC+"status",envelope("status",online=False,seq=3),qos=1,retain=True).wait_for_publish(5)
        client.disconnect()
        client.loop_stop()
    wait_until(lambda: any(d["deviceId"]=="dev-01" and d["online"] in (0,False) for d in require_ok(request("/api/devices",token=token))))
    print("PASS device_offline")


if __name__ == "__main__":
    run()
