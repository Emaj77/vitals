// 告警条件与状态机，纯函数：不读写外部状态，时间统一用 epoch 秒。

const OFFLINE_AFTER = 300;
const QUOTA_STALE_AFTER = 300;
const NEAR_FROM = 87; // 87–90 属于阈值附近抖动区
const MEM_WARN = 90;
const DISK_WARN = 90;
const DISK_CRIT = 95;
const QUOTA_WARN = 80;
const QUOTA_CRIT = 95;

const isNum = (v) => typeof v === "number" && Number.isFinite(v);

function item(key, level, hold, title, body, clear, near) {
  const out = { key, level, hold, title, body, clear };
  if (near) out.near = true;
  return out;
}

export function conditions(status) {
  const now = status?.now;
  const out = [];
  if (!isNum(now)) return out;

  const hosts = Array.isArray(status?.hosts) ? status.hosts : [];
  for (const host of hosts) {
    if (!host || typeof host.id !== "string" || !isNum(host.at)) continue;
    const name = host.name ?? host.id;
    const offline = now - host.at >= OFFLINE_AFTER;
    out.push(
      item(
        `offline:${host.id}`,
        offline ? 2 : 0,
        0,
        offline ? `${name} 离线` : "",
        "",
        `${name} 恢复在线`,
      ),
    );
    // 离线期间不判断内存、磁盘和服务，让它们继续沿用旧状态
    if (offline) continue;

    if (isNum(host.mem)) {
      if (host.mem >= MEM_WARN) {
        out.push(
          item(`mem:${host.id}`, 1, 600, `${name} 内存 ${Math.round(host.mem)}%`, "已持续 10 分钟", null),
        );
      } else if (host.mem >= NEAR_FROM) {
        out.push(item(`mem:${host.id}`, 0, 600, "", "", null, true));
      } else {
        out.push(item(`mem:${host.id}`, 0, 600, "", "", null));
      }
    }

    if (isNum(host.disk)) {
      const level = host.disk >= DISK_CRIT ? 2 : host.disk >= DISK_WARN ? 1 : 0;
      if (level > 0) out.push(item(`disk:${host.id}`, level, 0, `${name} 磁盘 ${Math.round(host.disk)}%`, "", null));
      else if (host.disk >= NEAR_FROM) out.push(item(`disk:${host.id}`, 0, 0, "", "", null, true));
      else out.push(item(`disk:${host.id}`, 0, 0, "", "", null));
    }

    if (Array.isArray(host.services)) {
      for (const svc of host.services) {
        if (!svc || typeof svc.name !== "string" || typeof svc.ok !== "boolean") continue;
        const key = `service:${host.id}:${svc.name}`;
        out.push(
          svc.ok
            ? item(key, 0, 90, "", "", `${svc.name} 已恢复`)
            : item(key, 2, 90, `${svc.name} 挂了`, `${name}`, `${svc.name} 已恢复`),
        );
      }
    }
  }

  const quotasAt = status?.quotasAt;
  if (isNum(quotasAt) && now - quotasAt < QUOTA_STALE_AFTER) {
    for (const quota of Array.isArray(status?.quotas) ? status.quotas : []) {
      if (!quota || typeof quota.name !== "string" || !Array.isArray(quota.windows)) continue;
      for (const win of quota.windows) {
        if (!win || typeof win.name !== "string" || !isNum(win.used)) continue;
        const used = win.resetsAt != null && win.resetsAt <= now ? 0 : win.used;
        const pct = Math.round(used);
        const level = pct >= QUOTA_CRIT ? 2 : pct >= QUOTA_WARN ? 1 : 0;
        const key = `quota:${quota.name}:${win.name}`;
        out.push(
          item(
            key,
            level,
            0,
            `${quota.name} ${win.name} 已用 ${pct}%`,
            "",
            `${quota.name} ${win.name} 已重置`,
          ),
        );
      }
    }
  }

  return out;
}

export function evaluate(conds, state, now) {
  const prev = state && typeof state === "object" ? state : {};
  const next = {};
  for (const [key, value] of Object.entries(prev)) next[key] = { ...value };
  const notify = [];

  for (const cond of Array.isArray(conds) ? conds : []) {
    if (!cond || typeof cond.key !== "string") continue;
    const key = cond.key;
    const old = prev[key];
    const level = cond.level ?? 0;

    if (level === 0) {
      // 阈值附近抖动：有旧状态就原样保留，避免反复提醒
      if (old && cond.near) continue;
      if (old && old.notified >= 2 && cond.clear != null) {
        notify.push({ key, title: cond.clear, body: "" });
      }
      delete next[key];
      continue;
    }

    const since = old ? old.since : now;
    let notified = old ? (old.notified ?? 0) : 0;
    if (now - since >= cond.hold && level > notified) {
      notify.push({ key, title: cond.title, body: cond.body });
      notified = level;
    }
    next[key] = { level, since, notified };
  }

  return { state: next, notify };
}
