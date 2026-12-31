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


def linux_processes():
    """pid -> (名称, 累计 CPU 时间片, 常驻内存字节)。"""
    out = {}
    page = os.sysconf("SC_PAGE_SIZE")
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            with open("/proc/%s/stat" % pid) as f:
                head, tail = f.read().rsplit(")", 1)
        except OSError:
            continue
        v = tail.split()
        out[pid] = head.split("(", 1)[1], int(v[11]) + int(v[12]), int(v[21]) * page
    return out


def linux_cpu():
    """返回整机 CPU 占用和占用最高的进程。"""
    def sample():
        with open("/proc/stat") as f:
            v = [int(x) for x in f.readline().split()[1:9]]
        return sum(v), v[3] + v[4], linux_processes()

    total0, idle0, before = sample()
    time.sleep(2)
    total1, idle1, after = sample()
    span = max(1, total1 - total0)
    top = [(name, 100 * (ticks - before[pid][1]) / span, mem) for pid, (name, ticks, mem) in after.items() if pid in before]
    return 100 * (1 - (idle1 - idle0) / span), top


def linux_host():
    with open("/proc/meminfo") as f:
        mem = {k: int(v.split()[0]) * 1024 for k, v in (line.split(":", 1) for line in f)}
    with open("/proc/uptime") as f:
        uptime = float(f.read().split()[0])
    cpu, top = linux_cpu()
    swap = 100 * (1 - mem["SwapFree"] / mem["SwapTotal"]) if mem.get("SwapTotal") else 0
    with open("/proc/net/dev") as f:
        net = parse_net_dev(f.read())
    return cpu, mem["MemTotal"] - mem["MemAvailable"], mem["MemTotal"], uptime, swap, top, net


def parse_net_dev(text):
    """物理网卡的累计收发字节，不算回环和容器网桥。"""
    rows = [v.split() for k, v in re.findall(r"^\s*(\w+):(.*)$", text, re.M) if re.match(r"en|eth|wl", k)]
    return sum(int(v[0]) for v in rows), sum(int(v[8]) for v in rows)


def parse_netstat(text):
    """每块网卡只取 <Link#> 那行；最后七列固定是 Ipkts Ierrs Ibytes Opkts Oerrs Obytes Coll。"""
    rows = [line.split() for line in text.splitlines() if re.match(r"en\d+\*?\s.*<Link#", line)]
    return sum(int(v[-5]) for v in rows), sum(int(v[-2]) for v in rows)


def parse_top_processes(text, cores):
    """最后一次采样的进程表；top 的百分比按单核算，折成整机占比。"""
    unit = {"B": 1, "K": 1024, "M": 1024 ** 2, "G": 1024 ** 3}
    table = text.rsplit("COMMAND", 1)[-1]
    return [
        (name.strip(), float(cpu) / cores, int(size) * unit[u])
        for name, cpu, size, u in re.findall(r"^(\S.*?)\s+([\d.]+)\s+(\d+)([BKMG])[+-]?\s*$", table, re.M)
        if name.strip() != "top"
    ]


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
    text = run("/usr/bin/top", "-l", "2", "-n", "8", "-s", "2", "-o", "cpu", "-stats", "command,cpu,mem")
    cpu, top = parse_top_cpu(text), parse_top_processes(text, os.cpu_count())
    used = parse_vm_stat(run("/usr/bin/vm_stat"))
    total = int(run("/usr/sbin/sysctl", "-n", "hw.memsize"))
    boot = int(re.search(r"sec = (\d+)", run("/usr/sbin/sysctl", "-n", "kern.boottime")).group(1))
    total_swap, used_swap = re.findall(r"(?:total|used) = ([\d.]+)M", run("/usr/sbin/sysctl", "-n", "vm.swapusage"))
    swap = 100 * float(used_swap) / float(total_swap) if float(total_swap) else 0
    return cpu, used, total, time.time() - boot, swap, top, parse_netstat(run("/usr/sbin/netstat", "-ibn"))


LAST_NET = None


def net_rate(net):
    """与上次上报之间的平均网速（字节/秒）；第一次或计数器清零时没有。"""
    global LAST_NET
    now, last = time.monotonic(), LAST_NET
    LAST_NET = (now, net)
    if not last or net[0] < last[1][0] or net[1] < last[1][1]:
        return None
    span = max(1, now - last[0])
    return [round((net[i] - last[1][i]) / span) for i in (0, 1)]


def host():
    cpu, mem_used, mem_total, uptime, swap, top, net = mac_host() if sys.platform == "darwin" else linux_host()
    disk = shutil.disk_usage("/")
    top = sorted(top, key=lambda p: (p[1], p[2]), reverse=True)[:5]
    rate = net_rate(net)
    return {
        "name": os.environ["VITALS_NAME"],
        "cpu": round(cpu, 1),
        "mem": round(100 * mem_used / mem_total, 1),
        # 按可用空间算；APFS 各卷共享空间，disk.used 只含系统卷
        "disk": round(100 * (1 - disk.free / disk.total), 1),
        "uptime": int(uptime),
        "swap": round(swap, 1),
        "load": round(os.getloadavg()[0], 2),
        "cores": os.cpu_count(),
        "memTotal": mem_total,
        "diskFree": disk.free,
        "diskTotal": disk.total,
        "top": [{"name": name, "cpu": round(cpu, 1), "mem": mem} for name, cpu, mem in top],
        **({"net": rate} if rate else {}),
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
    if w["name"] not in WINDOW_NAMES:
        out["part"] = True  # 只管某个模型的额度，用完了不代表整个账号用完
    return out


def slim_quotas(data):
    """只留展示要用的字段，不带邮箱和花费。id 固定跟着账号走；同一服务有多个账号时才带打码的账号名。"""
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
        user = item.get("user") or ""
        key = item["provider"] + "/" + (item.get("pin") or user)
        quota = {"id": name + "#" + hashlib.sha256(key.encode()).hexdigest()[:8], "name": name, "windows": windows}
        if item.get("plan"):
            quota["plan"] = item["plan"]
        if counts[name] > 1:
            quota["account"] = mask(user)
        out.append(quota)
    return out


def quotas(url):
    with DIRECT.open(url, timeout=30) as r:
        return slim_quotas(json.load(r)["data"])


def ratio(a, b):
    return round(a / b, 4) if b else None


def usage_rows(rows, keep):
    """按等值 API 价排序；只留名称和数字，不带账号和会话。同一模型的不同写法（带前缀、大小写、连字符）合并。"""
    merged = {}
    for r in rows or []:
        name = (r.get("name") or r["id"]).rsplit("/", 1)[-1]
        m = merged.setdefault(re.sub(r"[\W_]", "", name).lower(), {"name": name, "cost": 0, "calls": 0, "tokens": 0})
        if " " in name:
            m["name"] = name
        m["cost"] += r.get("cost") or 0
        m["calls"] += r.get("calls") or 0
        m["tokens"] += usage_tokens(r)
    out = [{**m, "cost": round(m["cost"], 2)} for m in merged.values()]
    return sorted(out, key=lambda m: (m["cost"], m["calls"]), reverse=True)[:keep]


def usage_tokens(r):
    return sum(r.get(k) or 0 for k in ("input", "output", "cache_read", "cache_write"))


def usage_points(series):
    return [{"at": epoch(p["time"]), "cost": round(p.get("cost") or 0, 2), "calls": p.get("calls") or 0, "tokens": usage_tokens(p)} for p in series]


def slim_usage(d):
    return {
        "cost": round(d.get("cost") or 0, 2),
        "calls": d.get("calls") or 0,
        "errors": d.get("errors") or 0,
        "tokens": usage_tokens(d),
        "output": d.get("output") or 0,
        "hit": ratio(d.get("cache_read") or 0, (d.get("cache_read") or 0) + (d.get("input") or 0)),
        "ttft": round(d["ttft_ms"] / d["timed"]) if d.get("timed") else None,
        "speed": round(1000 * d["decode_out"] / d["decode_ms"], 1) if d.get("decode_ms") else None,
        "points": usage_points(d.get("series") or []),
        "models": usage_rows(d.get("models"), 8),
        "agents": usage_rows(d.get("agents"), 6),
    }


MONTH = {"at": None, "data": None}


def usage(quotas_url):
    """今天的用量每次都读；30 天的有几 MB，半小时读一次。"""
    base = quotas_url.rsplit("/", 1)[0] + "/usage?period="

    def read(period):
        with DIRECT.open(base + period, timeout=30) as r:
            return slim_usage(json.load(r))

    if MONTH["at"] is None or time.monotonic() - MONTH["at"] >= 1800:
        MONTH.update(data=read("30d"), at=time.monotonic())
    return {"today": read("today"), "month": MONTH["data"]}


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
        try:
            body["usage"] = usage(url)
        except Exception as e:
            print("usage:", repr(e), file=sys.stderr, flush=True)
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
