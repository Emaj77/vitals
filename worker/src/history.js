const HOUR = 3600;
const DAY = 24 * HOUR;
const STEP = 300;
export const KEEP = 35 * DAY;

// 窗口总长和用来估算速度的回看时长
const WINDOWS = { "5h": [5 * HOUR, HOUR], "7d": [7 * DAY, DAY], "30d": [30 * DAY, 3 * DAY] };

export const hostSeries = (id, host) => ["cpu", "mem", "disk"].map((m) => [`host:${id}:${m}`, host[m]]);
/** 同一服务有多个账号时用 id 区分，否则就是名称。 */
export const quotaKey = (q) => `quota:${q.id ?? q.name}`;
export const quotaSeries = (quotas) => quotas.flatMap((q) => q.windows.map((w) => [`${quotaKey(q)}:${w.name}`, w.used]));

/** 同一个 5 分钟格子只留第一次上报。 */
export function recordSamples(db, series, now) {
  const insert = db.prepare("INSERT OR IGNORE INTO samples (series, at, value) VALUES (?1, ?2, ?3)");
  const at = now - (now % STEP);
  return series.filter(([, v]) => Number.isFinite(v)).map(([name, v]) => insert.bind(name, at, v));
}

const lookback = (name) => WINDOWS[name]?.[1] ?? DAY;

/** 只看本周期内的点，避免跨过重置。留一格余量，因为重置时间会有几秒出入。 */
export function since(window, now) {
  const length = WINDOWS[window.name]?.[0];
  const start = length && window.resetsAt ? window.resetsAt - length + STEP : 0;
  return Math.max(start, now - lookback(window.name));
}

/** 按近期速度估算用完的时间；重置前用不完、数据太少或没在用时返回 null。 */
export function fullAt(window, first, now) {
  if (!first || window.used >= 100) return null;
  const span = now - first.at;
  const grown = window.used - first.value;
  if (span < lookback(window.name) / 4 || grown < 1) return null;
  const at = Math.round(now + ((100 - window.used) / grown) * span);
  return window.resetsAt && at >= window.resetsAt ? null : at;
}

export async function withForecast(db, quotas, now) {
  const windows = quotas.flatMap((q) => q.windows.map((w) => [q, w]));
  if (!windows.length) return quotas;
  const first = db.prepare("SELECT at, value FROM samples WHERE series = ?1 AND at >= ?2 ORDER BY at LIMIT 1");
  const rows = await db.batch(windows.map(([q, w]) => first.bind(`${quotaKey(q)}:${w.name}`, since(w, now))));
  let i = 0;
  return quotas.map((q) => ({ ...q, windows: q.windows.map((w) => ({ ...w, fullAt: fullAt(w, rows[i++].results[0], now) })) }));
}

export async function history(db, names, prefix, hours, now) {
  const step = hours > 24 ? 1800 : STEP;
  const query = db.prepare(
    "SELECT at / ?3 * ?3 AS t, ROUND(AVG(value), 1) AS v FROM samples WHERE series = ?1 AND at >= ?2 GROUP BY t ORDER BY t",
  );
  const rows = await db.batch(names.map((n) => query.bind(`${prefix}:${n}`, now - hours * HOUR, step)));
  return Object.fromEntries(names.map((n, i) => [n, rows[i].results.map((r) => [r.t, r.v])]));
}
