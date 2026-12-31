# Make a Release

How a version of `gather-windows` becomes a signed package on the [Releases page](https://github.com/tgoeke/OmniSpaceWM/releases). The owner makes it with one command, and only the owner publishes it.

**A release is built and signed on the Mac that the owner uses every day,** and not on a Mac that is thrown away afterward. [The Keys](#the-keys) says what that means. The tests run before that, in the check of the commit, in a [virtual Mac](virtual-mac.md).

- [One-Time Setup](#one-time-setup)
- [Steps](#steps)
- [What the Command Does](#what-the-command-does)
- [What Signing Changes](#what-signing-changes)
- [When a Step Fails](#when-a-step-fails)
- [The Keys](#the-keys)
- [The Workflow on GitHub](#the-workflow-on-github)
- [What Is Not Proven](#what-is-not-proven)

## One-Time Setup

You need Xcode 27.3, chosen with `xcode-select`, [GitHub's command `gh`](https://cli.github.com), signed in with `gh auth login`, and in your login keychain:

- **The certificates** Developer ID Application and Developer ID Installer of the same team, each with its key.
- **The notarization profile,** a key for Apple's notary service:
  1. In [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api), under **Team Keys**, make a key with the access **Developer**. Note its Key ID and the Issuer ID, and download the file. Apple offers it only once.
  2. Store it. Replace the capital words. Neither ID is secret, and the command has only the place of the key:

     ```sh
     xcrun notarytool store-credentials omnispacewm-notary --key FILE --key-id KEY_ID --issuer ISSUER_ID
     ```

  3. Check it. You see a list of earlier packages, or that there are none:

     ```sh
     xcrun notarytool history --keychain-profile omnispacewm-notary
     ```

  4. Delete the downloaded file.

## Steps

Work in a checkout of the branch `ospark`. If you pushed from another folder, run `git pull --ff-only` in it first.

1. Change the number in `VERSION`, and write what is new in [`Installer/release-notes.md`](../Installer/release-notes.md). Leave the words in `{{…}}` alone.
2. Push that to `ospark`, run [`make virtual-mac-check`](virtual-mac.md#run-a-check), and wait until the check of that commit is green.
3. Tag that commit, and push only the tag. In both commands, replace `0.1.0` with the number in `VERSION`, and `COMMIT` with the commit whose check is green:

   ```sh
   git tag tools-v0.1.0 COMMIT
   git push origin tools-v0.1.0
   ```

4. **Look at what changed** since the last release, above all in `Scripts`, `Plugins` and `Package.swift`. This code runs under your account, beside your keys. A bad commit could show a green check, so your look is the real guard.
5. In a terminal window, start the release with your version. The checkout must be on the tagged commit, without changed files:

   ```sh
   make release TAG=tools-v0.1.0
   ```

   - Compare the version and the commit that it shows, then type the answer that it asks for.
   - If macOS asks you to unlock the login keychain while this command runs, enter its password.
   - After the build, the command waits until you press Return. Then macOS asks for two keys, one after the other: `codesign` for the one of the Developer ID Application certificate, and `productsign` for the one of the Developer ID Installer certificate. Enter the password of your login keychain and click **Allow**, never **Always Allow**. It may ask twice for the same key.
   - Any other program or key, or a question for a signing key at any other time: click **Deny**.
   - If macOS does not ask for one of the two keys, it can be used without a question. [The Keys](#the-keys) says how to undo that.
   - Apple usually answers within minutes. The command waits up to 30. It keeps the Mac awake, but leave the lid open.

6. Open the draft on the Releases page, and download the package. **Keep the page open,** because you need its checksum in the next step.
7. **Check it before you open it.** Do [step 2 of `INSTALL.md`](../INSTALL.md#2-verify-the-package). Go on only if the first answer contains `accepted` and `Notarized Developer ID`, and all 64 characters of the checksum match the ones in the draft.

   **Is it signed by you?** Type `pkgutil --check-signature` and a space, drag the package into the window of your terminal application, and press Return. The line that starts with `1. Developer ID Installer:` must have your name. Otherwise do not publish.
8. Install it, as in `INSTALL.md`, and try it.
9. **Just before you publish, check the commit once more.** Copy it from the notes of the draft, under **Source**. It has 40 characters. The two commands need [GitHub's command `gh`](https://cli.github.com), signed in with `gh auth login`.

   **Is it still on `ospark`?** Paste this command, but do not press Return yet. Paste the commit directly behind it, without a space, and press Return:

   ```sh
   gh api --jq .status repos/tgoeke/OmniSpaceWM/compare/$(gh api --jq .object.sha repos/tgoeke/OmniSpaceWM/git/ref/heads/ospark)...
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
10. Edit the draft. Check that it shows the tag and that **Pre-release** is selected, then publish it.

## What the Command Does

[`release.sh`](../Scripts/release.sh) stops at the first problem, and never publishes.

1. **It downloads the tag** from GitHub into a new private folder, and runs only the scripts there. It needs a terminal window with a person, Xcode 27.3, and a checkout on the same commit without changed files. Only one release runs at a time on this Mac.
2. **It looks.** The tag must fit `VERSION` and be on a commit of `ospark` on GitHub. The newest [check](testing.md#what-github-checks) of exactly this commit must be green, and the version must have no release or draft yet.
3. **It asks you** to type the version.
4. **It looks at your certificates** and asks Apple whether the notarization profile works.
5. **It builds the package,** takes its checksum and looks at its contents. It waits for you, then asks GitHub about the tag and the check again.
6. **It signs** the program and the package, and compares the result with the built package, as the next section says. Then it has Apple notarize it, and attaches Apple's answer. Each step accepts only the file with the checksum that the step before gave.
7. **It asks macOS** about the finished file, and GitHub about the check once more.
8. **It makes the draft** with the package, its checksum, the notes and the commit, and reads the file back.
9. **It deletes the private folder,** also after a failure or Ctrl-C. Once Apple's answer is attached, the signed package stays until the draft is made, with its checksum and commit, in a folder in `~/Library/Application Support/works.summitcode.omnispacewm/release`. If both are the same, the program in it is from this commit and it has your certificate, the next start repeats step 7 and uploads it. Other files that you put in this folder stay.

**Nothing starts the program before you do.** The tests ran with another build of the same commit, so step 8 above is the first time that the released program runs.

The waits are settings, for example `make release TAG=tools-v0.1.0 NOTARY_WAIT=1h`. The first lines of [`sign-package.sh`](../Scripts/sign-package.sh) list them. Other variables of your shell are left out, because some can change what is built.

## What Signing Changes

A signature is part of a file. So **the signed program and package have other bytes and another checksum than the built ones.** After signing, [`compare-packages.sh`](../Scripts/compare-packages.sh) checks that the rest is the same:

- the code of the program without its signature, byte for byte. Only the memory size of `__LINKEDIT`, the part that holds the signature, may differ
- the identifier of the program. macOS ties permissions to the identifier
- every other file, and all owners, permissions and installer rules

Then [`check-signed-package.sh`](../Scripts/check-signed-package.sh) asks macOS about the finished file: both signatures with their secure timestamps, Apple's attached answer, whether macOS accepts the download, and whether the program is `gather-windows` with a Developer ID.

## When a Step Fails

No failure publishes anything. After most of them, correct the cause and start the same command again.

| What Happened | What to Do |
| --- | --- |
| The tag could not be downloaded | Push it, as in step 3 above |
| The tag does not fit `VERSION`, or its commit is not on `ospark` | Delete the tag, correct it and push it again. Nothing was signed |
| The folder is not on the commit of the tag | Run `git switch --detach tools-v0.1.0` with your version |
| The tag is on another commit than "this run" | The tag moved. Find out who did it |
| Files differ from the commit | Undo the changes, or commit them for a new version |
| Another release is running | Wait until it ends, or stop it with Ctrl-C in its window |
| The version has a release already | Make a new version. A published file is never replaced |
| The commit was not checked, or its check has not ended or did not pass | If the check failed or was cancelled, choose **Re-run all jobs** in that **Check**. First let a newer check on `ospark` end, because this would cancel it. If it waits for our virtual Mac, run `make virtual-mac-check`. If the commit has a fault or was never the newest one on `ospark` after a push, make a new version |
| There is no valid certificate | It expired, or its key is missing. Make a new one, and release a newly signed version |
| There are several valid certificates | Normal after the yearly renewal. The message shows the number and the last day of each one. Add the number of the newest: `make release TAG=tools-v0.1.0 SIGN_APPLICATION=NUMBER SIGN_INSTALLER=NUMBER` |
| The two certificates belong to different teams | Choose two of the same team, as in the row above |
| The profile is missing or refused, or the login keychain is locked | Unlock **login** in Keychain Access, then run the check in step 3 of the [setup](#one-time-setup). If it works, start again. Only if it says that the profile is missing or refused, do the [setup](#one-time-setup) of the profile again. For one with another name, add `NOTARY_PROFILE=NAME` |
| The program or the package could not be signed | You clicked **Deny**, did not answer within five minutes, or Apple's time server was away twice. Start again |
| The package could not be sent to Apple | Apple's answer, if there is one, is above the message. Start again: the version is still free |
| Apple's answer could not be attached | Apple accepted the package, but its servers were slow. Start again: the version is still free. `STAPLE_TRIES=40` waits about ten minutes instead of five |
| The package is not the one that was built or signed | Another program changed it. Find out which one before you start again |
| The package was signed with another certificate | If it was a kept package and you did not choose another certificate since, delete the folder that the message names, and find out where it came from. Then start again |
| The kept package is not from this commit, or not the one that was notarized | Delete the folder that the message names. If you did not move the tag, find out what changed the file. Then start again |
| The signature lacks a certificate up to Apple's root | Download **Developer ID - G2** from [Apple PKI](https://www.apple.com/certificateauthority/) and double-click it. Never set a certificate to "Always Trust" |
| "The finished package" did not pass a check | If the network was away, start again: the package is kept. Otherwise delete the folder of the kept package, and do what the next row says |
| "After signing" something differs | Correct the cause on `ospark`. The version is still free: delete the tag, and set it again when the new commit is green |
| Apple accepted the package, but it could not be kept with its record | The disk may be full. The message shows where the package is. Make space, and start again. If `record.txt` is beside the package, only the last checks and the upload are repeated. Otherwise it is built, signed and sent again |
| macOS did not say which certificate the package was signed with | Start again. If the message also shows where the package is kept, only the last checks and the upload are repeated |
| "Move these files to another folder" | The command did not make them, and does not delete them. Move them, then start again |
| The draft has another title or other notes, or not exactly the uploaded package | Something changed it before it was finished. Delete it, then start again |
| Apple refused the package | Its log is above the message. Correct the cause, and make a new version |
| Apple had no result in time | Start again later. It is built, signed and sent again |
| The signed package is kept | On the Releases page, a draft named `gather-windows` with the version is finished: go on with step 6 above. Otherwise delete a draft named **UNFINISHED**, and start again: only the last checks and the upload are repeated |
| The release is not a draft any more | Something published it before it was finished. A published version is never changed: make a new one |
| There is a draft already | Look at it. If you do not want it, delete it, then start again |
| The window was closed or the Mac crashed | A folder named `tmp.…` can be left in the folder that `getconf DARWIN_USER_TEMP_DIR` names. It has a copy of the source and the package, and no key |

## The Keys

**The keys never leave your login keychain,** and the command changes nothing there. It never sees your password: macOS asks for it. But this is your everyday Mac, so:

- **Any program that runs under your account can ask for the signing keys,** a coding agent included. The question of macOS is the protection, so allow only the two that [step 5](#steps) names. Another program could still ask in the same moment with the same names. **Always Allow** would remove it: then every such program could sign in your name without a question.
- **If you clicked Always Allow by mistake,** or macOS did not ask for a key: in Keychain Access, open **login**, then **My Certificates**. Do this for each of the two certificates: open the arrow beside it, double-click the key, open **Access Control**, choose **Confirm before allowing access**, remove `codesign` and `productsign` from the list below it, and save. With **Allow all applications to access this item**, macOS never asks, whatever the list says.
- **The notarization profile may work without a question.** Another program under your account could send software to Apple with it, but not sign with it. If you suspect that, revoke the key in App Store Connect.
- **Software on this Mac could change what is built.** A Mac of GitHub starts fresh for each job, and this one does not.
- **The question for the version** stops a release that something starts by mistake. It does not stop a program that wants to do harm.

**The name on the certificates** is in every signed package, where anyone can read it. The name of your account on this Mac is not: the package is made without it.

## The Workflow on GitHub

[`tools-release.yml`](../.github/workflows/tools-release.yml) could sign on GitHub's Macs, but it cannot be started at present. GitHub starts such a workflow only if it is also on the default branch, `main`, and `main` gets only finished stages of the app.

**A second copy of the keys** is in the GitHub environment `release-signing`. In the settings of the repository, under **Environments**, it must have: only the owner under **Required reviewers**, **Prevent self-review** off, only the tag rule `tools-v*`, and **Allow administrators to bypass configured protection rules** off. No file here sets these rules. [`DeveloperIDG2CA.cer`](../Installer/DeveloperIDG2CA.cer), Apple's public certificate between its root and ours, is only for this workflow.

## What Is Not Proven

- **That the package is the tested build.** Both come from the same commit and Xcode 27.3, but nobody compares them.
- **Without a network,** macOS can accept the package only because Apple's answer is attached. The command checks, with a network, that it is attached and valid. We do not test whether macOS accepts or installs the package without one.
- **The tests of the command** use stand-ins for GitHub, Apple and the signing programs, in a sandbox that cannot reach a key. They cannot show that the real keys work, or how macOS and Apple answer.
