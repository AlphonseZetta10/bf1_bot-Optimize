import io
import unittest
from contextlib import redirect_stdout

from tools import verify_runtime_log as runtime


def records(*events):
    out = []
    runtime.read_log((f"ms={ms} thread=7 {event}\n" for ms, event in enumerate(events)), movement=out)
    return out


class DoorEvidence(unittest.TestCase):
    def test_rejected_probe_is_not_a_rejected_bot(self):
        rows = records("door_route_rejected entity=AA failure=1", "door_route_rejected entity=AA failure=2",
                       "door_route_registered entity=AA", "sparta_level_unload_cleanup",
                       "door_route_rejected entity=AA failure=1")
        c, _, _ = runtime.movement_stats(rows)
        self.assertEqual((c["door_failure_1"], c["door_failure_2"], c["door_rejected_entities"]), (2, 1, 2))
        self.assertEqual((c["door_route_registered"], c["door_transit_begin"]), (1, 0))

    def test_opening_and_crossing_are_separate(self):
        rows = records("door_transit_begin index=3 entity=AA life=23", "door_transit_begin index=7 entity=AA life=27",
                       "door_use index=3 entity=AA before=1 after=2 locked=0",
                       "door_use index=3 entity=BB before=1 after=3 locked=0 source=paired_leaf",
                       "door_use index=7 entity=AA before=1 after=1 locked=0",
                       "door_transit_result index=3 entity=AA life=23 crossed=1",
                       "door_transit_result index=7 entity=AA life=27 crossed=0", "door_transit_begin index=9 entity=AA")
        with redirect_stdout(io.StringIO()) as report:
            runtime.print_movement(rows)
        self.assertIn("开门命令 3 次，转为开启 2 次（相邻门扇 1）", report.getvalue())
        self.assertIn("开始通行 3 次，有结果的通行中穿过 1/2", report.getvalue())
        self.assertIn("同时以同一扇门为目标的完整记录中，穿过 1/2", report.getvalue())

    def test_other_leaf_unfinished_or_reused_life_is_not_a_queue(self):
        rows = records("door_transit_begin index=0 entity=AA life=5", "door_transit_begin index=1 entity=BB life=6",
                       "door_transit_begin index=2 entity=AA life=7", "door_transit_result index=0 entity=AA life=9 crossed=0",
                       "door_transit_result index=1 entity=BB life=6 crossed=1",
                       "sparta_level_unload_cleanup", "door_transit_result index=2 entity=AA life=7 crossed=1")
        self.assertEqual(runtime.shared_door_crossings(rows), (0, 0))
