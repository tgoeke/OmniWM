# Permission Problems After an Update

> Written from the source code. **Not yet checked in the running app,** so what you see may differ.

macOS ties a permission to the app's **signature**, a stamp that says who built it. If a new build has a different signature, macOS may treat it as a different app and ask again.

[Grant the Permissions](first-launch.md#grant-the-permissions) says what each permission is for. To grant them again:

1. Open OmniSpaceWM. If a required permission is missing, a window named **OmniSpaceWM Permissions** opens and shows **Granted** or **Not Granted** for each one.
2. Click **Grant Access** or **Open Settings**, and allow **OmniSpaceWM** in System Settings. If it is not in the list for Accessibility, [add it by hand](first-launch.md#add-omnispacewm-by-hand).
3. Return to the window. If it still says **Not Granted**, click **Check Again**.
4. Click **Start OmniSpaceWM**, or **Continue Without Screen Recording**.

**If System Settings already allows OmniSpaceWM but a row still says Not Granted,** the entry may belong to the old build:

1. Click **Open Settings** in that row, so that you see the list for that permission.
2. If the entry has a switch, turn it off and on again. Then click **Check Again** in OmniSpaceWM.
3. If that does not help, add OmniSpaceWM again in the same list:
   - **For Accessibility,** first write down the apps that you chose for OmniSpaceWM, because they can be lost. Then remove the entry with **−** and follow [Add OmniSpaceWM by Hand](first-launch.md#add-omnispacewm-by-hand).
   - **For any other permission,** remove the entry with **−** and add `~/Applications/OmniSpaceWM.app` with **+**.
4. Click **Check Again**.

**If only some apps are not arranged** on macOS 27.3 or later, OmniSpaceWM may be allowed to control only the others. [Add OmniSpaceWM by Hand](first-launch.md#add-omnispacewm-by-hand) says how to add an app.

After granting Screen Recording, you may need to restart OmniSpaceWM.

To avoid this, sign every build with the same certificate. See [Keep the Permissions](update.md#keep-the-permissions).

---

**Next:** [OmniSpaceWM Does Not Start, or Crashes](start-problems.md) · **Related:** [Update the App](update.md) · [All pages](README.md)
