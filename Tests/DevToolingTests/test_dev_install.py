import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest


OFFICIAL = "com.barut.OmniWM"
OWN = "works.summitcode.omnispacewm"
# Runs the script's own code with stand-ins for the running apps, so that no real app is addressed.
FAKE_APPKIT = """
function run(args) {
    const running = RUNNING;
    const text = value => ({ stringByStandardizingPath: text0(value), stringByResolvingSymlinksInPath: value });
    const text0 = value => ({ stringByResolvingSymlinksInPath: value });
    const fake$ = value => text(value);
    fake$.NSRunningApplication = { runningApplicationsWithBundleIdentifier: identifier => {
        console.log("asked " + identifier);
        const apps = running.filter(app => app.identifier === identifier).map(app => ({
            processIdentifier: 7,
            bundleURL: { path: text(app.path) },
            get terminate() { console.log("quit " + identifier); return true; }
        }));
        return { count: apps.length, objectAtIndex: index => apps[index] };
    } };
    const fakeObjC = { import: () => {}, unwrap: value => value };
    return new Function("$", "ObjC", SCRIPT + "; return run;")(fake$, fakeObjC)(args);
}
"""


@unittest.skipUnless(sys.platform == "darwin", "The installer uses macOS tools")
class DevInstallTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="omniwm-dev-tests-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        scripts = self.root / "Scripts"
        scripts.mkdir()
        source = Path(__file__).resolve().parents[2] / "Scripts" / "omniwm-dev.sh"
        self.script = scripts / source.name
        shutil.copy2(source, self.script)
        self.write_command(
            scripts / "package-app.sh",
            'mkdir -p "$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app"\n'
            'mkdir -p "$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app/Contents"\n'
            'plutil -create xml1 "$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app/Contents/Info.plist"\n'
            f'plutil -insert CFBundleIdentifier -string {OWN} '
            '"$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app/Contents/Info.plist"\n'
            'printf built > "$OMNIWM_TEST_ROOT/dist/$OMNIWM_APP_NAME.app/new-build"\n',
        )
        tools = self.root / "tools"
        tools.mkdir()
        self.write_command(tools / "osascript", "printf '0\\n'\n")
        self.write_command(tools / "pgrep", "exit 1\n")
        self.write_command(tools / "sleep", "exit 0\n")
        self.write_command(tools / "open", 'touch "$OMNIWM_TEST_ROOT/opened"\n')
        self.config = self.root / "config"
        self.official_config = self.config / "omniwm"
        self.official_config.mkdir(parents=True)
        self.own_config = self.config / "omnispacewm"
        self.dev_app = self.root / "Applications" / "OmniSpaceWM.app"
        self.environment = {
            **os.environ,
            "PATH": f"{tools}:{os.environ['PATH']}",
            "OMNIWM_TEST_ROOT": str(self.root),
            "OMNIWM_DEV_INSTALL_DIR": str(self.dev_app.parent),
            "OMNIWM_RELEASE_APP": str(self.root / "Release.app"),
            "XDG_CONFIG_HOME": str(self.config),
        }
        self.environment.pop("OMNIWM_DEV_APP_NAME", None)

    @staticmethod
    def write_command(path, body):
        path.write_text("#!/bin/bash\nset -eu\n" + body)
        path.chmod(0o755)

    def make_app(self, path, identifier):
        (path / "Contents").mkdir(parents=True)
        with (path / "Contents/Info.plist").open("wb") as handle:
            plistlib.dump({"CFBundleIdentifier": identifier}, handle)

    def set_running(self, *apps):
        fake = self.root / "tools" / "osascript"
        fake.write_text(
            f"#!{sys.executable}\n"
            "import json, subprocess, sys\n"
            "assert sys.argv[1:4] == ['-l', 'JavaScript', '-'], sys.argv\n"
            f"code = {FAKE_APPKIT!r}.replace('RUNNING', {json.dumps(apps)!r})\n"
            "code = code.replace('SCRIPT', json.dumps(sys.stdin.read()))\n"
            "sys.exit(subprocess.run(['/usr/bin/osascript', '-l', 'JavaScript', '-e', code, *sys.argv[4:]]).returncode)\n"
        )
        fake.chmod(0o755)

    def install(self, *command):
        return subprocess.run(
            ["/bin/bash", str(self.script), *(command or ("install",))],
            env=self.environment,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_shutdown_timeout_preserves_installation_and_settings(self):
        self.make_app(self.dev_app, OWN)
        previous_build = self.dev_app / "previous-build"
        previous_build.write_text("installed")
        self.write_command(self.root / "tools" / "pgrep", "printf '123\\n'\n")

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("still running", result.stderr)
        self.assertEqual(previous_build.read_text(), "installed")
        self.assertFalse(self.own_config.exists())
        self.assertFalse((self.root / "opened").exists())

    def test_install_replaces_the_app_and_leaves_both_settings_folders_unchanged(self):
        official = self.official_config / "settings.luau"
        official.write_text("return { gaps = { size = 8 } }\n")

        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.dev_app / "new-build").read_text(), "built")
        self.assertFalse((self.root / "dist" / self.dev_app.name).exists())
        self.assertFalse(self.own_config.exists())
        self.own_config.mkdir()
        own = self.own_config / "settings.luau"
        own.write_text("return { gaps = { size = 4 } }\n")
        shared = self.own_config / "ospark.json"
        shared.write_text("{}")
        previous_build = self.dev_app / "previous-build"
        previous_build.write_text("obsolete")
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.dev_app / "new-build").read_text(), "built")
        self.assertFalse((self.root / "dist" / self.dev_app.name).exists())
        self.assertFalse(previous_build.exists())
        self.assertEqual(own.read_text(), "return { gaps = { size = 4 } }\n")
        self.assertEqual(shared.read_text(), "{}")
        self.assertEqual(official.read_text(), "return { gaps = { size = 8 } }\n")

    def test_install_quits_only_our_own_app(self):
        self.set_running({"identifier": OWN, "path": "/other/OmniSpaceWM.app"})

        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        addressed = [line for line in result.stderr.splitlines() if line.startswith(("asked ", "quit "))]
        self.assertEqual(addressed, [
            f"asked {OFFICIAL}", f"asked {OFFICIAL}.dev", f"asked {OWN}", f"quit {OWN}"
        ])
        self.assertTrue((self.root / "opened").exists())

    def test_running_official_app_is_never_quit(self):
        self.make_app(self.dev_app, OWN)
        previous_build = self.dev_app / "previous-build"
        previous_build.touch()
        for identifier in (OFFICIAL, f"{OFFICIAL}.dev"):
            for command in (("install",), ("use", "dev")):
                with self.subTest(identifier=identifier, command=command):
                    self.set_running(
                        {"identifier": OWN, "path": "/other/OmniSpaceWM.app"},
                        {"identifier": identifier, "path": "/other/OmniWM.app"},
                    )
                    result = self.install(*command)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f"OmniWM ({identifier}) is running; quit it yourself", result.stderr)
                    self.assertNotIn("quit com", result.stderr)
                    self.assertNotIn(f"quit {OWN}", result.stderr)
                    self.assertTrue(previous_build.exists())
                    self.assertFalse((self.root / "opened").exists())

    def test_install_replaces_only_our_own_app(self):
        for name, identifier in (("OmniWM Dev", f"{OFFICIAL}.dev"), ("OmniSpaceWM", OFFICIAL), ("Empty", None)):
            with self.subTest(name=name):
                self.environment["OMNIWM_DEV_APP_NAME"] = name
                app = self.dev_app.parent / f"{name}.app"
                if identifier:
                    self.make_app(app, identifier)
                else:
                    app.mkdir(parents=True)
                kept = app / "kept"
                kept.touch()
                self.set_running({"identifier": OWN, "path": "/other/OmniSpaceWM.app"})
                for command in (("install",), ("use", "dev")):
                    result = self.install(*command)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("is not OmniSpaceWM", result.stderr)
                    self.assertNotIn("quit ", result.stderr)
                    self.assertTrue(kept.exists())
                    self.assertFalse((self.root / "dist").exists())
                    self.assertFalse((self.root / "opened").exists())

    def test_app_that_appears_while_packaging_is_not_replaced(self):
        with (self.root / "Scripts/package-app.sh").open("a") as package:
            package.write(
                'mkdir -p "$OMNIWM_DEV_INSTALL_DIR/$OMNIWM_APP_NAME.app"\n'
                'touch "$OMNIWM_DEV_INSTALL_DIR/$OMNIWM_APP_NAME.app/kept"\n'
            )
        self.set_running({"identifier": OWN, "path": "/other/OmniSpaceWM.app"})
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("is not OmniSpaceWM", result.stderr)
        self.assertNotIn("quit ", result.stderr)
        self.assertTrue((self.dev_app / "kept").exists())

    def test_use_dev_opens_our_own_app(self):
        self.make_app(self.dev_app, OWN)
        result = self.install("use", "dev")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / "opened").exists())

    def assert_only_installed(self, *names):
        self.assertEqual(sorted(path.name for path in self.dev_app.parent.iterdir()), sorted(names))

    def test_app_that_appears_while_quitting_is_put_back(self):
        for identifier in (OFFICIAL, OWN):
            with self.subTest(identifier=identifier):
                shutil.rmtree(self.dev_app, ignore_errors=True)
                self.make_app(self.dev_app, OWN)
                other = self.root / "Other.app"
                self.make_app(other, identifier)
                (other / "other").touch()
                self.write_command(
                    self.root / "tools" / "pgrep",
                    f'if [ -e "{other}" ]; then rm -rf "{self.dev_app}"; /bin/mv "{other}" "{self.dev_app}"; fi\nexit 1\n',
                )
                result = self.install()
                self.assertEqual(result.returncode == 0, identifier == OWN, result.stderr)
                self.assertEqual((self.dev_app / "other").exists(), identifier == OFFICIAL)
                self.assertEqual("is not OmniSpaceWM" in result.stderr, identifier == OFFICIAL)
                self.assertEqual((self.root / "opened").exists(), identifier == OWN)
                self.assert_only_installed(self.dev_app.name)

    def test_install_folder_must_not_be_the_build_output(self):
        dist = self.root / "dist"
        self.make_app(dist / self.dev_app.name, OWN)
        kept = dist / self.dev_app.name / "previous-build"
        kept.touch()
        link = self.root / "link"
        link.symlink_to(dist)
        self.dev_app.parent.mkdir()
        self.dev_app.symlink_to(dist / self.dev_app.name)
        alias = Path(f"/System/Volumes/Data{dist.resolve()}")
        self.assertTrue(alias.samefile(dist))
        for folder in (dist, self.root / "DIST", alias, link, dist / "nested", self.dev_app.parent):
            with self.subTest(folder=str(folder)):
                self.environment["OMNIWM_DEV_INSTALL_DIR"] = str(folder)
                result = self.install()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("cannot be installed in the folder dist", result.stderr)
                self.assertTrue(kept.exists())

    def test_app_that_does_not_open_is_reported_as_installed(self):
        self.write_command(self.root / "tools" / "open", "exit 1\n")
        self.make_app(self.dev_app, OWN)
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("is installed, but could not be opened", result.stderr)
        self.assertEqual((self.dev_app / "new-build").read_text(), "built")
        self.assert_only_installed(self.dev_app.name)

    def test_failed_replacement_restores_the_previous_app(self):
        self.make_app(self.dev_app, OWN)
        (self.dev_app / "previous-build").write_text("installed")
        python = self.root / "tools" / "python3"
        self.write_command(
            python, f'case "${{3:-}}" in *.new-*) exit 1 ;; esac\nexec "{sys.executable}" "$@"\n'
        )
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.dev_app / "previous-build").read_text(), "installed")
        self.assertFalse((self.root / "opened").exists())
        self.assert_only_installed(self.dev_app.name)

        self.write_command(
            python,
            f'case "${{3:-}}" in *.new-*) mkdir "{self.dev_app}" ;; esac\n'
            f'exec "{sys.executable}" "$@"\n',
        )
        result = self.install()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(list(self.dev_app.iterdir()), [])
        kept = next(self.dev_app.parent.glob(".*.previous-*"))
        self.assertEqual((kept / "previous-build").read_text(), "installed")
        self.assertIn(f"the app that was installed before is now {kept}", result.stderr)
        self.assert_only_installed(self.dev_app.name, kept.name)

    def test_move_failure_stops_before_success_message_and_launch(self):
        self.write_command(self.root / "tools" / "mv", "exit 1\n")
        self.make_app(self.dev_app, OWN)

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
        self.assertTrue((self.dev_app / "Contents/Info.plist").exists())
        self.assert_only_installed(self.dev_app.name)
        self.assertNotIn("omniwm-dev: installed", result.stdout)
        self.assertFalse((self.root / "opened").exists())
        self.assertEqual(
            (self.root / "dist" / self.dev_app.name / "new-build").read_text(), "built"
        )

    def test_old_official_settings_are_not_taken_over(self):
        (self.official_config / "settings.toml").write_text("[gaps]\nsize = 21\n")
        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.own_config.exists())
        self.assertTrue((self.root / "opened").exists())

    def test_waits_for_both_window_managers_to_quit(self):
        self.write_command(
            self.root / "tools" / "pgrep",
            'printf "%s\\n" "$*" >> "$OMNIWM_TEST_ROOT/pgrep-arguments"\nexit 1\n',
        )
        result = self.install()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            (self.root / "pgrep-arguments").read_text(), "-x OmniWM|OmniSpaceWM\n"
        )
