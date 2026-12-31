import unittest

import vitals_agent as a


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
        self.assertEqual(out, [
            {"name": "Claude", "windows": [{"name": "5h", "used": 3.0, "resetsAt": None}]},
            {"name": "WB", "windows": [{"name": "积分", "used": 6, "resetsAt": None}]},
        ])

    def test_top_uses_last_sample(self):
        self.assertAlmostEqual(a.parse_top_cpu("CPU usage: 1% user, 1% sys, 98.0% idle\nCPU usage: 9% user, 1% sys, 90.0% idle"), 10)


if __name__ == "__main__":
    unittest.main()
