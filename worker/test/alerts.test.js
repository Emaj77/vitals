import test from "node:test";
import assert from "node:assert/strict";
import { conditions, evaluate, pruneRenewKeys } from "../src/alerts.js";

const NOW = 1_800_000_000;

function status(over = {}) {
  return {
    now: NOW,
    hosts: [{ id: "h1", name: "客厅", at: NOW, cpu: 10, mem: 50, disk: 50 }],
    quotas: [],
    quotasAt: NOW,
    ...over,
  };
}

const find = (list, key) => list.find((x) => x.key === key);

test("离线：299 秒不算，300 秒算；离线期间不输出内存/磁盘/服务", () => {
  const at299 = status({
    hosts: [
      {
        id: "h1",
        name: "客厅",
        at: NOW - 299,
        mem: 99,
        disk: 99,
        services: [{ name: "api", ok: false }],
      },
    ],
  });
  const c299 = conditions(at299);
  assert.equal(find(c299, "offline:h1").level, 0);
  assert.ok(find(c299, "mem:h1"));
  assert.ok(find(c299, "disk:h1"));
  assert.ok(find(c299, "service:h1:api"));

  const at300 = status({
    hosts: [
      {
        id: "h1",
        name: "客厅",
        at: NOW - 300,
        mem: 99,
        disk: 99,
        services: [{ name: "api", ok: false }],
      },
    ],
  });
  const c300 = conditions(at300);
  assert.deepEqual(find(c300, "offline:h1"), {
    key: "offline:h1",
    level: 2,
    hold: 0,
    title: "客厅 离线",
    body: "",
    clear: "客厅 恢复在线",
  });
  assert.equal(find(c300, "mem:h1"), undefined);
  assert.equal(find(c300, "disk:h1"), undefined);
  assert.equal(find(c300, "service:h1:api"), undefined);
});

test("内存：>=90 告警，四舍五入显示；87–90 为 near；以下正常", () => {
  const c = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, mem: 90.4 }] }));
  assert.deepEqual(find(c, "mem:h1"), {
    key: "mem:h1",
    level: 1,
    hold: 600,
    title: "客厅 内存 90%",
    body: "已持续 10 分钟",
    clear: null,
  });

  const c2 = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, mem: 92.6 }] }));
  assert.equal(find(c2, "mem:h1").title, "客厅 内存 93%");

  const near = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, mem: 87 }] }));
  assert.equal(find(near, "mem:h1").level, 0);
  assert.equal(find(near, "mem:h1").near, true);

  const near2 = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, mem: 89.9 }] }));
  assert.equal(find(near2, "mem:h1").near, true);

  const low = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, mem: 86.9 }] }));
  assert.equal(find(low, "mem:h1").level, 0);
  assert.equal(find(low, "mem:h1").near, undefined);
});

test("磁盘：>=95 严重，>=90 警告，87–90 为 near", () => {
  const crit = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, disk: 95 }] }));
  assert.equal(find(crit, "disk:h1").level, 2);
  assert.equal(find(crit, "disk:h1").title, "客厅 磁盘 95%");
  assert.equal(find(crit, "disk:h1").hold, 0);
  assert.equal(find(crit, "disk:h1").clear, null);

  const edge = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, disk: 94.9 }] }));
  assert.equal(find(edge, "disk:h1").level, 1);

  const warn = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, disk: 90 }] }));
  assert.equal(find(warn, "disk:h1").level, 1);

  const near = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, disk: 87 }] }));
  assert.equal(find(near, "disk:h1").level, 0);
  assert.equal(find(near, "disk:h1").near, true);

  const low = conditions(status({ hosts: [{ id: "h1", name: "客厅", at: NOW, disk: 86.99 }] }));
  assert.equal(find(low, "disk:h1").level, 0);
  assert.equal(find(low, "disk:h1").near, undefined);
});

test("服务：ok=false 严重，hold 90；ok=true 输出恢复项", () => {
  const down = conditions(
    status({
      hosts: [
        {
          id: "h1",
          name: "客厅",
          at: NOW,
          services: [
            { name: "api", ok: false },
            { name: "db", ok: true },
          ],
        },
      ],
    }),
  );
  assert.deepEqual(find(down, "service:h1:api"), {
    key: "service:h1:api",
    level: 2,
    hold: 90,
    title: "api 挂了",
    body: "客厅",
    clear: "api 已恢复",
  });
  const up = find(down, "service:h1:db");
  assert.equal(up.level, 0);
  assert.equal(up.clear, "db 已恢复");
});

test("额度：状态过期整类不输出；resetsAt 到点按 0；四舍五入后再比较", () => {
  const quotas = [
    {
      name: "A",
      windows: [
        { name: "5h", used: 79.5, resetsAt: null },
        { name: "week", used: 94.4, resetsAt: null },
        { name: "reset", used: 120, resetsAt: NOW },
        { name: "soon", used: 96, resetsAt: NOW + 1 },
      ],
    },
  ];

  const c = conditions(status({ quotas }));
  // 79.5 -> 80 警告
  assert.equal(find(c, "quota:A:5h").level, 1);
  assert.equal(find(c, "quota:A:5h").title, "A 5h 已用 80%");
  // 94.4 -> 94 仍只是警告
  assert.equal(find(c, "quota:A:week").level, 1);
  assert.equal(find(c, "quota:A:week").title, "A week 已用 94%");
  // 已重置按 0
  assert.equal(find(c, "quota:A:reset").level, 0);
  assert.equal(find(c, "quota:A:reset").title, "A reset 已用 0%");
  assert.equal(find(c, "quota:A:reset").clear, "A reset 已重置");
  // 96 -> 严重
  assert.equal(find(c, "quota:A:soon").level, 2);

  // 94.5 -> 95 严重
  const c2 = conditions(
    status({
      quotas: [{ name: "A", windows: [{ name: "w", used: 94.5, resetsAt: null }] }],
    }),
  );
  assert.equal(find(c2, "quota:A:w").level, 2);

  // 79.4 -> 79 正常
  const c3 = conditions(
    status({
      quotas: [{ name: "A", windows: [{ name: "w", used: 79.4, resetsAt: null }] }],
    }),
  );
  assert.equal(find(c3, "quota:A:w").level, 0);

  // quotasAt 为 null 或过期 300 秒整类不输出，299 秒仍输出
  const quotaOnly = (s) => conditions(s).filter((x) => x.key.startsWith("quota:"));
  assert.equal(quotaOnly(status({ quotas, quotasAt: null })).length, 0);
  assert.equal(quotaOnly(status({ quotas, quotasAt: NOW - 300 })).length, 0);
  assert.equal(quotaOnly(status({ quotas, quotasAt: NOW - 299 })).length, 4);
});

test("evaluate：新状态记住 since，hold 未到不通知、刚到通知，之后不重复通知", () => {
  const cond = {
    key: "mem:h1",
    level: 1,
    hold: 600,
    title: "客厅 内存 91%",
    body: "已持续 10 分钟",
    clear: null,
  };

  const r1 = evaluate([cond], {}, NOW);
  assert.deepEqual(r1.state, { "mem:h1": { level: 1, since: NOW, notified: 0 } });
  assert.deepEqual(r1.notify, []);

  const r2 = evaluate([cond], r1.state, NOW + 599);
  assert.deepEqual(r2.notify, []);
  assert.equal(r2.state["mem:h1"].since, NOW);

  const r3 = evaluate([cond], r2.state, NOW + 600);
  assert.deepEqual(r3.notify, [{ key: "mem:h1", title: "客厅 内存 91%", body: "已持续 10 分钟" }]);
  assert.equal(r3.state["mem:h1"].notified, 1);

  const r4 = evaluate([cond], r3.state, NOW + 1000);
  assert.deepEqual(r4.notify, []);
  assert.equal(r4.state["mem:h1"].notified, 1);
});

test("evaluate：不修改入参，未出现在 conds 的 key 原样保留", () => {
  const state = { "quota:A:5h": { level: 1, since: NOW - 100, notified: 1 } };
  const snapshot = structuredClone(state);
  const conds = [{ key: "disk:h1", level: 1, hold: 0, title: "t", body: "b", clear: null }];
  const r = evaluate(conds, state, NOW);
  assert.deepEqual(state, snapshot);
  assert.deepEqual(r.state["quota:A:5h"], snapshot["quota:A:5h"]);
  assert.deepEqual(r.state["disk:h1"], { level: 1, since: NOW, notified: 1 });
  assert.equal(r.notify.length, 1);
});

test("evaluate：从严重降到警告不重复通知，notified 保持 2", () => {
  const state = { "disk:h1": { level: 2, since: NOW - 10, notified: 2 } };
  const cond = { key: "disk:h1", level: 1, hold: 0, title: "客厅 磁盘 91%", body: "", clear: null };
  const r = evaluate([cond], state, NOW);
  assert.deepEqual(r.notify, []);
  assert.deepEqual(r.state["disk:h1"], { level: 1, since: NOW - 10, notified: 2 });

  // 再升回 2 也不通知
  const r2 = evaluate([{ ...cond, level: 2 }], r.state, NOW + 10);
  assert.deepEqual(r2.notify, []);
  assert.equal(r2.state["disk:h1"].notified, 2);
});

test("evaluate：先警告后升级严重会再通知一次", () => {
  const state = { "disk:h1": { level: 1, since: NOW - 10, notified: 1 } };
  const cond = { key: "disk:h1", level: 2, hold: 0, title: "客厅 磁盘 96%", body: "", clear: null };
  const r = evaluate([cond], state, NOW);
  assert.deepEqual(r.notify, [{ key: "disk:h1", title: "客厅 磁盘 96%", body: "" }]);
  assert.equal(r.state["disk:h1"].notified, 2);
});

test("evaluate：level 0 且旧 notified 为 2、clear 非空时发恢复通知并删除状态", () => {
  const state = { "service:h1:api": { level: 2, since: NOW - 100, notified: 2 } };
  const cond = { key: "service:h1:api", level: 0, hold: 90, title: "", body: "", clear: "api 已恢复" };
  const r = evaluate([cond], state, NOW);
  assert.deepEqual(r.notify, [{ key: "service:h1:api", title: "api 已恢复", body: "" }]);
  assert.equal("service:h1:api" in r.state, false);
});

test("evaluate：clear 为 null 或旧 notified 不足 2 时恢复不通知，但状态仍删除", () => {
  const s1 = { "mem:h1": { level: 1, since: NOW - 100, notified: 1 } };
  const r1 = evaluate([{ key: "mem:h1", level: 0, hold: 600, title: "", body: "", clear: null }], s1, NOW);
  assert.deepEqual(r1.notify, []);
  assert.equal("mem:h1" in r1.state, false);

  const s2 = { "service:h1:api": { level: 2, since: NOW - 100, notified: 1 } };
  const r2 = evaluate(
    [{ key: "service:h1:api", level: 0, hold: 90, title: "", body: "", clear: "api 已恢复" }],
    s2,
    NOW,
  );
  assert.deepEqual(r2.notify, []);
  assert.equal("service:h1:api" in r2.state, false);
});

test("evaluate：near 且 level 0 时保留旧状态不通知；没有旧状态则忽略", () => {
  const old = { "mem:h1": { level: 1, since: NOW - 1000, notified: 1 } };
  const cond = { key: "mem:h1", level: 0, hold: 600, title: "", body: "", clear: null, near: true };

  const r = evaluate([cond], old, NOW);
  assert.deepEqual(r.notify, []);
  assert.deepEqual(r.state["mem:h1"], old["mem:h1"]);

  const r2 = evaluate([cond], {}, NOW);
  assert.deepEqual(r2.notify, []);
  assert.deepEqual(r2.state, {});
});

test("整套流程：conditions 产出交给 evaluate，服务挂掉到恢复", () => {
  const down = conditions(
    status({ hosts: [{ id: "h1", name: "客厅", at: NOW, services: [{ name: "api", ok: false }] }] }),
  );
  const r1 = evaluate(down, {}, NOW);
  assert.deepEqual(r1.notify, []);
  assert.equal(r1.state["service:h1:api"].level, 2);

  const r2 = evaluate(
    conditions(
      status({
        hosts: [{ id: "h1", name: "客厅", at: NOW + 90, services: [{ name: "api", ok: false }] }],
      }),
    ),
    r1.state,
    NOW + 90,
  );
  assert.deepEqual(r2.notify, [{ key: "service:h1:api", title: "api 挂了", body: "客厅" }]);

  const r3 = evaluate(
    conditions(
      status({
        hosts: [{ id: "h1", name: "客厅", at: NOW + 120, services: [{ name: "api", ok: true }] }],
      }),
    ),
    r2.state,
    NOW + 120,
  );
  assert.deepEqual(r3.notify, [{ key: "service:h1:api", title: "api 已恢复", body: "" }]);
  assert.equal("service:h1:api" in r3.state, false);
});

// 北京时间 2026-12-31 10:00 起算的辅助函数
const shanghai = (y, m, d, hh, mm = 0) => Math.floor(Date.UTC(y, m - 1, d, hh, mm) / 1000) - 8 * 3600;
const utc = (y, m, d, hh, mm = 0) => Math.floor(Date.UTC(y, m - 1, d, hh, mm) / 1000);

function billsStatus(now, billsOver = {}, over = {}) {
  return {
    now,
    hosts: [],
    quotas: [],
    quotasAt: null,
    bills: {
      at: now,
      today: "2026-12-31",
      currency: "CNY",
      upcoming: [{ id: "s1", name: "示例视频", date: "2026-12-31", price: 9.99, currency: "USD", amount: 70.1 }],
      ...billsOver,
    },
    ...over,
  };
}

const renews = (list) => list.filter((x) => x.key.startsWith("renew:"));

test("续费提醒：0/1/3 天提醒，4 天和已过期不提醒", () => {
  const now = shanghai(2026, 12, 31, 10, 0);
  const dates = [
    ["d0", "2026-12-31", "今天续费"],
    ["d1", "2027-01-01", "明天续费"],
    ["d2", "2027-01-02", "2 天后续费"],
    ["d3", "2027-01-03", "3 天后续费"],
    ["d4", "2027-01-04", null],
    ["past", "2026-12-30", null],
  ];
  const upcoming = dates.map(([id, date]) => ({
    id,
    name: "示例",
    date,
    price: 9.99,
    currency: "USD",
    amount: 70.1,
  }));
  const c = conditions(billsStatus(now, { upcoming }));
  const keys = renews(c).map((x) => x.key);
  assert.deepEqual(keys, [
    "renew:d0:2026-12-31",
    "renew:d1:2027-01-01",
    "renew:d2:2027-01-02",
    "renew:d3:2027-01-03",
  ]);
  assert.deepEqual(find(c, "renew:d0:2026-12-31"), {
    key: "renew:d0:2026-12-31",
    level: 1,
    hold: 0,
    title: "示例 今天续费",
    body: "¥70.10",
    clear: null,
  });
  assert.equal(find(c, "renew:d1:2027-01-01").title, "示例 明天续费");
  assert.equal(find(c, "renew:d2:2027-01-02").title, "示例 2 天后续费");
  assert.equal(find(c, "renew:d3:2027-01-03").title, "示例 3 天后续费");
});

test("续费提醒：只在本地 9:00–22:00 输出（8:59/9:00/22:00/22:01 边界）", () => {
  const count = (now) => renews(conditions(billsStatus(now))).length;
  assert.equal(count(shanghai(2026, 12, 31, 8, 59)), 0);
  assert.equal(count(shanghai(2026, 12, 31, 9, 0)), 1);
  assert.equal(count(shanghai(2026, 12, 31, 22, 0)), 1);
  assert.equal(count(shanghai(2026, 12, 31, 22, 1)), 0);
});

test("续费提醒：本地今天和时段由 now 与 status.tz 算出，不用 bills.today", () => {
  // 账本 today 故意写错，仍按本地时区的今天判断天数
  const now = shanghai(2026, 12, 31, 10, 0);
  const c = conditions(billsStatus(now, { today: "1999-01-01" }));
  assert.equal(renews(c).length, 1);
  assert.equal(renews(c)[0].key, "renew:s1:2026-12-31");

  // UTC 16:00 = 上海次日 00:00：UTC 在窗口内，上海不在窗口内
  const instant = utc(2026, 12, 31, 16, 0);
  const upcoming = [{ id: "s1", name: "示例", date: "2026-12-31", price: 1, currency: "USD", amount: 1 }];
  assert.equal(renews(conditions(billsStatus(instant, { upcoming }, { tz: "UTC" }))).length, 1);
  assert.equal(renews(conditions(billsStatus(instant, { upcoming }, { tz: "Asia/Shanghai" }))).length, 0);
  assert.equal(renews(conditions(billsStatus(instant, { upcoming }))).length, 0);
});

test("续费提醒：bills 过期超过 24 小时不输出", () => {
  const now = shanghai(2026, 12, 31, 10, 0);
  assert.equal(renews(conditions(billsStatus(now, { at: now - 86399 }))).length, 1);
  assert.equal(renews(conditions(billsStatus(now, { at: now - 86400 }))).length, 0);
  assert.equal(renews(conditions(billsStatus(now, { at: null }))).length, 0);
  const noBills = billsStatus(now);
  delete noBills.bills;
  assert.equal(renews(conditions(noBills)).length, 0);
});

test("续费提醒：金额格式（整数、两位小数、币种符号、回退原价）", () => {
  const now = shanghai(2026, 12, 31, 10, 0);
  const upcoming = [
    { id: "a", name: "整数", date: "2026-12-31", price: 1, currency: "USD", amount: 70 },
    { id: "b", name: "小数", date: "2026-12-31", price: 1, currency: "USD", amount: 70.5 },
    { id: "c", name: "美元", date: "2026-12-31", price: 1, currency: "USD", amount: 9.99 },
    { id: "d", name: "其他", date: "2026-12-31", price: 1, currency: "USD", amount: 12.34 },
    { id: "e", name: "回退", date: "2026-12-31", price: 9.99, currency: "USD", amount: null },
    { id: "f", name: "回退整数", date: "2026-12-31", price: 70, currency: "CNY", amount: null },
  ];
  const bodyFor = (currency) => {
    const c = conditions(billsStatus(now, { currency, upcoming }));
    return Object.fromEntries(renews(c).map((x) => [x.key.split(":")[1], x.body]));
  };
  const cny = bodyFor("CNY");
  assert.equal(cny.a, "¥70");
  assert.equal(cny.b, "¥70.50");
  assert.equal(cny.c, "¥9.99");
  assert.equal(cny.d, "¥12.34");
  assert.equal(cny.e, "$9.99");
  assert.equal(cny.f, "¥70");

  assert.equal(bodyFor("USD").a, "$70");
  assert.equal(bodyFor("USD").c, "$9.99");
  const eur = bodyFor("EUR");
  assert.equal(eur.a, "70 EUR");
  assert.equal(eur.b, "70.50 EUR");
  assert.equal(eur.d, "12.34 EUR");
  // 回退时用原币种
  assert.equal(eur.e, "$9.99");
});

test("续费提醒：同一笔经 evaluate 只通知一次", () => {
  const now = shanghai(2026, 12, 31, 10, 0);
  const r1 = evaluate(conditions(billsStatus(now)), {}, now);
  assert.deepEqual(renews(r1.notify).length, 1);
  assert.deepEqual(renews(r1.notify)[0], {
    key: "renew:s1:2026-12-31",
    title: "示例视频 今天续费",
    body: "¥70.10",
  });
  const r2 = evaluate(conditions(billsStatus(now + 60)), r1.state, now + 60);
  assert.equal(renews(r2.notify).length, 0);
});

test("pruneRenewKeys：删除 date < today 的续费 key，保留其余且不改入参", () => {
  const state = {
    "renew:s1:2026-12-30": { level: 1, since: 1, notified: 1 },
    "renew:a:b:2026-12-30": { level: 1, since: 1, notified: 1 },
    "renew:s1:2026-12-31": { level: 1, since: 1, notified: 1 },
    "renew:s2:2027-01-03": { level: 1, since: 1, notified: 1 },
    "offline:h1": { level: 2, since: 1, notified: 2 },
  };
  const snapshot = structuredClone(state);
  const out = pruneRenewKeys(state, "2026-12-31");
  assert.deepEqual(Object.keys(out).sort(), ["offline:h1", "renew:s1:2026-12-31", "renew:s2:2027-01-03"]);
  assert.deepEqual(out["renew:s2:2027-01-03"], state["renew:s2:2027-01-03"]);
  assert.deepEqual(state, snapshot);
});

test("同一服务的多个账号各自告警，不会每分钟重复", () => {
  const account = (id, used) => ({ id: `OC#${id}`, name: "OC", account: id, windows: [{ name: "30d", used, resetsAt: null }] });
  const conds = conditions(status({ quotas: [account("a", 100), account("b", 0)] }));
  const first = evaluate(conds, {}, NOW);
  assert.deepEqual(first.notify.map((n) => n.title), ["OC（a） 30d 已用 100%"]);
  assert.equal(evaluate(conds, first.state, NOW + 60).notify.length, 0);
});
