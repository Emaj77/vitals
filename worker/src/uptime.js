// 可用率：每分钟记一次在线与否。按小时留 24 格画条，按天留 30 天算比例。纯函数。

const HOUR = 3600;
const DAY = 86400;
const OFFLINE_AFTER = 300;

/** 主机掉线时它上面的服务状态未知，不计入。 */
export function probes(status) {
  return status.hosts.flatMap((host) => {
    const online = status.now - host.at < OFFLINE_AFTER;
    const services = online ? (host.services ?? []).map((s) => [`service:${host.id}:${s.name}`, s.ok]) : [];
    return [[`host:${host.id}`, online], ...services];
  });
}

function bump(bins, slot, keep, ok) {
  const next = (bins ?? []).filter((b) => b[0] > slot - keep);
  const last = next.at(-1);
  if (last?.[0] === slot) next[next.length - 1] = [slot, last[1] + (ok ? 1 : 0), last[2] + 1];
  else next.push([slot, ok ? 1 : 0, 1]);
  return next;
}

export function tally(state, status) {
  const hour = Math.floor(status.now / HOUR);
  const day = Math.floor(status.now / DAY);
  const next = {};
  // 30 天没再出现的（主机或服务已去掉）不再保留
  for (const [key, old] of Object.entries(state ?? {})) if (old.days.at(-1)[0] > day - 30) next[key] = old;
  for (const [key, ok] of probes(status)) {
    next[key] = { hours: bump(next[key]?.hours, hour, 24, ok), days: bump(next[key]?.days, day, 30, ok) };
  }
  return next;
}

/** 手机用的格式：24 个小时格（0–1，没数据为 null）和 30 天比例。 */
export function summary(state, now) {
  const hour = Math.floor(now / HOUR);
  return Object.fromEntries(
    Object.entries(state ?? {}).map(([key, { hours, days }]) => {
      const line = Array(24).fill(null);
      for (const [slot, ok, total] of hours) if (slot > hour - 24 && slot <= hour) line[slot - hour + 23] = Math.round((1000 * ok) / total) / 1000;
      const sum = (i) => days.reduce((n, d) => n + d[i], 0);
      return [key, { hours: line, ratio: Math.round((1e5 * sum(1)) / sum(2)) / 1e5 }];
    }),
  );
}
