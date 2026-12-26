import http.server
import os
from pathlib import Path
import select
import shutil
import signal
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
            # Without the maintenance that a commit leaves running in the background.
            ["git", "-c", "maintenance.auto=false", "-c", "gc.auto=0", "-C", str(folder), *arguments],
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

    def settings(self, address=None, limit=None, extra=None):
        environment = {
            **self.environment, "OMNIWM_ORIGINAL_URL": str(address or self.original), **(extra or {})
        }
        if limit is not None:
            environment["OMNIWM_ORIGINAL_TIMEOUT"] = limit
        return environment

    def snapshot(self):
        return {
            str(path.relative_to(self.root)): (
                path.lstat().st_mode,
                path.lstat().st_mtime_ns,
                path.read_bytes() if path.is_file() else None,
            )
            for path in self.root.rglob("*")
            if path != self.scratch and not path.is_fifo()
        }

    def assert_unchanged(self, before, after):
        changed = [name for name in before.keys() | after.keys() if before.get(name) != after.get(name)]
        self.assertEqual(sorted(changed), [])

    def check(self, *arguments, folder=None, address=None, limit=None, extra=None):
        before = self.snapshot()
        result = subprocess.run(
            [str((folder or self.remix) / "Scripts" / SCRIPT.name), *arguments],
            env=self.settings(address, limit, extra),
            cwd=self.root,
            text=True,
            capture_output=True,
            timeout=60,
            check=False,
        )
        self.assert_unchanged(before, self.snapshot())
        self.assertEqual(list(self.scratch.iterdir()), [])
        return result

    def assert_could_not_check(self, result, reason):
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertIn("Could not check:", result.stderr)
        self.assertIn(reason, result.stderr)

    def fake_tool(self, name, body):
        tools = self.root / "tools"
        tools.mkdir(exist_ok=True)
        (tools / name).write_text("#!/bin/bash\n" + body)
        (tools / name).chmod(0o755)
        return {"PATH": f"{tools}:{self.environment['PATH']}"}

    def test_contained_newest_release_is_current(self):
        self.commit(self.original, "later.txt", "unreleased\n")
        self.git(self.original, "tag", "canary-20260102-0400-1-1")
        self.git(self.original, "tag", "v0.9.9-beta")

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Current: branch omni-dev", result.stdout)
        self.assertIn("newest release, 0.9.8.", result.stdout)
        self.assertNotIn("Ignored", result.stdout)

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
        self.assertIn("Merging 0.9.10, the newest release: no conflicts.", result.stdout)
        self.assertNotIn("Merging 0.9.9", result.stdout)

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
            result.stdout.endswith("Merging 0.9.9, the newest release: these files conflict:\n  shared.txt\n"),
            result.stdout,
        )

    def test_four_part_release_is_newer(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.8.1")
        self.commit(self.original, "two.txt", "2\n")
        self.git(self.original, "tag", "v0.9.8.10")
        self.commit(self.original, "three.txt", "3\n")
        self.git(self.original, "tag", "v0.9.8.9")

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("lacks 3 newer release(s)", result.stdout)
        self.assertIn("Merging 0.9.8.10,", result.stdout)

    def test_annotated_tag_on_contained_commit_is_current(self):
        self.git(self.original, "tag", "--annotate", "--message", "Release", "v0.9.9", "v0.9.8")

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("newest release, 0.9.9.", result.stdout)

    def test_ignored_tags_are_named(self):
        self.git(self.original, "tag", "v0.9.8-rc1")
        self.git(self.original, "tag", "experiment")

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Ignored tags: experiment v0.9.8-rc1\n", result.stdout)

    def test_newer_looking_tag_that_is_not_understood_could_not_be_checked(self):
        for tag in ("v0.9.8.0.1", "v0.9.9-rc1", "0.9.10", "V1.0", "v1"):
            with self.subTest(tag=tag):
                self.git(self.original, "tag", tag)
                self.assert_could_not_check(self.check(), "looks newer than 0.9.8")
                self.git(self.original, "tag", "--delete", tag)

    def test_submodule_change_is_named(self):
        commit = self.git(self.original, "rev-parse", "HEAD")
        self.git(self.original, "update-index", "--add", "--cacheinfo", f"160000,{commit},library")
        self.git(self.original, "commit", "--quiet", "--message", "Add library")
        self.git(self.original, "tag", "v0.9.9")

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Submodule differs, which this check cannot judge: library\n", result.stdout)

    def test_conflict_without_a_file_shows_the_reason(self):
        (self.original / "folder").mkdir()
        self.commit(self.original, "folder/first.txt", "first\n")
        self.commit(self.original, "folder/second.txt", "second\n")
        self.git(self.remix, "pull", "--quiet", "--no-rebase", "--no-tags", str(self.original), "main")
        self.commit(self.remix, "folder/ours.txt", "added\n")
        for name in ("first", "second"):
            (self.original / name).mkdir()
            self.git(self.original, "mv", f"folder/{name}.txt", f"{name}/{name}.txt")
        self.git(self.original, "commit", "--quiet", "--message", "Split folder")
        self.git(self.original, "tag", "v0.9.9")

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("a conflict that Git ties to no file:\n  CONFLICT (directory rename split)", result.stdout)

    def test_two_merge_bases_can_be_compared(self):
        self.git(self.original, "switch", "--quiet", "--create", "side")
        self.commit(self.original, "side.txt", "side\n")
        self.git(self.original, "switch", "--quiet", "main")
        self.commit(self.original, "one.txt", "1\n")
        for branch in ("main", "side"):
            self.git(self.remix, "pull", "--quiet", "--no-rebase", "--no-tags", str(self.original), branch)
        self.git(self.original, "merge", "--quiet", "--message", "Merge side", "side")
        self.git(self.original, "tag", "v0.9.9")
        self.git(self.remix, "fetch", "--quiet", "--no-tags", str(self.original), "main")
        self.assertEqual(len(self.git(self.remix, "merge-base", "--all", "omni-dev", "FETCH_HEAD").split()), 2)

        result = self.check()

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Merging 0.9.9, the newest release: no conflicts.", result.stdout)

    def test_existing_merge_result_keeps_its_time_stamps(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        self.git(self.remix, "switch", "--quiet", "--create", "merged")
        self.git(self.remix, "pull", "--quiet", "--no-rebase", "--no-tags", str(self.original), "main")

        self.assertEqual(self.check().returncode, 1)

    def test_another_branch_or_commit_can_be_checked(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        self.git(self.remix, "branch", "older")
        self.git(self.remix, "pull", "--quiet", "--no-rebase", "--no-tags", str(self.original), "main")
        self.git(self.remix, "switch", "--quiet", "older")

        self.assertEqual(self.check().returncode, 0)
        commit = self.git(self.remix, "rev-parse", "older")
        for name, label in (("older", "branch older"), (commit, f"commit {commit[:9]}")):
            with self.subTest(name=name):
                result = self.check(name)
                self.assertEqual(result.returncode, 1, result.stderr)
                self.assertIn(f"Not current: {label}", result.stdout)

    def test_tag_does_not_stand_in_for_a_missing_branch(self):
        for name in ("absent", "abcdef1"):
            with self.subTest(name=name):
                self.git(self.remix, "tag", name)
                self.assert_could_not_check(self.check(name), f"no branch or commit hash {name}")

    def test_linked_worktree_can_be_checked(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        linked = self.root / "linked"
        self.git(self.remix, "worktree", "add", "--quiet", str(linked), "-b", "linked")

        result = self.check(folder=linked)

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("  0.9.9  ", result.stdout)

    def test_unreachable_original_could_not_be_checked(self):
        address = "http://127.0.0.1:1/original"
        self.assert_could_not_check(self.check(address=address), f"{address} did not answer as expected")
        missing = self.root / "missing"
        self.assert_could_not_check(self.check(address=missing), f"{missing} did not answer as expected")

    def test_download_that_fails_after_the_list_could_not_be_checked(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        blob = self.git(self.original, "rev-parse", "v0.9.9:one.txt")
        (self.original / ".git" / "objects" / blob[:2] / blob[2:]).unlink()

        self.assert_could_not_check(self.check(), f"{self.original} did not answer as expected")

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

    def stubborn_connection(self):
        alive = self.root / "alive"
        os.mkfifo(alive)
        reader = os.open(alive, os.O_RDONLY | os.O_NONBLOCK)
        self.addCleanup(os.close, reader)
        arguments = self.root / "arguments"
        arguments.touch()
        extra = self.fake_tool(
            "ssh", f"trap '' TERM INT HUP\nprintf '%s ' \"$@\" > '{arguments}'\n"
            f"exec 9> '{alive}'\necho started >&9\nexec sleep 120\n"
        )
        return reader, arguments, extra

    def read_when_ready(self, reader):
        self.assertTrue(select.select([reader], [], [], 30)[0])
        return os.read(reader, 100)

    def assert_stopped(self, process, reader):
        output, errors = process.communicate(timeout=30)
        self.assertEqual(self.read_when_ready(reader), b"")
        self.assertEqual(process.returncode, 2)
        self.assertEqual(output, b"")
        self.assertEqual(list(self.scratch.iterdir()), [])
        return errors.decode()

    def test_stuck_connection_is_ended_at_the_limit_and_when_interrupted(self):
        # A background job inherits an ignored SIGINT, and would pass that on.
        self.addCleanup(signal.signal, signal.SIGINT, signal.signal(signal.SIGINT, signal.default_int_handler))
        reader, arguments, extra = self.stubborn_connection()
        before = {name: value for name, value in self.snapshot().items() if name != "arguments"}
        for limit, number, message in (
            ("1", None, "within 1 seconds"),
            ("100", signal.SIGTERM, "interrupted"),
            ("100", signal.SIGINT, "interrupted"),
        ):
            with self.subTest(limit=limit, signal=number):
                process = subprocess.Popen(
                    [str(self.remix / "Scripts" / SCRIPT.name)],
                    env=self.settings("ssh://somebody@original.invalid/repository", limit, extra),
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                )
                self.addCleanup(process.kill)
                self.assertEqual(self.read_when_ready(reader), b"started\n")
                if number:
                    process.send_signal(number)
                errors = self.assert_stopped(process, reader)
                self.assertIn(message, errors)
                self.assertNotIn("somebody", errors)
                self.assertIn("-F /dev/null -o BatchMode=yes", arguments.read_text())
        after = {name: value for name, value in self.snapshot().items() if name != "arguments"}
        self.assert_unchanged(before, after)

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

    def test_original_with_incomplete_history_could_not_be_checked(self):
        for name in ("one.txt", "two.txt"):
            self.commit(self.original, name, "text\n")
        self.git(self.original, "tag", "v0.9.9")
        shallow = self.root / "shallow"
        self.git(self.root, "clone", "--quiet", "--depth=1", f"file://{self.original}", str(shallow))
        self.git(
            shallow, "fetch", "--quiet", "--depth=1", "origin", "refs/tags/v0.9.8:refs/tags/v0.9.8",
            "refs/tags/v0.9.9:refs/tags/v0.9.9",
        )

        self.assert_could_not_check(self.check(address=shallow), "does not have its full history")

    def test_missing_objects_are_never_downloaded(self):
        self.git(self.remix, "config", "uploadpack.allowFilter", "true")
        partial = self.root / "partial"
        self.git(
            self.root, "clone", "--quiet", "--filter=blob:none", "--branch=omni-dev", f"file://{self.remix}",
            str(partial),
        )
        self.install_script(partial)
        self.commit(self.remix, "later.txt", "later\n")
        commit = self.git(self.remix, "rev-parse", "HEAD")

        self.assert_could_not_check(self.check(commit, folder=partial), f"no branch or commit hash {commit}")

    def test_unreadable_list_of_ignored_tags_could_not_be_checked(self):
        self.git(self.original, "tag", "experiment")
        extra = self.fake_tool("cat", '[[ "$1" != */ignored ]] || exit 1\nexec /bin/cat "$@"\n')

        self.assert_could_not_check(self.check(extra=extra), "a step failed")

    def test_inherited_git_settings_are_not_used(self):
        self.commit(self.original, "one.txt", "1\n")
        self.git(self.original, "tag", "v0.9.9")
        hooks = self.root / "hooks"
        hooks.mkdir()
        (hooks / "reference-transaction").write_text(f"#!/bin/bash\ntouch '{self.remix}/hook'\n")
        (hooks / "reference-transaction").chmod(0o755)
        (self.root / ".gitconfig").write_text(f"[core]\n\thooksPath = {hooks}\n")

        result = self.check(extra={
            "GIT_TRACE": str(self.remix / "trace"),
            "GIT_TRACE2_EVENT": str(self.remix / "events"),
            "GIT_DIR": str(self.original / ".git"),
        })

        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("Not current: branch omni-dev", result.stdout)
        self.assertNotIn("trace", result.stderr)

    def test_failed_step_could_not_be_checked(self):
        failures = {
            "mktemp": "exit 1\n",
            "sort": "exit 1\n",
            "sed": "exit 1\n",
            "cat": "exit 1\n",
            "rm": '/bin/rm "$@"\nexit 1\n',
        }
        for newer in (False, True):
            if newer:
                self.commit(self.original, "one.txt", "1\n")
                self.git(self.original, "tag", "v0.9.9")
            for name, body in failures.items():
                with self.subTest(tool=name, newer=newer):
                    result = self.check(extra=self.fake_tool(name, body))
                    self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
                    (self.root / "tools" / name).unlink()

    def test_unwritable_temporary_folder_could_not_be_checked(self):
        extra = self.fake_tool("mktemp", 'folder="$(/usr/bin/mktemp "$@")" && chmod 500 "$folder" && echo "$folder"\n')
        self.assert_could_not_check(self.check(extra=extra), "a step failed")

    def test_address_is_printed_without_user_or_control_characters(self):
        result = self.check(address="http://somebody:secret@127.0.0.1:1/\x1b[31moriginal?token=hidden#part")

        self.assert_could_not_check(result, "http://127.0.0.1:1/")
        for hidden in ("somebody", "secret", "token", "hidden", "part", "\x1b"):
            self.assertNotIn(hidden, result.stderr)

    def test_wrong_input_could_not_be_checked(self):
        for name in ("absent", "", "omni-dev~1", "HEAD"):
            with self.subTest(name=name):
                self.assert_could_not_check(self.check(name), "no branch")
        for grace in ("soon", "-1"):
            with self.subTest(grace=grace):
                result = self.check(extra={"OMNIWM_ORIGINAL_GRACE": grace})
                self.assert_could_not_check(result, "OMNIWM_ORIGINAL_GRACE")
        for limit in ("0", "soon", "1.5", "-1"):
            with self.subTest(limit=limit):
                self.assert_could_not_check(self.check(limit=limit), "OMNIWM_ORIGINAL_TIMEOUT")
        for arguments in (("--help",), ("omni-dev", "main")):
            with self.subTest(arguments=arguments):
                result = self.check(*arguments)
                self.assertEqual(result.returncode, 2)
                self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
