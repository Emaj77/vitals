CREATE TABLE IF NOT EXISTS reports (
  key TEXT PRIMARY KEY,
  payload TEXT NOT NULL,
  at INTEGER NOT NULL
);

-- 每 5 分钟一个点，留 35 天。series：host:<id>:cpu、quota:<名称或账号 id>:<窗口>
CREATE TABLE IF NOT EXISTS samples (
  series TEXT NOT NULL,
  at INTEGER NOT NULL,
  value REAL NOT NULL,
  PRIMARY KEY (series, at)
) WITHOUT ROWID;

-- 告警与恢复记录，留 30 天
CREATE TABLE IF NOT EXISTS events (
  at INTEGER NOT NULL,
  key TEXT NOT NULL,
  level INTEGER NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  PRIMARY KEY (at, key)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS devices (
  token TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  sandbox INTEGER NOT NULL,
  at INTEGER NOT NULL
);
