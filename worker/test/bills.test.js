import test from "node:test";
import assert from "node:assert/strict";
import { billsReady, fetchBills, toBills } from "../src/bills.js";

const NOW = 1_798_680_000;
const ENV = { CALENDS_URL: "https://calends.example.test", CALENDS_TOKEN: "tok-secret" };

const SUBS = [
  {
    id: "s2",
    name: "云笔记",
    status: "trial",
    kind: "subscription",
    price: { amount: 9.99, currency: "USD", converted: 70.03 },
    cycle: "每月",
    monthly: { converted: 9.99 },
    next_charge: "2027-01-05",
    account: "secret@example.test",
    note: "私人备注",
    payment_method: "visa",
    owner: "我",
  },
  {
    id: "s1",
    name: "示例视频",
    status: "active",
    kind: "subscription",
    price: { amount: 12, currency: "USD", converted: 84 },
    cycle: "每年",
    monthly: { converted: 70.1 },
    my_share_factor: 0.5,
    next_charge: "2027-01-03",
    account: "secret@example.test",
  },
  {
    id: "p1",
    name: "代理",
    status: "active",
    kind: "proxy",
    price: { amount: 5, currency: "USD" },
    cycle: "每月",
    monthly: { converted: 35 },
    next_charge: "2027-01-01",
  },
  {
    id: "s4",
    name: "待定",
    status: "paused",
    kind: "subscription",
    price: { amount: 20, currency: "CNY" },
    cycle: "每月",
    monthly: null,
    my_share_factor: 0.5,
    next_charge: null,
    account: "secret@example.test",
  },
];

const CHARGES = [
  {
    date: "2027-01-03",
    subscription_id: "s1",
    name: "示例视频",
    amount: { amount: 9.99, currency: "USD", converted: 70.1 },
    my_amount: 70.1,
    projected: true,
    paid_on: null,
    kind: "renewal",
    account: "secret@example.test",
    note: "不要输出",
  },
  {
    date: "2026-12-30",
    subscription_id: "old",
    name: "过期",
    amount: { amount: 10, currency: "CNY" },
    my_amount: 10,
    paid_on: null,
  },
  {
    date: "2027-01-01",
    subscription_id: "paid",
    name: "已付",
    amount: { amount: 10, currency: "CNY" },
    my_amount: 10,
    paid_on: "2026-12-31",
  },
  {
    date: "2027-01-01",
    subscription_id: "zero",
    name: "零",
    amount: { amount: 0, currency: "CNY" },
    my_amount: 0,
    paid_on: null,
  },
  {
    date: "2027-01-01",
    subscription_id: "negative",
    name: "负数",
    amount: { amount: 1, currency: "CNY" },
    my_amount: -1,
    paid_on: null,
  },
  {
    date: "2027-01-02",
    subscription_id: "s2",
    name: "云笔记",
    amount: { amount: 9.99, currency: "USD", converted: 70.1 },
    my_amount: 35.05,
    projected: true,
    paid_on: null,
  },
];

const MONTH = { today: "2026-12-31", currency: "CNY", total: 500.5, paid: 300, pending: 200.5 };
const YEAR = { total: 6000, paid: 5800, pending: 200 };

test("billsReady：两个环境变量都有才算就绪", () => {
  assert.equal(billsReady(ENV), true);
  assert.equal(billsReady({ CALENDS_URL: "https://calends.example.test" }), false);
  assert.equal(billsReady({ CALENDS_TOKEN: "tok" }), false);
  assert.equal(billsReady({}), false);
});

test("toBills：订阅转换、分成比例、排序与字段白名单", () => {
  const out = toBills({ subs: SUBS, month: MONTH, year: YEAR, charges: [] }, NOW);
  assert.deepEqual(out.subs, [
    {
      id: "s1",
      name: "示例视频",
      status: "active",
      price: 12,
      currency: "USD",
      cycle: "每年",
      monthly: 35.05,
      next: "2027-01-03",
    },
    {
      id: "s2",
      name: "云笔记",
      status: "trial",
      price: 9.99,
      currency: "USD",
      cycle: "每月",
      monthly: 9.99,
      next: "2027-01-05",
    },
    {
      id: "s4",
      name: "待定",
      status: "paused",
      price: 20,
      currency: "CNY",
      cycle: "每月",
      monthly: null,
      next: null,
    },
  ]);
});

test("toBills：monthly 保留两位小数，因子或 converted 为 null 时为 null", () => {
  const out = toBills(
    {
      subs: [
        { id: "a", name: "A", kind: "subscription", price: { amount: 1, currency: "CNY" }, monthly: { converted: 10.005 }, my_share_factor: 1 },
        { id: "b", name: "B", kind: "subscription", price: { amount: 1, currency: "CNY" }, monthly: { converted: 10 }, my_share_factor: 1.234 },
        { id: "c", name: "C", kind: "subscription", price: { amount: 1, currency: "CNY" }, monthly: { converted: 10 }, my_share_factor: null },
        { id: "d", name: "D", kind: "subscription", price: { amount: 1, currency: "CNY" }, monthly: { converted: 10 } },
      ],
      month: MONTH,
      year: YEAR,
      charges: [],
    },
    NOW,
  );
  const byId = Object.fromEntries(out.subs.map((s) => [s.id, s.monthly]));
  assert.equal(byId.a, 10.01);
  assert.equal(byId.b, 12.34);
  assert.equal(byId.c, null);
  assert.equal(byId.d, 10);
});

test("toBills：upcoming 过滤、排序与字段白名单", () => {
  const out = toBills({ subs: [], month: MONTH, year: YEAR, charges: CHARGES }, NOW);
  assert.deepEqual(out, {
    at: NOW,
    today: "2026-12-31",
    currency: "CNY",
    month: { total: 500.5, paid: 300, pending: 200.5 },
    year: { total: 6000, paid: 5800, pending: 200 },
    upcoming: [
      {
        id: "s2",
        name: "云笔记",
        date: "2027-01-02",
        price: 9.99,
        currency: "USD",
        amount: 35.05,
      },
      {
        id: "s1",
        name: "示例视频",
        date: "2027-01-03",
        price: 9.99,
        currency: "USD",
        amount: 70.1,
      },
    ],
    subs: [],
  });
});

test("toBills：upcoming 最多 30 条", () => {
  const charges = Array.from({ length: 40 }, (_, i) => ({
    date: `2027-02-${String(i + 1).padStart(2, "0")}`,
    subscription_id: `s${i}`,
    name: `订阅${i}`,
    amount: { amount: 1, currency: "CNY" },
    my_amount: 1,
  }));
  const out = toBills({ subs: [], month: MONTH, year: YEAR, charges }, NOW);
  assert.equal(out.upcoming.length, 30);
  assert.equal(out.upcoming[0].id, "s0");
  assert.equal(out.upcoming[29].id, "s29");
});

test("toBills：upcoming 缺汇率时保留并输出 amount null，有 my_amount 但 <= 0 仍丢弃", () => {
  const charges = [
    {
      date: "2027-01-02",
      subscription_id: "n1",
      name: "缺汇率",
      amount: { amount: 9.99, currency: "USD", converted: null },
      my_amount: null,
      paid_on: null,
    },
    {
      date: "2027-01-02",
      subscription_id: "n2",
      name: "零分成",
      amount: { amount: 9.99, currency: "USD" },
      my_amount: 0,
      paid_on: null,
    },
    {
      date: "2027-01-02",
      subscription_id: "n3",
      name: "负分成",
      amount: { amount: 9.99, currency: "USD" },
      my_amount: -1,
      paid_on: null,
    },
    {
      date: "2027-01-02",
      subscription_id: "n4",
      name: "原价为零",
      amount: { amount: 0, currency: "USD" },
      my_amount: null,
      paid_on: null,
    },
  ];
  const out = toBills({ subs: [], month: MONTH, year: YEAR, charges }, NOW);
  assert.deepEqual(out.upcoming, [
    { id: "n1", name: "缺汇率", date: "2027-01-02", price: 9.99, currency: "USD", amount: null },
  ]);
});

test("toBills：id/name/price/currency 任一缺失整条去掉，subs 的 cycle 缺失给空串", () => {
  const full = {
    date: "2027-01-02",
    subscription_id: "s1",
    name: "示例",
    amount: { amount: 9.99, currency: "USD" },
    my_amount: 9.99,
    paid_on: null,
  };
  const charges = [
    full,
    { ...full, subscription_id: null },
    { ...full, name: null },
    { ...full, amount: { amount: null, currency: "USD" } },
    { ...full, amount: { amount: 9.99, currency: null } },
  ];
  const subs = [
    { id: "s1", name: "示例", price: { amount: 1, currency: "CNY" }, cycle: null, next_charge: "2027-01-02" },
    { id: null, name: "缺 id", price: { amount: 1, currency: "CNY" } },
    { id: "s2", price: { amount: 1, currency: "CNY" } },
    { id: "s3", name: "缺价", price: { currency: "CNY" } },
    { id: "s4", name: "缺币种", price: { amount: 1 } },
  ];
  const out = toBills({ subs, month: MONTH, year: YEAR, charges }, NOW);
  assert.equal(out.upcoming.length, 1);
  assert.equal(out.upcoming[0].id, "s1");
  assert.deepEqual(out.subs, [
    {
      id: "s1",
      name: "示例",
      status: null,
      price: 1,
      currency: "CNY",
      cycle: "",
      monthly: null,
      next: "2027-01-02",
    },
  ]);
});

test("toBills：本月可从 month_report 取对应月份，缺失数字或整体缺省时为 null", () => {
  const report = {
    month: "2026-12",
    today: "2026-12-31",
    currency: "CNY",
    months: [
      { month: "2026-11", total: 1, paid: 1, pending: 0 },
      { month: "2026-12", total: 500.5, paid: 300, pending: 200.5 },
    ],
  };
  const out = toBills({ subs: [], month: report, year: {}, charges: [] }, NOW);
  assert.equal(out.today, "2026-12-31");
  assert.equal(out.currency, "CNY");
  assert.deepEqual(out.month, { total: 500.5, paid: 300, pending: 200.5 });
  assert.deepEqual(out.year, { total: null, paid: null, pending: null });

  const missing = toBills({ subs: [], month: { ...report, month: "2026-01" }, year: null, charges: [] }, NOW);
  assert.deepEqual(missing.month, { total: null, paid: null, pending: null });
  assert.deepEqual(missing.year, { total: null, paid: null, pending: null });

  const empty = toBills({}, NOW);
  assert.equal(empty.at, NOW);
  assert.deepEqual(empty.upcoming, []);
  assert.deepEqual(empty.subs, []);
});

test("fetchBills：依次发起四次调用并转换结果", async (t) => {
  const real = globalThis.fetch;
  t.after(() => {
    globalThis.fetch = real;
  });
  const calls = [];
  let active = 0;
  let maxActive = 0;
  const payloads = [
    { jsonrpc: "2.0", id: 1, result: { structuredContent: { items: [SUBS[1]] } } },
    {
      jsonrpc: "2.0",
      id: 1,
      result: {
        structuredContent: {
          month: "2026-12",
          today: "2026-12-31",
          currency: "CNY",
          months: [
            { month: "2026-11", total: 111, paid: 111, pending: 0 },
            { month: "2026-12", total: 500.5, paid: 300, pending: 200.5 },
          ],
        },
      },
    },
    { jsonrpc: "2.0", id: 1, result: { structuredContent: { this_year: { total: 6000, paid: 5800, pending: 200 } } } },
    { jsonrpc: "2.0", id: 1, result: { structuredContent: { items: [CHARGES[0]] } } },
  ];
  globalThis.fetch = async (url, init) => {
    active++;
    maxActive = Math.max(maxActive, active);
    await Promise.resolve();
    active--;
    calls.push({ url, init, body: JSON.parse(init.body) });
    const body = payloads[calls.length - 1];
    return new Response(JSON.stringify(body), { status: 200, headers: { "content-type": "application/json" } });
  };

  const out = await fetchBills(ENV, NOW);
  assert.equal(maxActive, 1);
  assert.equal(calls.length, 4);
  for (const call of calls) {
    assert.equal(call.url, "https://calends.example.test/mcp");
    assert.equal(call.init.method, "POST");
    assert.equal(call.init.headers.authorization, "Bearer tok-secret");
    assert.equal(call.init.headers["content-type"], "application/json");
    assert.equal(call.init.headers.accept, "application/json");
    assert.equal(call.body.jsonrpc, "2.0");
    assert.equal(call.body.id, 1);
    assert.equal(call.body.method, "tools/call");
  }
  assert.deepEqual(calls[0].body.params, { name: "list_subscriptions", arguments: { status: "live", limit: 200 } });
  assert.deepEqual(calls[1].body.params, { name: "get_insights", arguments: { section: "month_report" } });
  assert.deepEqual(calls[2].body.params, { name: "get_insights", arguments: { section: "year_outlook" } });
  assert.deepEqual(calls[3].body.params, { name: "list_charges", arguments: { period: "next_30_days", scope: "mine" } });

  assert.deepEqual(out, {
    at: NOW,
    today: "2026-12-31",
    currency: "CNY",
    month: { total: 500.5, paid: 300, pending: 200.5 },
    year: { total: 6000, paid: 5800, pending: 200 },
    upcoming: [{ id: "s1", name: "示例视频", date: "2027-01-03", price: 9.99, currency: "USD", amount: 70.1 }],
    subs: [
      {
        id: "s1",
        name: "示例视频",
        status: "active",
        price: 12,
        currency: "USD",
        cycle: "每年",
        monthly: 35.05,
        next: "2027-01-03",
      },
    ],
  });
});

async function failingFetch(t, respond) {
  const real = globalThis.fetch;
  t.after(() => {
    globalThis.fetch = real;
  });
  globalThis.fetch = typeof respond === "function" ? respond : async () => respond;
  try {
    await fetchBills(ENV, NOW);
  } catch (err) {
    return err;
  }
  assert.fail("应当抛错");
}

test("fetchBills：HTTP 非 200 抛错，信息只含工具名和状态码", async (t) => {
  const err = await failingFetch(t, new Response("{}", { status: 503 }));
  assert.match(err.message, /list_subscriptions/);
  assert.match(err.message, /503/);
  assert.equal(err.message.includes("tok-secret"), false);
});

test("fetchBills：JSON-RPC error 抛错，不带账本内容", async (t) => {
  const err = await failingFetch(
    t,
    new Response(JSON.stringify({ jsonrpc: "2.0", id: 1, error: { code: -32000, message: "ledger-secret-content" } }), {
      status: 200,
    }),
  );
  assert.match(err.message, /list_subscriptions/);
  assert.match(err.message, /200/);
  assert.equal(err.message.includes("ledger-secret-content"), false);
  assert.equal(err.message.includes("tok-secret"), false);
});

test("fetchBills：result.isError 抛错", async (t) => {
  const err = await failingFetch(
    t,
    new Response(
      JSON.stringify({
        jsonrpc: "2.0",
        id: 1,
        result: { isError: true, content: [{ type: "text", text: "ledger-secret-content" }] },
      }),
      { status: 200 },
    ),
  );
  assert.match(err.message, /list_subscriptions/);
  assert.match(err.message, /200/);
  assert.equal(err.message.includes("ledger-secret-content"), false);
});

test("fetchBills：没有 structuredContent 抛错", async (t) => {
  const err = await failingFetch(
    t,
    new Response(JSON.stringify({ jsonrpc: "2.0", id: 1, result: { content: [] } }), { status: 200 }),
  );
  assert.match(err.message, /list_subscriptions/);
  assert.match(err.message, /200/);
});

test("fetchBills：后续工具失败时错误带对应工具名", async (t) => {
  let count = 0;
  const err = await failingFetch(t, async () => {
    count++;
    if (count === 1) {
      return new Response(
        JSON.stringify({ jsonrpc: "2.0", id: 1, result: { structuredContent: { items: [] } } }),
        { status: 200 },
      );
    }
    return new Response("{}", { status: 502 });
  });
  assert.match(err.message, /get_insights/);
  assert.match(err.message, /502/);
  assert.equal(err.message.includes("tok-secret"), false);
});
