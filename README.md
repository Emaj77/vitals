# Vitals

iOS 小组件：AI 订阅额度、VPS、Mac mini 状态。

```
VPS  agent ──┐
             ├─ 每分钟 POST /report ─▶ Cloudflare Worker + D1 ◀─ GET /status ─ iPhone
Mac mini agent（附 Magpie 额度）─┘        vitals.example.com
```

- `agent/` 采集端，Python 标准库。`python3 vitals_agent.py --print` 只看不发。
- `worker/` 存最新状态，另每 5 分钟留一个历史点（35 天），每分钟检查一次告警。测试 `npm test`。`NODE_OPTIONS=--dns-result-order=ipv4first npm run deploy`
- `ios/` App 和小组件，工程由 `project.yml` 生成。
  - `./release.sh device` 装到 iPhone；`./release.sh upload` 传 TestFlight（要先在 App Store Connect 建好 `你的包名`）。

## 部署

以下文件都不入库，从同名示例复制后填写：

| 复制自 | 得到 |
|---|---|
| `worker/wrangler.example.jsonc` | `worker/wrangler.jsonc` |
| `ios/Secrets.example.xcconfig` | `ios/Secrets.xcconfig` |
| `ios/release.example.env` | `ios/release.env` |

1. `cd worker && npm ci && npx wrangler d1 create vitals`，再 `npx wrangler d1 execute vitals --remote --file schema.sql`。
2. `npx wrangler secret put AGENT_TOKENS` 和 `READ_TOKEN`，然后 `npm run deploy`。
3. 每台主机放好 `agent/vitals_agent.py`，配置 `VITALS_URL`、`VITALS_TOKEN`、`VITALS_NAME`；要额度的那台再加 `VITALS_QUOTAS_URL`（Magpie 的 `/v1/magpie/quotas`）。
4. 推送（可选）：在 Apple Developer 新建 APNs 密钥，设置 Worker secret `APNS_KEY`（.p8 内容）、`APNS_KEY_ID`、`APNS_TEAM_ID`、`APNS_TOPIC`（App 包名）。不设置时，App 只在后台刷新时用本地通知提醒离线。
5. 账本（可选）：自建 [Calends](https://github.com/imetn/calends)，在它的「连接」页建一个只读令牌，设置 Worker secret `CALENDS_URL`（如 `https://calends.example.com`）和 `CALENDS_TOKEN`。
6. `cd ios && ./release.sh device`。

## 约定

- 数字都是「已用」；80% 橙，95% 红；5 分钟没上报算离线；数据超过 1 小时没更新，时间变橙。
- 服务监控：主机上设 `VITALS_SERVICES='名称=http://…;名称=tcp://主机:端口'`，只上报名称和是否正常。
- 告警规则在 `worker/src/alerts.js`：离线 5 分钟、磁盘 90%/95%、内存 90% 持续 10 分钟、服务连续 90 秒不通、额度 80%/95%，以及用满后重置。同一问题只提醒一次。
- 账本每 30 分钟从 Calends 拉一次，只存展示要用的字段；续费前 3 天在 9:00–22:00 提醒一次。
- 用完时间按近期速度估算（5h 看 1 小时，7d 看 1 天，30d 看 3 天），重置前用不完就不显示。
- 每台主机一把写入 token（Worker secret `AGENT_TOKENS`：`{"token": "主机 id"}`），手机只有 `READ_TOKEN`（只能读状态和登记推送），编译时写进 App，所以安装包不要外传。
- 本机密钥在 `~/.config/vitals/`，不入库。新增主机：加 token，并把 id 加进 `worker/src/index.js` 的 `HOST_ORDER`。

## 运维

| | Mac mini | VPS |
|---|---|---|
| 程序 | `~/.local/share/vitals/vitals_agent.py` | `/opt/vitals/vitals_agent.py` |
| 配置 | `~/.config/vitals/macmini.env` | `/etc/vitals.env` |
| 重启 | `launchctl kickstart -k gui/$(id -u)/vitals-agent` | `systemctl restart vitals-agent` |
| 日志 | `/tmp/vitals-agent.log` | `journalctl -u vitals-agent` |

## 品牌标志

`ios/Shared/Logos.xcassets`，圆形底色和对应关系在 `ios/Shared/Logo.swift`。新增订阅时加一张图和一行 `marks`，没收录的显示首字母。

- Claude、OpenCode、WorkBuddy：各自官网原图（WorkBuddy 带模糊滤镜，Xcode 不支持，已渲染成 PNG）
- OpenAI 及 OpenCode、WorkBuddy 的单色版：lobehub/lobe-icons
- Ubuntu：simple-icons
- Mac mini：SF Symbols `macmini.fill`

各品牌标志归其权利人所有，不在本项目的 MIT 许可范围内。
