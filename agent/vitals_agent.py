#!/usr/bin/env python3
"""每分钟上报本机状态；设置 VITALS_QUOTAS_URL 时附带 Magpie 的订阅额度。只用标准库。"""
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime

DIRECT = urllib.request.build_opener(urllib.request.ProxyHandler({}))
WINDOW_NAMES = {"5 hours": "5h", "7 days": "7d", "Month": "30d", "Total credits": "积分"}
SERVICE_TIMEOUT = 5
RETRY_DELAY = 1


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True, timeout=30, check=True).stdout


def linux_cpu():
    def sample():
        with open("/proc/stat") as f:
            v = [int(x) for x in f.readline().split()[1:9]]
        return sum(v), v[3] + v[4]

    total0, idle0 = sample()
    time.sleep(2)
    total1, idle1 = sample()
    return 100 * (1 - (idle1 - idle0) / max(1, total1 - total0))


def linux_host():
    with open("/proc/meminfo") as f:
        mem = {k: int(v.split()[0]) * 1024 for k, v in (line.split(":", 1) for line in f)}
    with open("/proc/uptime") as f:
        uptime = float(f.read().split()[0])
    return linux_cpu(), mem["MemTotal"] - mem["MemAvailable"], mem["MemTotal"], uptime


def parse_top_cpu(text):
    """top 的第一次采样是开机以来的平均值，取最后一次。"""
    return 100 - float(re.findall(r"CPU usage:.*?([\d.]+)% idle", text)[-1])


def parse_vm_stat(text):
    """与活动监视器的「已使用内存」同口径：App 内存 + 联动 + 压缩。"""
    page = int(re.search(r"page size of (\d+)", text).group(1))
    pages = {k: int(v) for k, v in re.findall(r'^"?([^":\n]+)"?:\s+(\d+)\.', text, re.M)}
    return page * (
        pages["Anonymous pages"]
        - pages["Pages purgeable"]
        + pages["Pages wired down"]
        + pages["Pages occupied by compressor"]
    )


def mac_host():
    cpu = parse_top_cpu(run("/usr/bin/top", "-l", "2", "-n", "0", "-s", "2"))
    used = parse_vm_stat(run("/usr/bin/vm_stat"))
    total = int(run("/usr/sbin/sysctl", "-n", "hw.memsize"))
    boot = int(re.search(r"sec = (\d+)", run("/usr/sbin/sysctl", "-n", "kern.boottime")).group(1))
    return cpu, used, total, time.time() - boot


def host():
    cpu, mem_used, mem_total, uptime = mac_host() if sys.platform == "darwin" else linux_host()
    disk = shutil.disk_usage("/")
    return {
        "name": os.environ["VITALS_NAME"],
        "cpu": round(cpu, 1),
        "mem": round(100 * mem_used / mem_total, 1),
        # 按可用空间算；APFS 各卷共享空间，disk.used 只含系统卷
        "disk": round(100 * (1 - disk.free / disk.total), 1),
        "uptime": int(uptime),
    }


def epoch(iso):
    """'2026-12-30T16:20:00Z' 或带时区偏移、小数秒的写法；3.9 的 fromisoformat 不认 Z 和 9 位小数。"""
    if not iso:
        return None
    return int(datetime.fromisoformat(re.sub(r"\.\d+", "", iso).replace("Z", "+00:00")).timestamp())


def quota_name(item):
    return item["name"].split(" · ")[0].replace("Claude Code", "Claude")


def mask(user):
    """邮箱只留首字母和域名，够区分账号就行。"""
    return re.sub(r"^(.)[^@]*(@.+)$", r"\1…\2", user)


def slim_window(w):
    out = {"name": WINDOW_NAMES.get(w["name"], w["name"]), "used": round(w["used"], 1), "resetsAt": epoch(w.get("resetsAt"))}
    if w.get("limit"):
        out.update(amount=round(w.get("amount") or 0, 2), limit=w["limit"])
    return out


def slim_quotas(data):
    """只留展示要用的字段，不带邮箱和花费。同一服务有多个账号时才带 id 和打码的账号名。"""
    out = []
    data = [item for item in data if "~keys" not in item["provider"]]
    counts = Counter(map(quota_name, data))
    for item in data:
        windows = [
            slim_window(w)
            for w in item.get("windows") or []
            if w.get("used") is not None and (not w.get("aside") or w["name"] == "Total credits")
        ]
        if not windows:
            continue
        name = quota_name(item)
        quota = {"name": name, "windows": windows}
        if item.get("plan"):
            quota["plan"] = item["plan"]
        if counts[name] > 1:
            user = item.get("user") or ""
            key = item["provider"] + "/" + (item.get("pin") or user)
            quota["id"] = name + "#" + hashlib.sha256(key.encode()).hexdigest()[:8]
            quota["account"] = mask(user)
        out.append(quota)
    return out


def quotas(url):
    with DIRECT.open(url, timeout=30) as r:
        return slim_quotas(json.load(r)["data"])


def parse_services(text):
    out = []
    for item in (text or "").split(";"):
        item = item.strip()
        if not item or "=" not in item:
            continue
        name, url = item.split("=", 1)
        name, url = name.strip(), url.strip()
        if name and url:
            out.append((name, url))
    return out


def _probe(url):
    p = urllib.parse.urlparse(url)
    scheme = p.scheme.lower()
    if scheme == "tcp":
        with socket.create_connection((p.hostname, p.port), timeout=SERVICE_TIMEOUT):
            return True
    if scheme in ("http", "https"):
        try:
            with DIRECT.open(url, timeout=SERVICE_TIMEOUT) as r:
                return r.status < 500
        except urllib.error.HTTPError as e:
            return e.code < 500
    return False


def check_service(url):
    for attempt in range(2):
        try:
            if _probe(url):
                return True
        except Exception:
            pass
        if attempt == 0:
            time.sleep(RETRY_DELAY)
    return False


def services(text):
    items = parse_services(text)
    if not items:
        return []
    with ThreadPoolExecutor(max_workers=min(8, len(items))) as pool:
        oks = list(pool.map(lambda item: check_service(item[1]), items))
    return [{"name": name, "ok": ok} for (name, _), ok in zip(items, oks)]


def send(body):
    request = urllib.request.Request(
        os.environ["VITALS_URL"] + "/report",
        data=json.dumps(body).encode(),
        headers={
            "authorization": "Bearer " + os.environ["VITALS_TOKEN"],
            "content-type": "application/json",
            "user-agent": "vitals-agent/1",
        },
    )
    try:
        urllib.request.urlopen(request, timeout=20).close()
    except urllib.error.HTTPError:
        raise
    except OSError:
        DIRECT.open(request, timeout=20).close()


def once():
    body = {"host": host()}
    url = os.environ.get("VITALS_QUOTAS_URL")
    if url:
        try:
            body["quotas"] = quotas(url)
        except Exception as e:
            print("quotas:", repr(e), file=sys.stderr, flush=True)
    text = os.environ.get("VITALS_SERVICES")
    if text:
        body["host"]["services"] = services(text)
    if "--print" in sys.argv:
        print(json.dumps(body, ensure_ascii=False, indent=1))
    else:
        send(body)


if __name__ == "__main__":
    if "--print" in sys.argv or "--once" in sys.argv:
        once()
        sys.exit()
    while True:
        started = time.monotonic()
        try:
            once()
        except Exception as e:
            print("report:", repr(e), file=sys.stderr, flush=True)
        time.sleep(max(5, 60 - (time.monotonic() - started)))
