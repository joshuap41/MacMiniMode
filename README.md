<p align="center">
  <img src="docs/icon.png" width="128" alt="Mac mini Mode icon">
</p>

<h1 align="center">Mac mini Mode</h1>

<p align="center">Keep a plugged-in MacBook running with the lid closed. Unplug it and it sleeps like a normal laptop again.</p>

<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文（安装说明）</a></p>

> This is a hardened fork of [Pama-Lee/MacMiniMode](https://github.com/Pama-Lee/MacMiniMode). There is no prebuilt download here. The installer on the upstream releases page does not include the changes in this fork.

## Install

You need Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/joshuap41/MacMiniMode.git
cd MacMiniMode
scripts/build.sh
open build/MacMiniMode.pkg
```

Follow the installer. You will be asked for your Mac password once. A new icon then appears in the menu bar, and it is already working, no restart needed.

Unless you have your own Developer ID certificates, the package you build is not signed or notarized, so it is only meant for the Mac you built it on. The app and the background service only trust each other when they come from the same build, so always install the whole package. Requires macOS 12 or later, on Apple silicon or Intel.

<p align="center">
  <img src="docs/installer-en.png" width="620" alt="Mac mini Mode installer">
</p>

## What it does

Mac mini Mode turns a MacBook into an always-on home server or headless Mac. It gives you clamshell mode without an external display or a dummy HDMI plug, and there is no `caffeinate` or `sudo pmset disablesleep` to remember. Because it follows the power adapter, your MacBook never stays awake inside your bag.

- **On when plugged in**: sleep is disabled on AC power, so your Mac keeps running with the lid closed and no display attached.
- **Off when unplugged**: normal sleep returns on battery. If the lid is already closed, the Mac sleeps right away.
- **Menu bar control**: switch between Automatic, Always On and Always Off, and see the current state at a glance.
- **Quit and Allow Sleep**: choosing Quit switches to Always Off and waits until sleep is allowed. The setting stays off after reconnecting power or restarting; choose Automatic or Always On to enable it again. Logging out, restarting or shutting down macOS preserves the selected mode. Other power settings are unchanged.
- **Screen off with the lid closed**: the built-in display's backlight turns off when you close the lid and returns to its previous brightness when you open it. Remote desktop and running apps are not interrupted. It never touches an external display. Can be switched off in the menu.
- **Locks when the lid closes**: while the mode is on, closing the lid locks the screen, even with an external display connected. It locks once per closing, so unlocking over Screen Sharing keeps working.
- **Only the app can switch modes**: the background service accepts mode changes from the menu bar app it was built with, or from root. Other local programs are refused.
- **Health Check**: one click checks whether Remote Login, Screen Sharing, the battery and power settings are ready, and copies diagnostics for bug reports.
- **Battery cutoff**: in Always On on battery, the app stops keeping the Mac awake at 20%, and a closed Mac goes to sleep. It resumes at 25% or when you plug in.
- **Heat cutoff**: macOS reports heat as levels, not degrees. When it reports "serious", you get a warning. If that lasts 2 minutes, or the level reaches "critical", the app stops keeping the Mac awake in every mode, and a closed Mac goes to sleep. It resumes once the Mac has cooled down and the lid is open; with an external display on power, cooling down is enough.
- **Command line**: `macminimode status`, and `macminimode on|off|auto`, which asks for an admin password.

## Updates

This fork does not check for updates on its own, because releases come from the upstream project and would replace the hardening here. **Check for Updates Automatically** in the menu turns daily checks on. An update is only offered if it is notarized and signed by the same team as the running app, and it is verified again right before it opens, so a build you made without a Developer ID certificate never installs one. To update such a build, review the upstream changes, merge them and run `scripts/build.sh` again.

## Tests

`scripts/test.sh` runs every check: the lid lock, who may switch modes, update verification, quitting, both cutoffs, and the real background service in simulation. The service runs with `--dry-run`, so nothing on your Mac changes. GitHub runs the same checks, plus a full package build, on every push and pull request.

## Troubleshooting

Update to the latest version first. If your Mac still sleeps with the lid closed, choose **Health Check…** from the menu bar icon, click **Copy Diagnostics**, and paste it in [Issues](../../issues). A common cause is remote desktop or cleaner software that rewrites power settings on a timer; the app now restores the setting right away and notes it in the log.

If the screen is still dark after you open the lid (rare, for example if the app was force-quit while the lid was closed), press the brightness-up key (F2). Over a remote connection you can also run `macminimode screen-on`.

## Uninstall

```bash
sudo /Applications/MacMiniMode.app/Contents/Resources/uninstall.sh
```

## License

[MIT](LICENSE)
