import assert from "node:assert/strict";
import { generateKeyPairSync, verify } from "node:crypto";
import test from "node:test";
import { fullAt, since } from "../src/history.js";
import { signJwt } from "../src/push.js";

const now = 1_800_000_000;
const DAY = 86400;

test("按近期速度估算用完时间", () => {
  const w = { name: "30d", used: 80, resetsAt: now + 15 * DAY };
  assert.equal(fullAt(w, { at: now - 2 * DAY, value: 70 }, now), now + 4 * DAY);
});

test("重置前用不完、没在涨、数据太少、已用满时不预测", () => {
  const w = { name: "30d", used: 80, resetsAt: now + 3 * DAY };
  assert.equal(fullAt(w, { at: now - 2 * DAY, value: 70 }, now), null);
  assert.equal(fullAt({ ...w, resetsAt: null }, { at: now - 2 * DAY, value: 80 }, now), null);
  assert.equal(fullAt({ ...w, resetsAt: null }, { at: now - 3600, value: 70 }, now), null);
  assert.equal(fullAt({ ...w, used: 100 }, { at: now - 2 * DAY, value: 70 }, now), null);
  assert.equal(fullAt(w, undefined, now), null);
});

test("回看不跨过本周期起点", () => {
  assert.equal(since({ name: "7d", resetsAt: now + 7 * DAY - 7200 }, now), now - 7200 + 300);
  assert.equal(since({ name: "7d", resetsAt: now + DAY }, now), now - DAY);
  assert.equal(since({ name: "积分", resetsAt: now + 60 }, now), now - DAY);
});

test("APNs 令牌签名可验证", async () => {
  const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const token = await signJwt({ APNS_KEY: privateKey.export({ type: "pkcs8", format: "pem" }), APNS_KEY_ID: "K", APNS_TEAM_ID: "T" }, now);
  const [head, claims, signature] = token.split(".");
  assert.deepEqual(JSON.parse(Buffer.from(claims, "base64url")), { iss: "T", iat: now });
  assert.ok(verify("sha256", Buffer.from(`${head}.${claims}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "base64url")));
});
