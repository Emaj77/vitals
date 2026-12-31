import { conditions, evaluate, pruneRenewKeys } from "./alerts.js";
import { billsReady, fetchBills } from "./bills.js";
import { HOST_METRICS, KEEP, history, hostSeries, quotaKey, quotaSeries, recordSamples, sparks, withForecast } from "./history.js";
import { DEFAULTS, dailyMessage, isMuted, isQuiet, parsePrefs } from "./prefs.js";
import { pushAll, pushReady } from "./push.js";
import { summary, tally } from "./uptime.js";

// 每台主机一把写入 token（AGENT_TOKENS: {"token": "主机 id"}），手机只有 READ_TOKEN。
const HOST_ORDER = ["macmini", "vps"];
const MAX_BODY = 32 * 1024;
const MAX_DEVICES = 10;
const EVENT_DAYS = 30;
const PUT = "INSERT INTO reports (key, payload, at) VALUES (?1, ?2, ?3) ON CONFLICT(key) DO UPDATE SET payload = ?2, at = ?3";

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });

async function sameSecret(a, b) {
  const enc = new TextEncoder();
  const [x, y] = await Promise.all([a, b].map((s) => crypto.subtle.digest("SHA-256", enc.encode(s))));
  return crypto.subtle.timingSafeEqual(x, y);
}

async function hostFor(token, env) {
  for (const [secret, id] of Object.entries(JSON.parse(env.AGENT_TOKENS))) {
    if (await sameSecret(token, secret)) return id;
  }
  return null;
}

async function readJson(request) {
  const text = await request.text();
  if (text.length > MAX_BODY) return json({ error: "too large" }, 413);
  try {
    return JSON.parse(text);
  } catch {
    return json({ error: "bad json" }, 400);
  }
}

async function report(request, env, token) {
  const id = await hostFor(token, env);
  if (!id) return json({ error: "unauthorized" }, 401);
  const body = await readJson(request);
  if (body instanceof Response) return body;
  if (!body?.host || typeof body.host !== "object") return json({ error: "host missing" }, 400);

  const put = env.DB.prepare(PUT);
  const ms = Date.now();
  const now = Math.floor(ms / 1000);
  const writes = [put.bind(`host:${id}`, JSON.stringify(body.host), ms), ...recordSamples(env.DB, hostSeries(id, body.host), now)];
  // 读不到额度时采集端不带 quotas，保留上一次的数据和时间
  if (Array.isArray(body.quotas)) {
    const quotas = await withForecast(env.DB, body.quotas, now);
    writes.push(put.bind("quotas", JSON.stringify(quotas), ms), ...recordSamples(env.DB, quotaSeries(quotas), now));
  }
  if (body.usage?.today) writes.push(put.bind("usage", JSON.stringify(body.usage), ms));
  await env.DB.batch(writes);
  return json({ ok: true });
}

/** 按 key 取出已存的 JSON，没有的键就没有。 */
async function stored(env, ...keys) {
  const marks = keys.map((_, i) => `?${i + 1}`).join(", ");
  const { results } = await env.DB.prepare(`SELECT key, payload FROM reports WHERE key IN (${marks})`).bind(...keys).all();
  return Object.fromEntries(results.map((r) => [r.key, JSON.parse(r.payload)]));
}

const store = (env, key, value) => env.DB.prepare(PUT).bind(key, JSON.stringify(value), Date.now()).run();

/** App 首页要的全部内容，一次请求拿齐。 */
async function overview(env) {
  const { results } = await env.DB.prepare(
    "SELECT key, payload, at FROM reports WHERE key IN ('quotas', 'usage', 'sparks', 'uptime', 'bills') OR key LIKE 'host:%'",
  ).all();
  const status = assemble(results);
  const extra = (key) => {
    const row = results.find((r) => r.key === key);
    return row ? JSON.parse(row.payload) : null;
  };
  return {
    ...status,
    usage: extra("usage"),
    sparks: extra("sparks") ?? {},
    uptime: summary(extra("uptime"), status.now),
    bills: extra("bills"),
  };
}

async function events(env) {
  const [list, { prefs }] = await Promise.all([
    env.DB.prepare("SELECT at, key, level, title, body FROM events ORDER BY at DESC LIMIT 200").all(),
    stored(env, "prefs"),
  ]);
  return json({ events: list.results, prefs: prefs ?? DEFAULTS });
}

async function savePrefs(request, env) {
  const body = await readJson(request);
  if (body instanceof Response) return body;
  const prefs = parsePrefs(body);
  if (!prefs) return json({ error: "bad prefs" }, 400);
  await store(env, "prefs", prefs);
  return json(prefs);
}

async function current(env) {
  const { results } = await env.DB.prepare("SELECT key, payload, at FROM reports WHERE key = 'quotas' OR key LIKE 'host:%'").all();
  return assemble(results);
}

function assemble(results) {
  const rows = Object.fromEntries(results.map((r) => [r.key, r]));
  const seconds = (ms) => Math.floor(ms / 1000);
  return {
    now: seconds(Date.now()),
    hosts: HOST_ORDER.filter((id) => rows[`host:${id}`]).map((id) => ({
      id,
      at: seconds(rows[`host:${id}`].at),
      ...JSON.parse(rows[`host:${id}`].payload),
    })),
    quotas: rows.quotas ? JSON.parse(rows.quotas.payload) : [],
    quotasAt: rows.quotas ? seconds(rows.quotas.at) : null,
  };
}

/** key 是 host:<id> 或 quota:<名称或账号 id>。 */
async function trend(env, params) {
  const key = params.get("key") ?? "";
  const hours = params.get("hours") === "168" ? 168 : 24;
  const now = await current(env);
  const names = key.startsWith("host:")
    ? now.hosts.some((h) => `host:${h.id}` === key) && HOST_METRICS
    : now.quotas.find((q) => quotaKey(q) === key)?.windows.map((w) => w.name);
  if (!names) return json({ error: "not found" }, 404);
  return json({ series: await history(env.DB, names, key, hours, now.now) });
}

async function register(request, env) {
  const body = await readJson(request);
  if (body instanceof Response) return body;
  if (!/^[0-9a-f]{64,200}$/.test(body?.token) || !["alert", "widget"].includes(body.kind)) return json({ error: "bad device" }, 400);
  await env.DB.batch([
    env.DB.prepare(
      "INSERT INTO devices (token, kind, sandbox, at) VALUES (?1, ?2, ?3, ?4) ON CONFLICT(token) DO UPDATE SET kind = ?2, sandbox = ?3, at = ?4",
    ).bind(body.token, body.kind, body.sandbox ? 1 : 0, Date.now()),
    env.DB.prepare("DELETE FROM devices WHERE token NOT IN (SELECT token FROM devices ORDER BY at DESC LIMIT ?1)").bind(MAX_DEVICES),
  ]);
  return json({ ok: true, push: pushReady(env) });
}

async function checkAlerts(env, now) {
  const { alerts: before = {}, bills = null, prefs = DEFAULTS, uptime } = await stored(env, "alerts", "bills", "prefs", "uptime");
  const { state, notify } = evaluate(conditions({ ...now, bills }), before, now.now);
  const quiet = isQuiet(prefs, now.now);
  const loud = notify.filter((n) => !isMuted(prefs, n.key)).map((n) => ({ ...n, quiet }));
  const failed = new Set(loud.length && pushReady(env) ? await pushAll(env, loud, now.now) : []);
  // 没送到的按没通知过处理，下一分钟重试
  for (const key of failed) state[key] = before[key] ?? { ...state[key], notified: 0 };

  const insert = env.DB.prepare("INSERT OR IGNORE INTO events (at, key, level, title, body) VALUES (?1, ?2, ?3, ?4, ?5)");
  const writes = notify
    .filter((n) => !failed.has(n.key))
    .map((n) => insert.bind(now.now, n.key, state[n.key]?.level ?? 0, n.title, n.body));
  const put = env.DB.prepare(PUT);
  writes.push(put.bind("uptime", JSON.stringify(tally(uptime, now)), Date.now()));
  const pruned = JSON.stringify(bills?.today ? pruneRenewKeys(state, bills.today) : state);
  if (pruned !== JSON.stringify(before)) writes.push(put.bind("alerts", pruned, Date.now()));
  await env.DB.batch(writes);
}

async function sendDaily(env, now) {
  if (!pushReady(env)) return;
  const { prefs = DEFAULTS, usage, daily } = await stored(env, "prefs", "usage", "daily");
  const message = dailyMessage(prefs, usage, daily, now);
  if (message && !(await pushAll(env, [message], now)).length) await store(env, "daily", message.date);
}

async function billsView(env) {
  const row = await env.DB.prepare("SELECT payload FROM reports WHERE key = 'bills'").first();
  return json({ bills: row ? JSON.parse(row.payload) : null });
}

// 每 30 分钟拉一次；还没有数据时每分钟都试，失败保留旧数据
async function refreshBills(env, minute) {
  if (!billsReady(env)) return;
  try {
    if (minute % 30 !== 0) {
      const row = await env.DB.prepare("SELECT key FROM reports WHERE key = 'bills'").first();
      if (row) return;
    }
    const now = Math.floor(Date.now() / 1000);
    const data = await fetchBills(env, now);
    await env.DB.prepare(PUT).bind("bills", JSON.stringify(data), Date.now()).run();
  } catch (e) {
    // 拉取失败只记日志，保留旧数据，不影响告警和清理
    console.error("bills", String(e?.message ?? e));
  }
}

export default {
  async fetch(request, env) {
    const { pathname, searchParams } = new URL(request.url);
    const token = (request.headers.get("authorization") ?? "").replace(/^Bearer /, "");
    if (request.method === "POST" && pathname === "/report") return report(request, env, token);
    const phone = {
      "GET /status": async () => json(await overview(env)),
      "GET /history": () => trend(env, searchParams),
      "GET /bills": () => billsView(env),
      "GET /events": () => events(env),
      "POST /prefs": () => savePrefs(request, env),
      "POST /devices": () => register(request, env),
    }[`${request.method} ${pathname}`];
    if (!phone) return json({ error: "not found" }, 404);
    return (await sameSecret(token, env.READ_TOKEN)) ? phone() : json({ error: "unauthorized" }, 401);
  },

  async scheduled(event, env) {
    const minute = new Date(event.scheduledTime).getUTCMinutes();
    const now = await current(env);
    const jobs = [["alerts", () => checkAlerts(env, now)], ["bills", () => refreshBills(env, minute)]];
    if (minute % 10 === 0) {
      jobs.push(["sparks", async () => store(env, "sparks", await sparks(env.DB, now.hosts.map((h) => h.id), now.now))]);
      jobs.push(["daily", () => sendDaily(env, now.now)]);
    }
    if (minute === 0) {
      jobs.push(["cleanup", () => env.DB.batch([
        env.DB.prepare("DELETE FROM samples WHERE at < ?1").bind(now.now - KEEP),
        env.DB.prepare("DELETE FROM events WHERE at < ?1").bind(now.now - EVENT_DAYS * 86400),
      ])]);
    }
    // 互不影响：一项失败只记日志
    for (const [name, run] of jobs) await run().catch((e) => console.error(name, String(e?.message ?? e)));
  },
};
