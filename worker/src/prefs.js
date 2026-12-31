// 手机上改的通知设置。纯函数。

export const KINDS = ["offline", "service", "disk", "mem", "quota", "renew"];
export const DEFAULTS = { mute: [], quiet: null, daily: false };
const TZ = "Asia/Shanghai";

const hour = (v) => Number.isInteger(v) && v >= 0 && v <= 23;

/** 不合法时返回 null。quiet 是 [开始小时, 结束小时]，可以跨零点。 */
export function parsePrefs(body) {
  if (!body || typeof body !== "object") return null;
  const { mute, quiet, daily } = body;
  if (!Array.isArray(mute) || !mute.every((k) => KINDS.includes(k))) return null;
  if (quiet != null && !(Array.isArray(quiet) && quiet.length === 2 && quiet.every(hour))) return null;
  if (typeof daily !== "boolean") return null;
  return { mute: [...new Set(mute)], quiet: quiet ?? null, daily };
}

export function localTime(now) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", hourCycle: "h23",
  }).formatToParts(new Date(now * 1000));
  const get = (type) => parts.find((p) => p.type === type).value;
  return { date: `${get("year")}-${get("month")}-${get("day")}`, hour: Number(get("hour")) };
}

export function isQuiet(prefs, now) {
  if (!prefs.quiet) return false;
  const [from, to] = prefs.quiet;
  const h = localTime(now).hour;
  return from <= to ? h >= from && h < to : h >= from || h < to;
}

export const isMuted = (prefs, key) => prefs.mute.includes(key.split(":")[0]);

/** 每天 9 点说一次昨天的 AI 用量；没有昨天的数据就不发。 */
export function dailyMessage(prefs, usage, sentOn, now) {
  const { date, hour: h } = localTime(now);
  if (!prefs.daily || h !== 9 || sentOn === date) return null;
  const yesterday = localTime(now - 86400).date;
  const point = usage?.month?.points?.find((p) => localTime(p.at).date === yesterday);
  if (!point) return null;
  return { key: "daily", title: `昨天 AI 用量 $${point.cost.toFixed(2)}`, body: `${point.calls} 次请求`, date };
}
