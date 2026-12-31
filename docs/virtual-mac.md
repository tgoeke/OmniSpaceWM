# Check in a Virtual Mac

GitHub's own Macs have an older macOS than the tools need, and often none is free. This page is for the owner, who lets the check after a push run in a virtual Mac on their own Mac instead: a complete macOS in a file, without a window, that is deleted after one check. The result appears on GitHub as usual.

- [Run a Check](#run-a-check)
- [Check the App](#check-the-app)
- [Set It Up](#set-it-up)
- [How It Works](#how-it-works)
- [What Keeps the Mac Safe](#what-keeps-the-mac-safe)
- [Turn It Off](#turn-it-off)
- [When Something Fails](#when-something-fails)
- [Update It](#update-it)
- [Remove Everything](#remove-everything)

**Releases are never built or signed in the virtual Mac,** because another company prepared its image. The owner [makes them](releasing.md) on their own Mac. A release needs only the result from here: the check of its commit on `ospark` must have passed. A check on another branch does not count, even for the same commit.

## Run a Check

After a push to `ospark`, or to another branch with these tools, go to the main folder of a checkout of the branch `ospark`. The command runs scripts from that folder on your real Mac, so do not start it from a branch that you have not looked at:

```sh
make virtual-mac-check
```

It ends when the check has ended, and says whether it passed. **To stop it,** press Ctrl-C once and wait until the virtual Mac is deleted. If it already had the job, the command also asks GitHub to cancel the run. See there whether it did. Before that, the run keeps waiting there: start the command again, or cancel the run on GitHub.

A push without this command waits on GitHub for up to 24 hours and then fails.

**After several pushes:**

- **To the same branch:** the newer push cancels the older check, even if it already runs.
- **To different branches:** no check cancels another, unless the names differ only in capital letters. A push to another branch leaves the check on `ospark` as it is. But the command starts only if a single check of the tools waits, whatever its branch. Cancel the others on GitHub. When the first has ended, choose **Re-run all jobs** in the next one, and start the command again.

**A few kinds of characters in the name of a branch are refused,** such as `#` or a quotation mark. Letters, digits and `. _ / + = , @ -` can be used.

## Check the App

The tests of OmniSpaceWM run in the same kind of virtual Mac, from an image of their own. It checks a push to any branch of the app that has [`app-check.yml`](https://github.com/tgoeke/OmniSpaceWM/blob/dev/.github/workflows/app-check.yml): format, lint, build, the Python tests and the Swift tests. After the push, go to the main folder of a checkout of the branch `ospark`, not to that of the app:

```sh
make virtual-mac-app-check
```

Everything under [Run a Check](#run-a-check) holds here too. A check of the tools and one of the app can wait at the same time, but only one virtual Mac runs at a time.

**The result on GitHub names each test** that failed, was skipped or did not run. With any of them, the check fails. Only a test named in `Scripts/known-test-failures.txt` of the app may fail. At present, that list is empty. The live tests of the app are left out, because they depend on the permissions, programs, displays or speed of a real Mac. The result says how many they are, and its log names them.

**As of December 29, 2026,** three complete checks ran on trial branches of the app with a real virtual Mac: two passed, and one failed because of a real fault. Another one was stopped halfway and left nothing behind. A check took about 13 minutes on an M4 Max with 128 GB.

### Set It Up for the App

First do everything under [Set It Up](#set-it-up).

1. Make the image. It copies `ospark-base`, starts the copy with the closed network, and downloads several GB into it:

   ```sh
   ./Scripts/virtual-mac.sh prepare-app
   ```

   The result is `omnispacewm-base`, with a display of 1920 x 1080 and:

   - Nix (as [Lix](https://lix.systems)), and the tools that `make setup` of the app gets through it
   - the Swift version in `.swift-version` of the app
   - [BlackHole](https://existential.audio/blackhole/), a silent sound output, which one test needs

   Lix and BlackHole are compared with the checksums in `virtual-mac.sh`. Nothing is installed on your own Mac. The source is the last commit of the branch `dev`, and only if the owner brought the branch there.

2. Before the push, set the variable `APP_CHECK_RUNNER` of the repository. Without it, the check of the app fails at once on a machine of GitHub, because GitHub would count a skipped check as passed:

   ```sh
   gh variable set APP_CHECK_RUNNER --repo tgoeke/OmniSpaceWM --body omnispacewm-virtual-mac
   ```

**To turn it off,** turn off its workflow, and cancel a run that already waits. A branch that requires the check then accepts no merge:

```sh
gh workflow disable app-check.yml --repo tgoeke/OmniSpaceWM
```

**To update it,** give the old image a free name, and make a new one. That is needed after a new `ospark-base`, and useful after the app asks for another Swift or other tools: until then, each check downloads them again.

```sh
TART_HOME="$VIRTUAL_MAC_FOLDER/tart" "$tart" rename omnispacewm-base omnispacewm-base-old
./Scripts/virtual-mac.sh prepare-app
```

If you set `VIRTUAL_MAC_REPOSITORY` to another repository, its image is called `omnispacewm-base-OWNER.NAME`. An older `omnispacewm-base` can come from that repository too. If so, make it again.

## Set It Up

You need an Apple silicon Mac with macOS 27, and a drive with the APFS format and about 300 GB free (a check wants at least 200 GiB). APFS copies the image of about 87 GB in a moment, and only changes take space.

### 1. The Folder

Everything except for Softnet is in one folder, which must be named `OmniSpaceWM-virtual-macs`. The scripts delete nothing outside it. Set `VIRTUAL_MAC_FOLDER` if yours is not where [`virtual-mac.sh`](../Scripts/virtual-mac.sh) looks. The commands below use it:

```sh
export VIRTUAL_MAC_FOLDER=/Volumes/RazerStore/OmniSpaceWM-virtual-macs
export TART_HOME="$VIRTUAL_MAC_FOLDER/tart" TART_NO_AUTO_PRUNE=1
tart="$VIRTUAL_MAC_FOLDER/tools/tart.app/Contents/MacOS/tart"
```

The second line also keeps Tart from deleting images by itself when space is short.

- `tools/tart.app`: [Tart](https://github.com/cirruslabs/tart/releases) 2.43.0, which runs virtual Macs
- `download/softnet.tar.gz`: [Softnet](https://github.com/cirruslabs/softnet/releases) 0.26.0

Compare both downloads with the checksums on their release pages. Then get the image, a download of about 70 GB:

```sh
"$tart" pull ghcr.io/cirruslabs/macos-golden-gate-xcode:27.3
```

Its makers can put another image under the same name later. The next step takes only the one with the checksum in `virtual-mac.sh`.

### 2. Softnet

**Softnet closes the network of the virtual Mac.** Without it, the virtual Mac could reach every device in your home network, so no check starts.

> [!IMPORTANT]
> **Softnet starts with administrator rights,** because macOS lets nobody else make such a network. When a check starts it, it gives them up as soon as the network is ready. But any program that runs under an administrator's account can start it too, and can tell it to keep them. It has no signature of a known developer. The checksum below only proves that it is the published file.

It goes on the internal drive, in a folder that only an administrator can change. On an external drive, macOS ignores the right to start as administrator, and any program of yours could replace it.

**It also changes a setting of macOS** at every start: an address for a virtual machine is reserved for 10 minutes instead of a day, and the name that a machine gives itself does not count. That is for virtual machines and Internet Sharing on this Mac, not for your own network. Softnet replaces the whole entry `bootpd` in the file that the first step below looks at.

`sudo` asks for your password. Run these commands one after the other. **From step 2 on, stop if one reports an error.**

1. See what is there already. This changes nothing:

   ```sh
   settings=/Library/Preferences/SystemConfiguration/com.apple.InternetSharing.default.plist
   /bin/ls -lde / /usr /usr/local /usr/local/libexec /usr/local/libexec/omnispacewm \
     /usr/local/libexec/omnispacewm/softnet "$settings"
   ```

   `ls` reports an error for each part that is missing. Here, that is what you want:

   - **The first three** must belong to `root wheel` with `drwxr-xr-x`, and have no numbered lines below them. An `@` after that is fine.
   - **`/usr/local/libexec`** is missing on most Macs. If it is there, it must look like the first three.
   - **`omnispacewm` and `softnet`** must be missing, except for an update. If they are there and you did not make them with these steps, stop. If you did, the folder must look like the first three too.
   - **The settings file** can be there or not.

   **Only the first time,** write down how it was, for the removal. For an update, leave this out: the file has the values of Softnet by then. If you do it by mistake, nothing changes:

   ```sh
   before="$VIRTUAL_MAC_FOLDER/before-softnet"
   [[ ! -e "$before" ]] && mkdir "$before-unfinished" &&
     { [[ ! -e "$settings" ]] || cp "$settings" "$before-unfinished/settings.plist"; } &&
     { [[ ! -e /usr/local/libexec ]] || touch "$before-unfinished/libexec-was-there"; } &&
     mv "$before-unfinished" "$before"
   ls -ld "$before"
   ```

   The last command must show the folder. It can be empty. If it is missing, an earlier try was interrupted: delete `before-softnet-unfinished`, and do this again.

2. Make the folder. If `/usr/local/libexec` is there, leave it out of this command:

   ```sh
   sudo install -d -o root -g wheel -m 755 /usr/local/libexec /usr/local/libexec/omnispacewm
   ```

3. Copy the program there. An old one goes first, because a file that has the special right must never be written into. The new one has no such right yet:

   ```sh
   sudo rm -f /usr/local/libexec/omnispacewm/softnet
   tar -xOzf "$VIRTUAL_MAC_FOLDER/download/softnet.tar.gz" softnet | sudo tee /usr/local/libexec/omnispacewm/softnet > /dev/null
   ```

4. In the main folder of this repository, compare it with the checksum in `virtual-mac.sh`. Go on **only if this says `OK`:**

   ```sh
   checksum="$(sed -n 's/^softnet_checksum=//p' Scripts/virtual-mac.sh)"
   echo "$checksum  /usr/local/libexec/omnispacewm/softnet" | shasum -a 256 -c -
   ```

   Otherwise, remove it again: `sudo rm /usr/local/libexec/omnispacewm/softnet`

5. Let administrators, and nobody else, start it. The `4` gives it the rights of its owner, `root`:

   ```sh
   sudo chown root:admin /usr/local/libexec/omnispacewm/softnet
   sudo chmod 4750 /usr/local/libexec/omnispacewm/softnet
   ```

[Remove Everything](#remove-everything) undoes all of this.

### 3. The Prepared Image

```sh
./Scripts/virtual-mac.sh prepare
```

This copies the downloaded image and starts the copy without a window or any network. It adds GitHub's runner program, a mark by which the scripts recognize it, and public name servers. It also turns on Gatekeeper, which the makers of the image had turned off. Nothing personal goes into it. The copy becomes `ospark-base`, which every check starts from.

### 4. GitHub

Set the variable `CHECK_RUNNER` of the repository. From then on, each check after a push waits for this Mac:

```sh
gh variable set CHECK_RUNNER --repo tgoeke/OmniSpaceWM --body ospark-virtual-mac
```

In the settings of the repository, under **Actions > General**, runs of all outside contributors must need approval.

## How It Works

```mermaid
flowchart LR
    push[Push to a branch] --> job[Check waits on GitHub]
    cmd[make virtual-mac-check] --> ours{The owner's own push,<br>and the only one waiting?}
    ours -- no --> stop[Stop and say why]
    ours -- yes --> copy[Copy the image, start it,<br>try the closed network]
    copy --> register[Register it for one job]
    register --> run[Virtual Mac does the job]
    job --> run
    run --> result[Result on GitHub]
    run --> gone[Copy is deleted]
```

- **[`virtual-mac.sh`](../Scripts/virtual-mac.sh)** runs on your Mac. Every wait and limit is a setting, listed at its top.
- **[`virtual-mac-guest.sh`](../Scripts/virtual-mac-guest.sh)** runs only inside the virtual Mac.
- **[`check.yml`](../.github/workflows/check.yml)** does the same steps as on GitHub's Mac. Those that install packages or change trust first ask [`throwaway-mac.sh`](../Scripts/throwaway-mac.sh). Both kinds are virtual machines, and macOS must say so. Ours must also have the mark.

The two Macs talk through a channel of Tart, not through the network.

**What was tried,** as of December 26, 2026, by hand and without GitHub:

- Every step of `check.yml` passed in a copy of the prepared image, in about 9 minutes.
- A stand-in for the runner got another job. No step of it ran, and the virtual Mac turned off. Without the right to do that, it still ran no step.
- The test of the network noticed an open one.

**With jobs from GitHub and with Softnet,** on December 27, 2026:

- Two checks passed, in 10 and 24 minutes. One was stopped with Ctrl-C, and one failed on purpose. Each time, the virtual Mac was deleted and no runner was left.
- While a check ran, the router, this Mac and five other devices at home did not answer the virtual Mac, and the internet did.

**Not tried:** the cleanup after a real crash of the command.

**A green check does not say that Gatekeeper accepts the package,** on GitHub's Mac or here. The package of a check is not signed by a known developer. Only a [release](releasing.md) is, and there the owner's Mac asks Gatekeeper.

## What Keeps the Mac Safe

- **Only your own push gets in.** The command refuses every run that is not a push by the owner to a branch of this repository, or whose commit is not on that branch. It also stops if another waiting job could take the runner.
- **No step of another job runs.** GitHub gives the runner any job with its label, so another one could still arrive in the seconds before the pickup. Then the runner fetches it and the actions that it names. But before the first step, a script compares it with the expected one, down to the attempt. If they differ, it ends the part of the runner that does the steps, turns the virtual Mac off, and never lets the job go on. The job then fails on GitHub, because its runner is gone.
- **One job.** The registration is made on your Mac and works for one job. Your GitHub login stays outside. The registration goes through a pipe, so no command line or log has it.
- **Nothing is shared.** The virtual Mac gets no folder, key, login or clipboard of yours.
- **The network is closed.** Softnet lets it reach the internet, but no private address and not your Mac, and passes no IPv6 at all. Those rules are the protection. If this Mac is in a network that they do not cover, or has a route to one, no check starts. A separate program watches this from the start of the virtual Mac to its end. If that or the way of this Mac to the internet changes, for example through a VPN, it stops the virtual Mac within seconds, also while the command waits for GitHub.
- **The network is tried** before each registration, as a basic test. Your Mac and your router must answer your own Mac, and must be silent for the virtual one: to a ping, and on a few usual ports. With IPv6, nothing at all may answer. This does not try every port, or your other devices.
- **It is deleted** after every run, also after a failure or Ctrl-C. If your Mac crashes, the next start names what was left and removes it. Only copies that the command wrote down itself, with its own kind of name, are ever deleted.
- **Your real Mac still refuses** to install packages or to change trust, whatever files or variables it has.

**What remains:** in the few seconds until a new route is noticed, a program inside could use it. So do not connect a VPN during a check. A fault in Apple's virtualization or in Softnet could let a program out. The virtual Mac can also reach the public address of your home, like everyone on the internet. If your router shows its settings page there, add that address to `VIRTUAL_MAC_BLOCK`, for example `203.0.113.7/32`.

## Turn It Off

```sh
gh variable delete CHECK_RUNNER --repo tgoeke/OmniSpaceWM
```

The next push goes to GitHub's Macs again. The check fails there until they have macOS 27.3 or later, and no release is possible without a passed check. A run that already waits keeps waiting for the virtual Mac: cancel it, and start it again on GitHub.

## When Something Fails

| It Says | What to Do |
| --- | --- |
| No check waits for this virtual Mac | Push first. If you did, look whether `CHECK_RUNNER`, or `APP_CHECK_RUNNER` for the app, was set before the push |
| More than one job could take this runner | Cancel all but one of the named runs on GitHub, and run them again later. See [Run a Check](#run-a-check) |
| Run … is refused | Do not run it here. It is not your own push, and the message says what is wrong |
| … has another checksum, so it is not used | Its makers replaced the file. If the app already uses a newer one, take the version and checksums from its folder `.github/actions`, and change them in `virtual-mac.sh` |
| The image is not made, because it was not the owner … | Look at the last change of that branch. If you agree with it, push to the branch yourself |
| GitHub does not say who brought … to commit … | The branch changed a moment ago, or GitHub is late. Start again in a few minutes |
| The network of this Mac is not watched any more | The program that watches it ended. Start again |
| The virtual Mac could now reach a network …, or the way of this Mac to the internet changed | This Mac got a new network or route during the run, perhaps through a VPN. Disconnect it, and start again |
| The name of its branch has unusual characters | Push the commit to a branch with another name |
| Softnet … | Follow [Softnet](#2-softnet) again |
| The network of the virtual Mac is not as it should be | It has no internet, something at home answered, or a try itself did not work. The line before says which. It got no job |
| GitHub did not give the job to the virtual Mac in time | GitHub could want a newer runner program. See [Update It](#update-it) |
| The router does not answer this Mac | Find a port on which it does, and set `VIRTUAL_MAC_PORTS`, for example to `22 53 80 443 8080` |
| This Mac does not answer, or could be in stealth mode | Its firewall keeps it silent, so the test could prove nothing. Without stealth mode, a check can run |
| A network that is not in the list of blocked ones | This Mac also reaches a network with public addresses, perhaps through a VPN. Disconnect it, or add its range to `VIRTUAL_MAC_BLOCK`. A VPN that takes all traffic must be disconnected |
| GitHub gave the virtual Mac another job | No step of it ran. Look on GitHub which one it was. Cancel what should not be there. If it was your own push, its check fails: first start the command again for a check that still waits, then choose **Re-run all jobs** in the failed one |
| GitHub says that the check passed, but something went wrong here | The result on GitHub counts. The rest of the message says what failed on this Mac |
| An earlier run ended without cleaning up | Nothing. It is cleaned up now |
| … is really in another place | A folder further up is a link. Set `VIRTUAL_MAC_FOLDER` to the path that `pwd -P` shows there |
| The note about the runner … cannot be read, or runner … on GitHub is not … | The message names the note, the runner and the folder. Look at them, and remove by hand what is left |
| The runner … could not be removed | Start `./Scripts/virtual-mac.sh clean` later, or remove it in the settings of the repository, under **Actions > Runners** |

## Update It

GitHub gives no job to a runner program that is about two months behind. For a newer one, change `runner_version` and `runner_checksum` in `virtual-mac.sh`. The checksum is on the [release page](https://github.com/actions/runner/releases). For a newer macOS or Xcode, pull the new image, and change `source_image` and `source_digest` too. `"$tart" fqn` with the name of the image shows its checksum. For a newer Xcode, also change its version in `virtual-mac-guest.sh`, `check.yml`, `tools-release.yml` and `release.sh`, in every place. If the app moves to it too, do the same in its `app-check.yml`: in `DEVELOPER_DIR`, and in the step that requires this version. Until then, the check of the app fails with the new image.

For a newer Softnet, download it, change `softnet_checksum`, and follow [Softnet](#2-softnet) again. That needs no new image.

Also change the versions under [Set It Up](#set-it-up).

After the other changes, make the prepared image again. Do not delete the old one: give it a free name, for example with its version of macOS. Checks use only `ospark-base`, and `omnispacewm-base` for the app. The second is a copy of the first, so it keeps the old runner, macOS and Xcode until it is made again too:

```sh
TART_HOME="$VIRTUAL_MAC_FOLDER/tart" "$tart" rename ospark-base ospark-base-27.3
./Scripts/virtual-mac.sh prepare
TART_HOME="$VIRTUAL_MAC_FOLDER/tart" "$tart" rename omnispacewm-base omnispacewm-base-27.3
./Scripts/virtual-mac.sh prepare-app
```

If you set `VIRTUAL_MAC_REPOSITORY`, use the name `omnispacewm-base-OWNER.NAME` for the second one.

## Remove Everything

1. [Turn it off](#turn-it-off), also [for the app](#set-it-up-for-the-app).
2. Remove what a crashed run may have left, and see that nothing runs:

   ```sh
   ./Scripts/virtual-mac.sh clean
   "$tart" list
   ```

3. Remove Softnet, if you installed it with the steps above. First see what you wrote down then:

   ```sh
   before="$VIRTUAL_MAC_FOLDER/before-softnet"
   ls "$before"
   ```

   If the folder is missing, stop: nobody knows how the settings were. If `libexec-was-there` is in it, leave `/usr/local/libexec` out of the second command:

   ```sh
   sudo rm /usr/local/libexec/omnispacewm/softnet
   sudo rmdir /usr/local/libexec/omnispacewm /usr/local/libexec
   ```

4. Undo its setting. First see what is there now:

   ```sh
   settings=/Library/Preferences/SystemConfiguration/com.apple.InternetSharing.default.plist
   plutil -p "$settings"
   ```

   If there is no such file, Softnet never ran, and there is nothing to undo. Otherwise, `bootpd` should have exactly the two values of Softnet:

   ```text
   "DHCPLeaseTimeSecs" => 600
   "dhcp_ignore_client_identifier" => true
   ```

   > [!WARNING]
   > If `bootpd` has another value or something else in it, Internet Sharing or another program changed it after Softnet. The next commands would lose that change, so stop and look at it first.

   - **If `settings.plist` was written down,** and `plutil -p "$before/settings.plist"` shows a `bootpd` in it, put that one back:

     ```sh
     sudo plutil -replace bootpd -xml "$(plutil -extract bootpd xml1 -o - "$before/settings.plist")" "$settings"
     ```

   - **Otherwise,** remove the entry, and look again:

     ```sh
     sudo plutil -remove bootpd "$settings"
     plutil -p "$settings"
     ```

     If this shows only `{` and `}`, and no `settings.plist` was written down, delete the file: `sudo rm "$settings"`

5. Move the folder `OmniSpaceWM-virtual-macs` to the Trash, with every virtual Mac in it. All that this page put there can be downloaded or made again.
6. If Tart was ever started without `TART_HOME`, it made empty folders in your home folder. These commands remove only empty folders:

   ```sh
   rmdir ~/.tart/cache ~/.tart/tmp ~/.tart
   ```
