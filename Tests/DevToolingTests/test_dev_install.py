import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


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

    def install(self):
        return subprocess.run(
            ["/bin/bash", str(self.script), "install"],
            env=self.environment,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_shutdown_timeout_preserves_installation_and_settings(self):
        self.dev_app.mkdir(parents=True)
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

    def test_move_failure_stops_before_success_message_and_launch(self):
        self.write_command(self.root / "tools" / "mv", "exit 1\n")

        result = self.install()

        self.assertNotEqual(result.returncode, 0)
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
