import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "upstream"))
import renew


class RenewalTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        for key in ("STATE", "ACCESS", "BOOTSTRAP", "KANEO"):
            setattr(renew, key, Path(folder.name) / key)
        renew.BOOTSTRAP.write_text(
            json.dumps({"client_id": "a", "refresh_token": "initial"})
        )
        self.response = {
            "scope": "paperclip:write offline_access paperclip:read",
            "access_token": "access",
            "refresh_token": "second",
            "token_type": "Bearer",
            "expires_in": 900,
        }

    @patch("renew.request")
    def test_restart_uses_only_latest_grant(self, request):
        request.side_effect = [
            {"status": "ok"},
            self.response,
            {"status": "ok"},
            dict(self.response, refresh_token="third"),
        ]
        self.assertEqual(renew.rotate(), 600)
        self.assertEqual(renew.ACCESS.read_text(), "access")
        self.assertEqual(renew.STATE.stat().st_mode & 0o777, 0o600)
        self.assertEqual(renew.ACCESS.stat().st_mode & 0o777, 0o600)
        renew.rotate()
        self.assertEqual(
            json.loads(request.call_args.args[3])["refresh_token"], "second"
        )
        self.assertEqual(json.loads(renew.STATE.read_text())["refresh_token"], "third")

    @patch("renew.request")
    def test_lost_response_never_replays(self, request):
        request.side_effect = [{"status": "ok"}, TimeoutError()]
        with self.assertRaises(TimeoutError):
            renew.rotate()
        with self.assertRaises(ValueError):
            renew.rotate()
        self.assertEqual(request.call_count, 2)
        self.assertFalse(renew.ACCESS.exists())
        renew.BOOTSTRAP.write_text(
            json.dumps({"client_id": "b", "refresh_token": "new"})
        )
        request.side_effect = [{"status": "ok"}, self.response]
        renew.rotate()
        self.assertEqual(json.loads(request.call_args.args[3])["client_id"], "b")

    @patch("renew.request")
    def test_failed_commit_never_publishes(self, request):
        request.side_effect = [{"status": "ok"}, self.response]
        with patch("renew.save", side_effect=[None, OSError()]) as save:
            with self.assertRaises(OSError):
                renew.rotate()
            self.assertEqual(
                [call.args[0] for call in save.call_args_list], [renew.STATE] * 2
            )

    @patch("renew.request")
    def test_session_deadline_comes_from_kaneo(self, request):
        renew.KANEO.write_text("test")
        request.return_value = {"session": {"expiresAt": "1970-01-03T00:00:00.000Z"}}
        self.assertEqual(renew.renew_session(), 172800)
        request.assert_called_once_with(
            "kaneo.workspace-kaneo.svc.cluster.local:5173",
            "/api/auth/get-session",
            {"Authorization": "Bearer test"},
        )


if __name__ == "__main__":
    unittest.main()
