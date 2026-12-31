// APNs 推送。密钥：APNS_KEY（.p8 内容）、APNS_KEY_ID、APNS_TEAM_ID、APNS_TOPIC（App 包名）。
export const pushReady = (env) => Boolean(env.APNS_KEY && env.APNS_KEY_ID && env.APNS_TEAM_ID && env.APNS_TOPIC);

const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const encode = (value) => b64url(new TextEncoder().encode(JSON.stringify(value)));

export async function signJwt(env, now) {
  const der = Uint8Array.from(atob(env.APNS_KEY.replace(/-----[^-]+-----|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const head = `${encode({ alg: "ES256", kid: env.APNS_KEY_ID })}.${encode({ iss: env.APNS_TEAM_ID, iat: now })}`;
  return `${head}.${b64url(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(head)))}`;
}

// Apple 限制 20 分钟内不能频繁换令牌，Worker 实例又随时会重建，所以存库复用
async function jwt(env, now) {
  const row = await env.DB.prepare("SELECT payload, at FROM reports WHERE key = 'apns-jwt'").first();
  if (row && now - row.at / 1000 < 50 * 60) return row.payload;
  const token = await signJwt(env, now);
  await env.DB.prepare(
    "INSERT INTO reports (key, payload, at) VALUES ('apns-jwt', ?1, ?2) ON CONFLICT(key) DO UPDATE SET payload = ?1, at = ?2",
  ).bind(token, now * 1000).run();
  return token;
}

async function send(env, token, device, message) {
  const widget = device.kind === "widget";
  const response = await fetch(`https://api.${device.sandbox ? "sandbox." : ""}push.apple.com/3/device/${device.token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${token}`,
      "apns-topic": env.APNS_TOPIC + (widget ? ".push-type.widgets" : ""),
      "apns-push-type": widget ? "widgets" : "alert",
      "apns-priority": "10",
      ...(widget ? {} : { "apns-expiration": String(Math.floor(Date.now() / 1000) + 6 * 3600) }),
    },
    body: JSON.stringify(
      widget
        ? { aps: { "content-changed": true } }
        : {
            aps: {
              alert: { title: message.title, body: message.body },
              "thread-id": message.key,
              // 免打扰时只进通知中心，不响也不亮屏
              ...(message.quiet ? { "interruption-level": "passive" } : { sound: "default" }),
            },
            key: message.key,
          },
    ),
  });
  if (response.ok) return true;
  const { reason } = await response.json().catch(() => ({}));
  console.error("apns", device.kind, response.status, reason);
  if (response.status === 410 || reason === "BadDeviceToken") {
    await env.DB.prepare("DELETE FROM devices WHERE token = ?1").bind(device.token).run();
  }
  return false;
}

/** 返回没有任何设备收到的消息 key，留待下一分钟重试。 */
export async function pushAll(env, messages, now) {
  const { results: devices } = await env.DB.prepare("SELECT token, kind, sandbox FROM devices").all();
  const token = await jwt(env, now);
  const attempt = (device, message) => send(env, token, device, message).catch((e) => (console.error("apns", String(e)), false));
  const failed = [];
  for (const message of messages) {
    const sent = await Promise.all(devices.filter((d) => d.kind === "alert").map((d) => attempt(d, message)));
    if (!sent.includes(true)) failed.push(message.key);
  }
  await Promise.all(devices.filter((d) => d.kind === "widget").map((d) => attempt(d)));
  return failed;
}
