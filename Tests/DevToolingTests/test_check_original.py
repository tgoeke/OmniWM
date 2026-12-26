import http.server
import os
from pathlib import Path
import shutil
import signal
import socket
import subprocess
import tempfile
import threading
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "Scripts" / "check-original.sh"


class CheckOriginalTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="omniwm-check-original-tests-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.scratch = self.root / "scratch"
        self.scratch.mkdir()
        self.environment = {
            name: value for name, value in os.environ.items() if not name.startswith(("GIT_", "OMNIWM_"))
        }
        self.environment.update(
            HOME=str(self.root),
            TMPDIR=str(self.scratch),
            GIT_CONFIG_NOSYSTEM="1",
            GIT_AUTHOR_NAME="Test",
            GIT_AUTHOR_EMAIL="test@example.invalid",
            GIT_COMMITTER_NAME="Test",
            GIT_COMMITTER_EMAIL="test@example.invalid",
        )
        self.original = self.root / "original"
        self.original.mkdir()
        self.git(self.original, "init", "--quiet", "--initial-branch=main")
        self.commit(self.original, "shared.txt", "start\n")
        self.git(self.original, "tag", "v0.9.8")
        self.remix = self.root / "remix"
        self.git(self.root, "clone", "--quiet", "--no-local", str(self.original), str(self.remix))
        self.git(self.remix, "switch", "--quiet", "--create", "omni-dev")
        self.install_script(self.remix)
        self.commit(self.remix, "ours.txt", "ours\n")

    def git(self, folder, *arguments, date="2026-01-01T12:00:00Z"):
        return subprocess.run(
            ["git", "-C", str(folder), *arguments],
            env={**self.environment, "GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date},
            text=True,
            capture_output=True,
            check=True,
        ).stdout.strip()

    def commit(self, folder, name, text, date="2026-01-01T12:00:00Z"):
        (folder / name).write_text(text)
        self.git(folder, "add", "--all")
        self.git(folder, "commit", "--quiet", "--message", f"Change {name}", date=date)

    def install_script(self, folder):
        (folder / "Scripts").mkdir(exist_ok=True)
        shutil.copy2(SCRIPT, folder / "Scripts" / SCRIPT.name)

    def settings(self, address=None, limit=None):
        environment = {**self.environment, "OMNIWM_ORIGINAL_URL": str(address or self.original)}
        if limit is not None:
            environment["OMNIWM_ORIGINAL_TIMEOUT"] = limit
        return environment

    @staticmethod
    def snapshot(folder):
        return {
            str(path.relative_to(folder)): (path.lstat().st_mode, path.read_bytes() if path.is_file() else None)
            for path in folder.rglob("*")
        }

    def check(self, *arguments, folder=None, address=None, limit=None):
        before = self.snapshot(self.remix)
        result = subprocess.run(
            [str((folder or self.remix) / "Scripts" / SCRIPT.name), *arguments],
            env=self.settings(address, limit),
            cwd=self.root,
            text=True,
            capture_output=True,
            timeout=60,
            check=False,
        )
        self.assertEqual(self.snapshot(self.remix), before)
        self.assertEqual(list(self.scratch.iterdir()), [])
        return result

    def assert_could_not_check(self, result, reason):
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("Could not check:", result.stderr)
        self.assertIn(reason, result.stderr)

    def test_contained_newest_release_is_current(self):
        self.commit(self.original, "later.txt", "unreleased\n")
        self.git(self.original, "tag", "canary-20260102-0400-1-1")
        self.git(self.original, "tag", "v0.9.9-beta")

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Current: omni-dev", result.stdout)
        self.assertIn("newest release, 0.9.8.", result.stdout)

    def test_newer_releases_are_listed_in_order_with_dates_and_commits(self):
        self.commit(self.original, "one.txt", "1\n", date="2026-02-01T12:00:00Z")
        self.git(self.original, "tag", "v0.9.9")
        self.commit(self.original, "two.txt", "2\n", date="2026-02-02T12:00:00Z")
        self.commit(self.original, "three.txt", "3\n", date="2026-02-03T12:00:00Z")
        self.git(
            self.original, "tag", "--annotate", "--message", "Release", "v0.9.10", date="2026-02-04T12:00:00Z"
        )

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("lacks 2 newer release(s)", result.stdout)
        self.assertIn("Newest release it contains: 0.9.8\n", result.stdout)
        self.assertIn(
            "  0.9.9  2026-02-01  new commits: 1\n  0.9.10  2026-02-04  new commits: 2\n", result.stdout
        )
        self.assertIn("Merging 0.9.10: no conflicts.", result.stdout)
        self.assertNotIn("Merging 0.9.9:", result.stdout)

    def test_newest_release_is_found_by_number(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.10")
        self.git(self.remix, "pull", "--quiet", "--no-rebase", "--no-tags", str(self.original), "main")
        self.git(self.original, "switch", "--quiet", "--create", "old", "v0.9.8")
        self.commit(self.original, "old.txt", "old\n")
        self.git(self.original, "tag", "v0.9.9")

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("newest release, 0.9.10.", result.stdout)

    def test_conflicting_files_are_named(self):
        self.commit(self.remix, "shared.txt", "ours\n")
        self.commit(self.original, "shared.txt", "theirs\n")
        self.commit(self.original, "clean.txt", "clean\n")
        self.git(self.original, "tag", "v0.9.9")

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertTrue(
            result.stdout.endswith("Merging 0.9.9: these files conflict:\n  shared.txt\n"), result.stdout
        )

    def test_release_outside_the_newest_one_is_merged_separately(self):
        self.commit(self.remix, "shared.txt", "ours\n")
        self.commit(self.original, "shared.txt", "theirs\n")
        self.git(self.original, "tag", "v0.9.9")
        self.git(self.original, "switch", "--quiet", "--create", "next", "v0.9.8")
        self.commit(self.original, "next.txt", "next\n")
        self.git(self.original, "tag", "v0.9.10")

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Merging 0.9.9: these files conflict:\n  shared.txt\n", result.stdout)
        self.assertIn("Merging 0.9.10: no conflicts.", result.stdout)

    def test_another_branch_can_be_checked(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        self.git(self.remix, "branch", "older")
        self.git(self.remix, "pull", "--quiet", "--no-rebase", "--no-tags", str(self.original), "main")
        self.git(self.remix, "switch", "--quiet", "older")

        self.assertEqual(self.check().returncode, 0)
        result = self.check("older")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Not current: older", result.stdout)

    def test_linked_worktree_can_be_checked(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        linked = self.root / "linked"
        self.git(self.remix, "worktree", "add", "--quiet", str(linked), "-b", "linked")

        result = self.check(folder=linked)

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("  0.9.9  ", result.stdout)

    def test_unreachable_original_could_not_be_checked(self):
        with socket.socket() as unused:
            unused.bind(("127.0.0.1", 0))
            address = f"http://127.0.0.1:{unused.getsockname()[1]}/original"
            self.assert_could_not_check(self.check(address=address), address)
        missing = self.root / "missing"
        self.assert_could_not_check(self.check(address=missing), str(missing))

    def test_download_that_fails_after_the_list_could_not_be_checked(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        blob = self.git(self.original, "rev-parse", "v0.9.9:one.txt")
        (self.original / ".git" / "objects" / blob[:2] / blob[2:]).unlink()

        self.assert_could_not_check(self.check(), str(self.original))

    def test_password_is_never_asked_for(self):
        class Refusal(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                self.send_response(401)
                self.send_header("WWW-Authenticate", 'Basic realm="test"')
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *arguments):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Refusal)
        self.addCleanup(server.server_close)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.shutdown)

        address = f"http://127.0.0.1:{server.server_port}/original"
        self.assert_could_not_check(self.check(address=address), address)

    def silent_original(self):
        listener = socket.create_server(("127.0.0.1", 0))
        self.addCleanup(listener.close)
        listener.settimeout(30)
        return listener, f"http://127.0.0.1:{listener.getsockname()[1]}/original"

    def assert_connection_ends(self, listener):
        connection, _ = listener.accept()
        with connection:
            connection.settimeout(30)
            while connection.recv(4096):
                pass

    def test_silent_original_stops_at_the_time_limit(self):
        listener, address = self.silent_original()

        self.assert_could_not_check(self.check(address=address, limit="1"), "within 1 seconds")
        self.assert_connection_ends(listener)

    def test_interruption_cleans_up(self):
        listener, address = self.silent_original()
        process = subprocess.Popen(
            [str(self.remix / "Scripts" / SCRIPT.name)],
            env=self.settings(address, "60"),
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self.addCleanup(process.kill)
        connection, _ = listener.accept()
        with connection:
            process.send_signal(signal.SIGTERM)
            process.communicate(timeout=30)
            connection.settimeout(30)
            while connection.recv(4096):
                pass

        self.assertEqual(process.returncode, 2)
        self.assertEqual(list(self.scratch.iterdir()), [])

    def test_original_without_releases_could_not_be_checked(self):
        self.git(self.original, "tag", "--delete", "v0.9.8")
        self.git(self.original, "tag", "canary-20260102-0400-1-1")

        self.assert_could_not_check(self.check(), "no release tags")

    def test_unrelated_original_could_not_be_checked(self):
        other = self.root / "other"
        other.mkdir()
        self.git(other, "init", "--quiet", "--initial-branch=main")
        self.commit(other, "other.txt", "other\n")
        self.git(other, "tag", "v1.0.0")

        self.assert_could_not_check(self.check(address=other), "merge of 1.0.0")

    def test_incomplete_history_could_not_be_checked(self):
        shallow = self.root / "shallow"
        self.git(
            self.root, "clone", "--quiet", "--depth=1", "--branch=omni-dev", f"file://{self.remix}", str(shallow)
        )
        self.install_script(shallow)

        self.assert_could_not_check(self.check(folder=shallow), "full history")

    def test_wrong_input_could_not_be_checked(self):
        self.assert_could_not_check(self.check("absent"), "absent")
        for limit in ("0", "soon", "1.5", "-1"):
            with self.subTest(limit=limit):
                self.assert_could_not_check(self.check(limit=limit), "OMNIWM_ORIGINAL_TIMEOUT")
        for arguments in (("--help",), ("",), ("omni-dev", "main")):
            with self.subTest(arguments=arguments):
                result = self.check(*arguments)
                self.assertEqual(result.returncode, 2)
                self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
