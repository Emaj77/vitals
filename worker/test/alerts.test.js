import test from "node:test";
import assert from "node:assert/strict";
import { conditions, evaluate } from "../src/alerts.js";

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
