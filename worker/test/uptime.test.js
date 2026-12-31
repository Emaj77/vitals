import assert from "node:assert/strict";
import test from "node:test";
import { dailyMessage, isMuted, isQuiet, parsePrefs } from "../src/prefs.js";
import { summary, tally } from "../src/uptime.js";

const NOW = 1_800_000_000; // 上海时间 2027-01-15 16:00
const status = (now, ok, at = now) => ({ now, hosts: [{ id: "a", at, services: [{ name: "S", ok }] }] });

test("可用率按分钟累计，掉线时不计服务", () => {
  let s = tally(undefined, status(NOW, true));
  s = tally(s, status(NOW + 60, false));
  s = tally(s, status(NOW + 120, true, NOW - 600));
  const out = summary(s, NOW + 120);
  assert.equal(out["host:a"].hours.at(-1), 0.667);
  assert.equal(out["service:a:S"].ratio, 0.5);
  assert.equal(out["host:a"].hours.filter((h) => h === null).length, 23);
});

test("小时格只留 24 个，消失 30 天的键去掉", () => {
  let s;
  for (let h = 0; h < 30; h++) s = tally(s, status(NOW + h * 3600, true));
  assert.equal(s["host:a"].hours.length, 24);
  assert.deepEqual(summary(s, NOW + 29 * 3600)["host:a"].hours, Array(24).fill(1));
  s = tally(s, { now: NOW + 40 * 86400, hosts: [] });
  assert.deepEqual(s, {});
});

test("通知设置校验", () => {
  assert.deepEqual(parsePrefs({ mute: ["quota", "quota"], quiet: [23, 8], daily: true }), { mute: ["quota"], quiet: [23, 8], daily: true });
  for (const bad of [null, {}, { mute: ["x"], daily: true }, { mute: [], quiet: [24, 1], daily: true }, { mute: [], quiet: [1], daily: true }, { mute: [] }]) {
    assert.equal(parsePrefs(bad), null);
  }
  assert.ok(isMuted({ mute: ["quota"] }, "quota:Claude:5h"));
});

test("免打扰可以跨零点", () => {
  const at = (h) => NOW + (h - 16) * 3600;
  const night = { quiet: [23, 8] };
  assert.deepEqual([22, 23, 24, 31, 32].map((h) => isQuiet(night, at(h))), [false, true, true, true, false]);
  assert.ok(isQuiet({ quiet: [12, 17] }, NOW));
  assert.ok(!isQuiet({ quiet: null }, NOW));
});

test("每日小结 9 点发一次", () => {
  const nine = NOW - 7 * 3600;
  const usage = { month: { points: [{ at: nine - 9 * 3600 - 86400, cost: 12.5, calls: 30 }] } };
  const on = { daily: true };
  assert.equal(dailyMessage(on, usage, undefined, nine).title, "昨天 AI 用量 $12.50");
  assert.equal(dailyMessage(on, usage, "2027-01-15", nine), null);
  assert.equal(dailyMessage(on, usage, undefined, nine + 3600), null);
  assert.equal(dailyMessage(on, null, undefined, nine), null);
  assert.equal(dailyMessage({ daily: false }, usage, undefined, nine), null);
});
