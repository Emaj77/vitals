import os
import socket
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from unittest import mock

import vitals_agent as a


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        code = int(self.path.strip("/") or 200)
        self.send_response(code)
        self.end_headers()

    def log_message(self, *args):
        pass


class AgentTest(unittest.TestCase):
    def test_epoch(self):
        want = 1798647600
        for s in ("2026-12-30T15:40:00Z".replace("15:40", "16:20"), "2026-12-31T00:20:00+08:00", "2026-12-30T16:20:00.123456789Z"):
            self.assertEqual(a.epoch(s), want)
        self.assertIsNone(a.epoch(None))

    def test_slim_drops_private_fields_and_keys(self):
        out = a.slim_quotas([
            {"provider": "vps/claude", "name": "Claude Code · x", "user": "me@example.com", "windows": [
                {"name": "5 hours", "used": 3.04, "resetsAt": None, "spend": {"cost": 1}}]},
            {"provider": "vps/~keys", "name": "k", "windows": [{"name": "Limit", "used": 0}]},
            {"provider": "wb", "name": "WB", "windows": [
                {"name": "Credits", "used": 9, "aside": True}, {"name": "Total credits", "used": 6, "aside": True}]},
        ])
        self.assertTrue(out[0].pop("id").startswith("Claude#"))
        out[1].pop("id")
        self.assertEqual(out, [
            {"name": "Claude", "windows": [{"name": "5h", "used": 3.0, "resetsAt": None}]},
            {"name": "WB", "windows": [{"name": "积分", "used": 6, "resetsAt": None}]},
        ])

    def test_same_service_accounts_stay_apart(self):
        def account(user, pin, used):
            return {"provider": "oc", "name": "OC", "user": user, "pin": pin, "windows": [{"name": "Month", "used": used}]}
        data = [account("someone@example.com", "oc/1", 100), account("gmail", "oc/2", 0)]
        one, two = a.slim_quotas(data)
        self.assertEqual([one["account"], two["account"]], ["s…@example.com", "gmail"])
        self.assertNotEqual(one["id"], two["id"])
        self.assertNotIn("someone", str(one))
        # 另一个账号暂时读不到时标识不变
        data[0]["windows"] = None
        self.assertEqual(a.slim_quotas(data), [two])

    def test_counted_window_keeps_amounts(self):
        out = a.slim_quotas([{"provider": "wb", "name": "WB", "plan": "Free", "windows": [
            {"name": "Total credits", "used": 2, "amount": 48.359, "limit": 2360}]}])
        self.assertEqual(out[0]["windows"], [{"name": "积分", "used": 2, "resetsAt": None, "amount": 48.36, "limit": 2360}])

    def test_model_window_is_marked(self):
        out = a.slim_quotas([{"provider": "wb", "name": "WB", "windows": [{"name": "m tokens", "used": 100}]}])
        self.assertTrue(out[0]["windows"][0]["part"])

    def test_id_survives_a_second_account(self):
        one = {"provider": "c", "name": "C", "user": "x", "pin": "p", "windows": [{"name": "7 days", "used": 1}]}
        alone, both = a.slim_quotas([one]), a.slim_quotas([one, {**one, "pin": "q"}])
        self.assertEqual(alone[0]["id"], both[0]["id"])
        self.assertNotIn("account", alone[0])

    def test_top_processes(self):
        text = "COMMAND %CPU MEM\nold 99.0 1M\nCOMMAND          %CPU MEM\nego Helper (Rend 24.0 588M+\ntop              12.0 9M\nkernel_task      6.0  2G-\n"
        self.assertEqual(a.parse_top_processes(text, 12), [("ego Helper (Rend", 2.0, 588 << 20), ("kernel_task", 0.5, 2 << 30)])

    def test_net_counters(self):
        netstat = ("lo0 16384 <Link#1> 1 0 5 1 0 5 0\n"
                   "en0 1500 <Link#7> c8:80:00:00:00:00 12 0 1000 8 0 500 0\n"
                   "en0 1500 192.168.1 192.168.1.2 12 - 1000 8 - 500 -\n"
                   "en5* 1500 <Link#9> 2 0 10 3 0 20 0\n")
        self.assertEqual(a.parse_netstat(netstat), (1010, 520))
        dev = "face |bytes\n    lo: 9 1 0 0 0 0 0 0 9 1 0 0 0 0 0 0\n ens18: 100 7 0 0 0 0 0 0 200 1 0 0 0 0 0 0\ndocker0: 5 1 0 0 0 0 0 0 5 1 0 0 0 0 0 0\n"
        self.assertEqual(a.parse_net_dev(dev), (100, 200))

    def test_net_rate_needs_two_readings(self):
        a.LAST_NET = None
        with mock.patch.object(a.time, "monotonic", side_effect=[100, 160, 220]):
            self.assertIsNone(a.net_rate((0, 0)))
            self.assertEqual(a.net_rate((6000, 600)), [100, 10])
            self.assertIsNone(a.net_rate((10, 10)))

    def test_usage_drops_accounts_and_sessions(self):
        out = a.slim_usage({
            "cost": 3.456, "calls": 10, "errors": 1, "input": 100, "output": 50, "cache_read": 300, "timed": 4, "ttft_ms": 2000,
            "decode_out": 50, "decode_ms": 500, "accounts": [{"name": "me@example.com"}], "sessions": [{"id": "secret"}],
            "series": [{"time": "2026-12-30T16:20:00Z", "cost": 1, "calls": 2, "input": 3}],
            "models": [{"id": "x/m-1", "cost": 1, "calls": 1}, {"id": "y/m", "name": "M 1", "cost": 2, "calls": 1}],
        })
        self.assertEqual((out["cost"], out["tokens"], out["hit"], out["ttft"], out["speed"]), (3.46, 450, 0.75, 500, 100))
        self.assertEqual(out["points"], [{"at": 1798647600, "cost": 1, "calls": 2, "tokens": 3}])
        self.assertEqual(out["models"], [{"name": "M 1", "cost": 3, "calls": 2, "tokens": 0}])
        self.assertNotIn("example", str(out))
        self.assertNotIn("secret", str(out))

    def test_top_uses_last_sample(self):
        self.assertAlmostEqual(a.parse_top_cpu("CPU usage: 1% user, 1% sys, 98.0% idle\nCPU usage: 9% user, 1% sys, 90.0% idle"), 10)


class ServiceTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.http = HTTPServer(("127.0.0.1", 0), Handler)
        cls.base = "http://127.0.0.1:%d" % cls.http.server_address[1]
        threading.Thread(target=cls.http.serve_forever, daemon=True).start()
        cls.tcp = socket.socket()
        cls.tcp.bind(("127.0.0.1", 0))
        cls.tcp.listen(5)
        cls.tcp_port = cls.tcp.getsockname()[1]
        cls.accept = threading.Thread(target=cls._accept_loop, daemon=True)
        cls.accept.start()
        # 找一个没人监听的端口，用于连接被拒
        s = socket.socket()
        s.bind(("127.0.0.1", 0))
        cls.closed_port = s.getsockname()[1]
        s.close()

    @classmethod
    def _accept_loop(cls):
        try:
            while True:
                conn, _ = cls.tcp.accept()
                conn.close()
        except OSError:
            pass

    @classmethod
    def tearDownClass(cls):
        cls.http.shutdown()
        cls.http.server_close()
        cls.tcp.close()

    def setUp(self):
        self._delay = a.RETRY_DELAY
        a.RETRY_DELAY = 0.02

    def tearDown(self):
        a.RETRY_DELAY = self._delay

    def test_parse_services(self):
        self.assertEqual(
            a.parse_services(" Magpie = http://127.0.0.1:3425/health ; 中继=tcp://10.0.0.1:8443;; 空的= "),
            [("Magpie", "http://127.0.0.1:3425/health"), ("中继", "tcp://10.0.0.1:8443")],
        )
        self.assertEqual(a.parse_services(""), [])

    def test_http_status(self):
        self.assertTrue(a.check_service(self.base + "/200"))
        self.assertTrue(a.check_service(self.base + "/404"))
        self.assertFalse(a.check_service(self.base + "/500"))

    def test_tcp_and_refused(self):
        self.assertTrue(a.check_service("tcp://127.0.0.1:%d" % self.tcp_port))
        self.assertFalse(a.check_service("tcp://127.0.0.1:%d" % self.closed_port))

    def test_services_keeps_order(self):
        text = "a=%s/200;b=tcp://127.0.0.1:%d;c=%s/500" % (self.base, self.tcp_port, self.base)
        self.assertEqual(a.services(text), [
            {"name": "a", "ok": True}, {"name": "b", "ok": True}, {"name": "c", "ok": False},
        ])

    def test_once_includes_services_without_address(self):
        captured = {}
        env = {"VITALS_SERVICES": "Magpie=%s/200" % self.base, "VITALS_NAME": "x"}
        with mock.patch.dict(os.environ, env, clear=True), \
                mock.patch.object(a, "host", return_value={"name": "x"}), \
                mock.patch.object(a, "send", side_effect=lambda body: captured.update(body)), \
                mock.patch("sys.argv", ["vitals_agent.py", "--once"]):
            a.once()
        self.assertEqual(captured["host"]["services"], [{"name": "Magpie", "ok": True}])
        self.assertNotIn(self.base, str(captured))

        captured = {}
        with mock.patch.dict(os.environ, {"VITALS_NAME": "x"}, clear=True), \
                mock.patch.object(a, "host", return_value={"name": "x"}), \
                mock.patch.object(a, "send", side_effect=lambda body: captured.update(body)), \
                mock.patch("sys.argv", ["vitals_agent.py", "--once"]):
            a.once()
        self.assertNotIn("services", captured["host"])


if __name__ == "__main__":
    unittest.main()
