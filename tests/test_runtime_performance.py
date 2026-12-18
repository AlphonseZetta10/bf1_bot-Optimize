import unittest

from tools.verify_runtime_log import ai_tick_report


class RuntimePerformance(unittest.TestCase):
    def test_hook_cost_is_from_worst_interval_window(self):
        lines = [
            "[a] perf_cpu window_ms=30000",
            "[a] perf_stats spot_calls=6610 spot_native=0 spot_us=4414",
            "[a] ai_tick_interval samples=303 mean_ms=46.55 max_ms=790.60 over_50ms=71",
            "[b] perf_cpu window_ms=30000",
            "[b] perf_stats spot_calls=199038 spot_native=16 spot_us=22748",
            "[b] ai_tick_interval samples=900 mean_ms=33.34 max_ms=52.89 over_50ms=3",
        ]
        self.assertEqual(ai_tick_report(lines),
                         "AI tick 间隔：1203 次中 74 次超过 50 ms；最大 790.60 ms；"
                         "同窗口标记检查 6610 次，原生标记 0 次，标记钩子累计 4.41 ms")
        self.assertEqual(ai_tick_report([lines[1], lines[3], lines[5]]),
                         "AI tick 间隔：900 次中 3 次超过 50 ms；最大 52.89 ms")
        self.assertIn("峰值结束于运行日志 ms=77422", ai_tick_report([lines[2]+" peak_end_runtime_ms=77422"]))
        self.assertIsNone(ai_tick_report(lines[:2]))
