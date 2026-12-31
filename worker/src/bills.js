// Calends 账本只读拉取与结构转换。

const TIMEOUT_MS = 15_000;
const MAX_UPCOMING = 30;

export const billsReady = (env) => Boolean(env.CALENDS_URL && env.CALENDS_TOKEN);

const isNum = (v) => typeof v === "number" && Number.isFinite(v);
const round2 = (v) => Math.round(v * 100) / 100;
const amountOrNull = (v) => (isNum(v) ? v : null);

async function callTool(env, name, args) {
  let res;
  try {
    res = await fetch(`${env.CALENDS_URL}/mcp`, {
      method: "POST",
      headers: {
        authorization: `Bearer ${env.CALENDS_TOKEN}`,
        "content-type": "application/json",
        accept: "application/json",
      },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: args } }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
  } catch {
    throw new Error(`calends ${name}: request failed`);
  }
  // 错误信息只带工具名和状态码，不带令牌或账本内容
  if (res.status !== 200) throw new Error(`calends ${name}: status ${res.status}`);
  let body;
  try {
    body = await res.json();
  } catch {
    throw new Error(`calends ${name}: status ${res.status} bad json`);
  }
  if (body?.error) throw new Error(`calends ${name}: status ${res.status} rpc error`);
  if (body?.result?.isError) throw new Error(`calends ${name}: status ${res.status} tool error`);
  const data = body?.result?.structuredContent;
  if (!data || typeof data !== "object") throw new Error(`calends ${name}: status ${res.status} no structuredContent`);
  return data;
}

export async function fetchBills(env, now) {
  const subsRes = await callTool(env, "list_subscriptions", { status: "live", limit: 200 });
  const monthRes = await callTool(env, "get_insights", { section: "month_report" });
  const yearRes = await callTool(env, "get_insights", { section: "year_outlook" });
  const chargesRes = await callTool(env, "list_charges", { period: "next_30_days", scope: "mine" });
  const month = (Array.isArray(monthRes.months) ? monthRes.months : []).find((m) => m && m.month === monthRes.month);
  return toBills(
    {
      subs: Array.isArray(subsRes.items) ? subsRes.items : [],
      month: { today: monthRes.today, currency: monthRes.currency, ...(month ?? {}) },
      year: yearRes.this_year ?? null,
      charges: Array.isArray(chargesRes.items) ? chargesRes.items : [],
    },
    now,
  );
}

// month 既可以是已取出的本月汇总（含 today、currency），也可以是整段 month_report
function monthSummary(month) {
  if (!month || typeof month !== "object") return {};
  if (Array.isArray(month.months)) {
    const row = month.months.find((m) => m && m.month === month.month) ?? {};
    return { today: month.today, currency: month.currency, ...row };
  }
  return month;
}

export function toBills({ subs, month, year, charges } = {}, now) {
  const m = monthSummary(month);
  const y = year && typeof year === "object" ? year : {};
  const today = typeof m.today === "string" ? m.today : null;

  // iOS 把 id、name、price、currency 当必有字段解码，缺一项就去掉整条
  const list = (Array.isArray(subs) ? subs : [])
    .filter(
      (s) =>
        s &&
        typeof s.id === "string" &&
        typeof s.name === "string" &&
        isNum(s.price?.amount) &&
        typeof s.price?.currency === "string" &&
        s.kind !== "proxy",
    )
    .map((s) => {
      const factor = s.my_share_factor === undefined ? 1 : s.my_share_factor;
      const monthly =
        isNum(s.monthly?.converted) && isNum(factor) ? round2(s.monthly.converted * factor) : null;
      return {
        id: s.id,
        name: s.name,
        status: s.status ?? null,
        price: s.price.amount,
        currency: s.price.currency,
        cycle: s.cycle ?? "",
        monthly,
        next: s.next_charge ?? null,
      };
    })
    .sort((a, b) => {
      if (a.next == null) return b.next == null ? 0 : 1;
      if (b.next == null) return -1;
      return a.next < b.next ? -1 : a.next > b.next ? 1 : 0;
    });

  const upcoming = (Array.isArray(charges) ? charges : [])
    .filter(
      (c) =>
        c &&
        typeof c.date === "string" &&
        (!today || c.date >= today) &&
        !c.paid_on &&
        typeof c.subscription_id === "string" &&
        typeof c.name === "string" &&
        isNum(c.amount?.amount) &&
        typeof c.amount?.currency === "string" &&
        // 缺汇率（my_amount 为 null）保留，改看原价；有 my_amount 时以它为准
        (isNum(c.my_amount) ? c.my_amount > 0 : c.amount.amount > 0),
    )
    .map((c) => ({
      id: c.subscription_id,
      name: c.name,
      date: c.date,
      price: c.amount.amount,
      currency: c.amount.currency,
      amount: isNum(c.my_amount) ? c.my_amount : null,
    }))
    .sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0))
    .slice(0, MAX_UPCOMING);

  return {
    at: now,
    today,
    currency: m.currency ?? null,
    month: { total: amountOrNull(m.total), paid: amountOrNull(m.paid), pending: amountOrNull(m.pending) },
    year: { total: amountOrNull(y.total), paid: amountOrNull(y.paid), pending: amountOrNull(y.pending) },
    upcoming,
    subs: list,
  };
}
