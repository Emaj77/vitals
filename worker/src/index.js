import { conditions, evaluate } from "./alerts.js";
import { KEEP, history, hostSeries, quotaSeries, recordSamples, withForecast } from "./history.js";
import { pushAll, pushReady } from "./push.js";

// 每台主机一把写入 token（AGENT_TOKENS: {"token": "主机 id"}），手机只有 READ_TOKEN。
const HOST_ORDER = ["macmini", "vps"];
const MAX_BODY = 32 * 1024;
const MAX_DEVICES = 10;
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
  await env.DB.batch(writes);
  return json({ ok: true });
}

async function current(env) {
  const { results } = await env.DB.prepare("SELECT key, payload, at FROM reports WHERE key = 'quotas' OR key LIKE 'host:%'").all();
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

/** key 是 host:<id> 或 quota:<名称>。 */
async function trend(env, params) {
  const key = params.get("key") ?? "";
  const hours = params.get("hours") === "168" ? 168 : 24;
  const now = await current(env);
  const names = key.startsWith("host:")
    ? now.hosts.some((h) => `host:${h.id}` === key) && ["cpu", "mem", "disk"]
    : now.quotas.find((q) => `quota:${q.name}` === key)?.windows.map((w) => w.name);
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

async function checkAlerts(env) {
  const row = await env.DB.prepare("SELECT payload FROM reports WHERE key = 'alerts'").first();
  const before = row ? JSON.parse(row.payload) : {};
  const now = await current(env);
  const { state, notify } = evaluate(conditions(now), before, now.now);
  if (notify.length) {
    for (const key of await pushAll(env, notify, now.now)) {
      // 没送到的按没通知过处理，下一分钟重试
      state[key] = before[key] ?? { ...state[key], notified: 0 };
    }
  }
  const after = JSON.stringify(state);
  if (after !== JSON.stringify(before)) await env.DB.prepare(PUT).bind("alerts", after, Date.now()).run();
}

export default {
  async fetch(request, env) {
    const { pathname, searchParams } = new URL(request.url);
    const token = (request.headers.get("authorization") ?? "").replace(/^Bearer /, "");
    if (request.method === "POST" && pathname === "/report") return report(request, env, token);
    const phone = {
      "GET /status": async () => json(await current(env)),
      "GET /history": () => trend(env, searchParams),
      "POST /devices": () => register(request, env),
    }[`${request.method} ${pathname}`];
    if (!phone) return json({ error: "not found" }, 404);
    return (await sameSecret(token, env.READ_TOKEN)) ? phone() : json({ error: "unauthorized" }, 401);
  },

  async scheduled(event, env) {
    if (pushReady(env)) await checkAlerts(env);
    if (new Date(event.scheduledTime).getUTCMinutes() === 0) {
      await env.DB.prepare("DELETE FROM samples WHERE at < ?1").bind(Math.floor(Date.now() / 1000) - KEEP).run();
    }
  },
};
