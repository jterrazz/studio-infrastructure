import sys
import unittest
from pathlib import Path

import export

sys.path.insert(
    0, str(Path(__file__).resolve().parents[2] / "src/kubernetes/host/hooks")
)
import receive


class Snapshot(unittest.TestCase):
    def test_jit(self):
        guest = {"name": "studio-vm-example", "status": "online", "busy": True}
        self.assertEqual(export.status([], True), 1)
        self.assertEqual(export.status([], False), 0)
        self.assertEqual(export.status([guest], True), 2)
        self.assertEqual(export.status([dict(guest, status="offline")], True), 0)
        self.assertEqual(export.status([dict(guest, name="other")], True), 1)
        self.assertEqual(
            export.jobs(
                [
                    "2026-01-01T00:00:00+00:00 example studio-vm-test busy",
                    "2026-01-01T00:01:00+00:00 example studio-vm-test discarded",
                ]
            ),
            {"example": 1767225600},
        )

    def test_minutes(self):
        row = {
            "product": "Actions",
            "unitType": "minutes",
            "quantity": 12,
            "grossAmount": 0.12,
        }
        usage = export.usage(
            [row, dict(row, product="Packages"), dict(row, unitType="GB")]
        )
        self.assertEqual(
            usage, {"available": 1, "usage_minutes": 12, "linux_minutes": 20}
        )
        snapshot = dict(included=2000, repositories={"example": [2, 123]}, **usage)
        body = receive.render(snapshot, 456)
        self.assertIn('studio_ci_runner_online{repository="example"} 1', body)
        self.assertIn(
            'studio_ci_last_job_timestamp_seconds{repository="example",state="2"} 123',
            body,
        )
        self.assertIn("studio_ci_linux_minutes 20", body)
        self.assertNotIn(
            "usage_minutes", receive.render(dict(snapshot, available=0), 456)
        )
        for bad in [
            {"included": float("nan")},
            {"repositories": {'"\nx': [1, 1]}},
            {"repositories": {"x": [3, 1]}},
            {"usage_minutes": "1\nup 0"},
        ]:
            with self.assertRaises(ValueError):
                receive.render({**snapshot, **bad}, 456)


if __name__ == "__main__":
    unittest.main()
