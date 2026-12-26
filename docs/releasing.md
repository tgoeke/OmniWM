# Make a Release

How a version of `gather-windows` becomes a signed package on the [Releases page](https://github.com/tgoeke/OmniSpaceWM/releases). GitHub does the work in [`tools-release.yml`](../.github/workflows/tools-release.yml), the owner approves the signing, and only the owner publishes.

- [Steps](#steps)
- [What Happens on GitHub](#what-happens-on-github)
- [What Signing Changes](#what-signing-changes)
- [When a Step Fails](#when-a-step-fails)
- [The Keys](#the-keys)
- [What Is Not Proven](#what-is-not-proven)

## Steps

1. Change the number in `VERSION`, and write what is new in [`Installer/release-notes.md`](../Installer/release-notes.md). Leave the words in `{{…}}` alone.
2. Push that to `ospark`, and wait until its check is green.
3. Tag that commit, and push only the tag:

   ```sh
   git tag tools-v0.1.0
   git push origin tools-v0.1.0
   ```

4. Wait for the first job, then **look before you approve.** The tagged commit brings its own workflow, scripts and checks. A bad commit could show a green check, and after your approval its scripts can use the keys and publish. So your look is the real guard:

   - **The tag** is the one that you just pushed, and you expected this run.
   - **The commit** in the summary of the run is the one that you tagged.
   - **It is on `ospark`.** Open the [commits of that branch](https://github.com/tgoeke/OmniSpaceWM/commits/ospark) and find it there. Look at what changed since the last release, above all in `.github` and `Scripts`.
   - **Its check on `ospark`** is green, and so is the first job of this run.

   Then look at the [Actions page](https://github.com/tgoeke/OmniSpaceWM/actions): **no other run may be waiting for a Mac.** The signing needs one too. If none is free within about 15 minutes, GitHub stops the job, and you have to approve again.

   **To approve,** open the run and click **Review deployments**. Select `release-signing`, then click **Approve and deploy**. If anything was different, click **Reject** instead. Approve within seven days, because GitHub deletes the tested package after that.
5. Open the draft on the Releases page, and download the package. **Keep the page open,** because you need its checksum in the next step.
6. **Check it without a network connection.** Turn off Wi-Fi and unplug any network cable **before** you check or open the file for the first time. Then do step 2 of [`INSTALL.md`](../INSTALL.md#2-check-the-download), and compare the checksum with the open page. Both answers must be right.

   **Is it signed by you?** Type `pkgutil --check-signature` and a space, drag the package into the Terminal window, and press Return. The line that starts with `1. Developer ID Installer:` must have your name. Otherwise do not publish.

   Connect again.
7. Install it, as in `INSTALL.md`, and try it.
8. **Just before you publish, check the commit once more.** Copy it from the notes of the draft, under **Source**. It has 40 characters. The two commands need [GitHub's command `gh`](https://cli.github.com), signed in with `gh auth login`.

   **Is it still on `ospark`?** Paste this command, but do not press Return yet. Paste the commit directly behind it, without a space, and press Return:

   ```sh
   gh api --jq .status repos/tgoeke/OmniSpaceWM/compare/ospark...
   ```

   The answer must be `identical` or `behind`.

   **Is the tag still on it?** Run this with your version:

   ```sh
   gh api --jq .sha repos/tgoeke/OmniSpaceWM/commits/tags/tools-v0.1.0
   ```

   The answer must be exactly the commit that you copied, all 40 characters.

   **If both are right,** go on at once. Otherwise do not publish:

   - **An error or no answer:** keep the draft, and try again later.
   - **Clearly another answer,** such as `diverged`, `ahead` or another commit: find out who moved the tag or rewrote the branch, delete the draft and make a new version.
9. Edit the draft, turn **Set as the latest release** off, and publish it.

**The signed file is not secret before that.** Anyone who is signed in to GitHub can download it from the page of the run for a day, also if you never publish the draft.

## What Happens on GitHub

| Job | What It Does | What It Can Reach |
| --- | --- | --- |
| **check** | First compares the tag with `VERSION`, the `ospark` branch and the published releases. Then it runs [everything that GitHub checks](testing.md#what-github-checks), and keeps the package that it tested | Nothing secret |
| **sign** | Waits for the approval. Signs that package, has Apple notarize it, deletes the keys, and checks the result | The keys, each only in the step that needs it |
| **draft** | Makes the draft with the package, its checksum, the notes and the commit, and reads the file back | May write to the repository. No key |

The commit is read before any of its code runs, and the checksum of the package is taken before it is opened or installed. The package is kept for the signing only if everything passed, and only with that checksum. The tag, the branch and the published releases are checked again after the approval, and the tag and the branch once more when the draft is finished.

Every wait is a setting at the top of the job **sign** in `tools-release.yml`. The longest is `NOTARY_WAIT`, 30 minutes. If you make one longer, `make check` says which `timeout-minutes` must grow too.

## What Signing Changes

The program is built once. The one that passed the checks is the one that is signed, but a signature is part of a file. So **the program and the package have other bytes and another checksum than the tested ones.** After signing, [`compare-packages.sh`](../Scripts/compare-packages.sh) checks that the rest is the same:

- the code of the program without its signature, byte for byte. Only the memory size of `__LINKEDIT`, the part that holds the signature, may differ
- the identifier of the program. macOS ties permissions to the identifier
- every other file, and all owners, permissions and installer rules

Nothing starts the signed program in that job, because a program could change the file that is about to be published.

Then [`check-signed-package.sh`](../Scripts/check-signed-package.sh) asks macOS about the finished file: both signatures with their secure timestamps, Apple's attached answer, and two commands from `INSTALL.md`: the check of the download, and the question before a removal.

## When a Step Fails

No failure publishes anything. The message in the run says what is wrong.

| What Happened | What to Do |
| --- | --- |
| No run starts after you pushed the tag | Look at the list on the left of the [Actions page](https://github.com/tgoeke/OmniSpaceWM/actions). If **Release the tools** is turned off, turn it on. If it is missing, check that its file does not have the name of a workflow that is turned off, such as `release.yml` of the original project, because GitHub knows a workflow by its file name on every branch |
| The tag does not fit `VERSION`, or is not on `ospark` | Delete the tag, correct it and push it again. Nothing was signed |
| The version has a release already | Make a new version. A published file is never replaced |
| No Mac was free, or the network failed | **Re-run failed jobs:** the signing within seven days, and you approve it again. The last job within a day |
| The program or the package could not be signed | The script already tried twice, because Apple's time server can be away for a moment. Read the message, then run the failed jobs again |
| Apple refused the package | Its log is in the run. Correct the cause, and make a new version |
| GitHub finds no package to download | The tested one is deleted after seven days, the signed one after one. Delete an unfinished draft, then choose **Re-run all jobs** |
| The tag moved or the branch was rewritten during the run | Delete an unfinished draft. Find out who did it, then make a new version |
| Apple had no result in time | Run the job again later. It sends the package again |
| There is a draft already | Look at it. If you do not want it, delete it, then run the last job again |
| A draft is named **UNFINISHED** | The last job stopped halfway. Delete the draft, then run that job again |

GitHub hides drafts from jobs that may not write. So a published release stops a repeated run at its start, but a draft stops it only in the last job, after another signing. Neither is changed.

**Two runs for one tag wait for each other.** While the first one waits for your approval, a second one does not start. Reject or cancel the first one if you want the second.

## The Keys

They are secrets of the GitHub environment `release-signing`. **Its rules are the protection, and no file here sets them.** The workflow only names the environment, and without the rules it would sign without asking. Before you store a key there, and before each release, look at them in the settings of the repository, under **Environments**:

- **Required reviewers:** only the owner.
- **Prevent self-review:** off. The owner pushes the tag and is the only reviewer, so with it on, nobody could approve.
- **Deployment branches and tags:** only the tag rule `tools-v*`, and no branch.
- **Allow administrators to bypass configured protection rules:** off.

What happens to the keys:

- **In the run,** the certificates go into a temporary keychain with a random password, in a folder that only the job's user can read. The script deletes both when it ends, also after an error or if you cancel the run. A later step does it again, in case the script was killed.
- **If GitHub stops the whole machine,** nothing is deleted by the script. GitHub throws the machine away after every job, and that is the only protection then.
- **Never in a command line:** a key or a password. The ID of the key for Apple and the ID of its issuer are, because Apple's tool takes them in no other way. They are useless without the key.
- **The name on the certificates** is in every signed package, where anyone can read it. The logs leave it out.
- **When a certificate has expired,** the signing stops and says so. Publish a newly signed version before that.

[`DeveloperIDG2CA.cer`](../Installer/DeveloperIDG2CA.cer) is Apple's public certificate between its root and ours, from [Apple PKI](https://www.apple.com/certificateauthority/). It completes the signature. Nothing is set to be trusted.

## What Is Not Proven

- **Without a network,** macOS can accept the package only because Apple's answer is attached. GitHub checks that it is attached, but its machine is online and has just asked Apple about the same file. Only step 6 above, on a Mac that has never seen the file, tests the rest.
- **The tests without keys** use certificates made for the test, and stand-ins for GitHub and Apple. They cannot show that the real keys work, or how Apple answers.
