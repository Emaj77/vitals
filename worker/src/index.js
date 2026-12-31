// 每台主机一把写入 token（AGENT_TOKENS: {"token": "主机 id"}），手机只有 READ_TOKEN。
const HOST_ORDER = ["macmini", "vps"];
const MAX_BODY = 32 * 1024;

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

async function report(request, env, token) {
  const id = await hostFor(token, env);
  if (!id) return json({ error: "unauthorized" }, 401);
  const text = await request.text();
  if (text.length > MAX_BODY) return json({ error: "too large" }, 413);
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    return json({ error: "bad json" }, 400);
  }
  if (!body?.host || typeof body.host !== "object") return json({ error: "host missing" }, 400);

  const put = env.DB.prepare(
    "INSERT INTO reports (key, payload, at) VALUES (?1, ?2, ?3) ON CONFLICT(key) DO UPDATE SET payload = ?2, at = ?3",
  );
  const now = Date.now();
  const writes = [put.bind(`host:${id}`, JSON.stringify(body.host), now)];
  // 读不到额度时采集端不带 quotas，保留上一次的数据和时间
  if (Array.isArray(body.quotas)) writes.push(put.bind("quotas", JSON.stringify(body.quotas), now));
  await env.DB.batch(writes);
  return json({ ok: true });
}

async function status(env) {
  const { results } = await env.DB.prepare("SELECT key, payload, at FROM reports").all();
  const rows = Object.fromEntries(results.map((r) => [r.key, r]));
  const seconds = (ms) => Math.floor(ms / 1000);
  return json({
    now: seconds(Date.now()),
    hosts: HOST_ORDER.filter((id) => rows[`host:${id}`]).map((id) => ({
      id,
      at: seconds(rows[`host:${id}`].at),
      ...JSON.parse(rows[`host:${id}`].payload),
    })),
    quotas: rows.quotas ? JSON.parse(rows.quotas.payload) : [],
    quotasAt: rows.quotas ? seconds(rows.quotas.at) : null,
  });
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    const token = (request.headers.get("authorization") ?? "").replace(/^Bearer /, "");
    if (request.method === "POST" && pathname === "/report") return report(request, env, token);
    if (request.method === "GET" && pathname === "/status") {
      return (await sameSecret(token, env.READ_TOKEN)) ? status(env) : json({ error: "unauthorized" }, 401);
    }
    return json({ error: "not found" }, 404);
  },
};
