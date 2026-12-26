# Update the App

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

You built OmniSpaceWM from source, so you update it by building it again. There are no downloads yet.

**The app looks for updates, but there are none yet.** It checks this project's GitHub releases by itself at most once a day. **Check for Updates...** in the status menu does it at once, and says **No Updates Available** while OmniSpaceWM has no release. It never offers the official OmniWM, which does not contain the changes of this remix. To stop the automatic check, turn off **Settings > General > Check for Updates Automatically**.

## Keep the Permissions

macOS can ask for all permissions again after an update, unless every build has the same signature. To avoid that, create the free [signing certificate](https://github.com/tgoeke/OmniSpaceWM/blob/main/CONTRIBUTING.md#optional-signing-certificate) once, with the name `OmniSpaceWM`. The build then finds it by itself. The first build with a new certificate can still ask.

## Install a New Version

These steps are for the `OmniSpaceWM` folder from [Build the App](https://github.com/tgoeke/OmniSpaceWM/blob/main/README.md#build-the-app). Stop at any error.

1. Save your work, also in the Quake terminal, because its tabs close. Then [make a backup](backup.md#make-a-backup) of your settings.
2. In Finder, compress `~/Applications/OmniSpaceWM.app` and add the date to the name of the zip file. Keep it, so that you can go back.
3. In Terminal, not in the Quake terminal, go to your `OmniSpaceWM` folder. Get the new source and the tools it needs:

   ```sh
   git pull --ff-only && swiftly install && make setup
   ```

4. Check the tools and the certificate:

   ```sh
   make doctor
   ```

   Fix each line that begins with `error:`. If it still finds the wrong Swift, run `export PATH="$HOME/.swiftly/bin:$PATH"` and try again.

   If you use a certificate and a warning says that there is **No code-signing identity**, stop. The build would use ad-hoc signing, and macOS may ask for all the permissions again.
5. Build and install:

   ```sh
   make run
   ```

   When the build is ready, this quits the running OmniSpaceWM, replaces the app in `~/Applications` and opens the new one. If the official OmniWM is running, it stops and asks you to quit that app first. If the build fails, the installed app stays as it is. If the new app cannot be put in place, the old one is normally put back, or the error says where it is. If the new app does not work, [go back to the old version](#go-back-to-the-old-version).
6. [Check that the new version is running](#see-which-version-is-running), and that **Issues Detected** does not appear in the status menu.

If a step fails, see [Troubleshooting](https://github.com/tgoeke/OmniSpaceWM/blob/main/CONTRIBUTING.md#troubleshooting) in CONTRIBUTING.md.

## See Which Version Is Running

Turn on [IPC](command-line.md#turn-it-on) and run:

```sh
"$HOME/Applications/OmniSpaceWM.app/Contents/MacOS/osctl" version --json
```

Compare its `gitHash` with `git rev-parse --short HEAD` in your `OmniSpaceWM` folder. The app version alone is not enough, because different builds can all say 0.9.7.

## Go Back to the Old Version

1. Copy the zip file to a new, empty folder and open it there. Check that you see `OmniSpaceWM`.
2. If OmniSpaceWM is running, save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit).
3. In `~/Applications`, if `OmniSpaceWM` is there, rename it to a name that is not used yet, such as `OmniSpaceWM replaced`.
4. Move the app from the new folder to `~/Applications`. If that fails, remove any incomplete copy, give the app from step 3 its name back and stop.
5. [Restore the backup](backup.md#restore-everything) that you made with that version, and open the app as described there. If you cannot restore it, quit OmniSpaceWM if it is running. If you renamed an app in step 3, move the old app out of `~/Applications` and give the renamed one its name back.
6. When it works, move the app from step 3 to the Trash.

## Build an Optimized App

`make run` makes a slower debug build that is easier to examine. For an optimized app, do steps 1 to 4 of [Install a New Version](#install-a-new-version), and then:

1. Build it:

   ```sh
   OMNIWM_SIGNING_IDENTITY="OmniSpaceWM" ./Scripts/package-app.sh release dev
   ```

   If you use a certificate and the output says **using ad-hoc signing**, stop: the certificate was not found.
2. If OmniSpaceWM is running, save your work, also in the Quake terminal, and [quit OmniSpaceWM](pause-and-quit.md#quit).
3. In `~/Applications`, if `OmniSpaceWM` is there, rename it to a name that is not used yet, such as `OmniSpaceWM old`.
4. Copy the new app there from the `dist` folder in `OmniSpaceWM`. If that fails, remove any incomplete copy, give the old app its name back and stop.
5. Open the new app. When it works, move the old one to the Trash.

---

**Next:** [Remove Everything](remove.md) · **Related:** [Permission Problems After an Update](permission-problems.md), [Back Up and Restore](backup.md) · [All pages](README.md)
