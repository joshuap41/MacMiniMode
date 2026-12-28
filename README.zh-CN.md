<p align="center">
  <img src="docs/icon.png" width="128" alt="Mac mini 模式图标">
</p>

<h1 align="center">Mac mini 模式</h1>

<p align="center">让插着电的 MacBook 合上盖子也能一直运行；拔掉电源，它又是一台正常睡眠的笔记本。</p>

<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

> 这是 [Pama-Lee/MacMiniMode](https://github.com/Pama-Lee/MacMiniMode) 的加固分支，不提供现成的安装包。上游发布页的安装包不包含这里的改动。

## 安装

需要先装好 Apple 的命令行工具（`xcode-select --install`）。

```bash
git clone https://github.com/joshuap41/MacMiniMode.git
cd MacMiniMode
scripts/build.sh
open build/MacMiniMode.pkg
```

按安装器提示一路继续，中途输入一次开机密码。装完菜单栏会多出一个图标，这时已经在工作了，不用重启。

除非你有自己的 Developer ID 证书，否则构建出来的安装包没有签名和公证，只适合在构建它的这台 Mac 上安装。应用和后台服务只信任同一次构建的对方，所以每次都要完整安装。支持 macOS 12 及以上，Apple 芯片和 Intel 均可。

<p align="center">
  <img src="docs/installer-zh.png" width="620" alt="Mac mini 模式安装器">
</p>

## 它做什么

把 MacBook 放在家里当 Mac mini、家用服务器或无头主机用：合盖不休眠，不需要外接显示器或 HDMI 假负载，也不用记着敲 `caffeinate` 或 `sudo pmset disablesleep`。它跟随电源适配器自动开关，所以 MacBook 不会在包里一直醒着。

- **插电自动开启**：接入电源后不再睡眠，合盖、不接显示器也照常运行。
- **拔电自动关闭**：切到电池立即恢复正常睡眠；已合盖则直接入睡。
- **菜单栏切换**：自动、始终开启、始终关闭三档，当前状态一眼可见。
- **退出并恢复睡眠**：主动退出时切换到「始终关闭」，确认已允许睡眠后再退出。再次插电或重启也不会自动开启，需重新选择「自动」或「始终开启」。系统注销、重启或关机保留所选模式。其他电源设置不变。
- **合盖熄屏**：合上盖子后自动关掉屏幕背光，开盖恢复原来的亮度。不会打断远程桌面或正在运行的应用。接着外接显示器时不会动它。可在菜单里关闭。
- **合盖锁屏**：模式开启时，合上盖子会锁定屏幕，接着外接显示器时也一样。每次合盖只锁一次，通过屏幕共享解锁后可以照常使用。
- **只有本应用能切换模式**：后台服务只接受和它一起构建的菜单栏应用，或 root 的切换请求，其他本机程序会被拒绝。
- **体检**：一键检查远程登录、屏幕共享、电池和电源设置是否就绪，并可复制诊断信息用于反馈。
- **低电量保护**：「始终开启」时用电池，电量降到 10% 会自动放行睡眠，不会硬撑到断电。
- **命令行**：`macminimode status`；`macminimode on|off|auto` 会要求输入管理员密码。

## 更新

这个分支默认不自动检查更新，因为发布版来自上游项目，装上会盖掉这里的加固。需要的话可以在菜单里勾选「自动检查更新」。只有经过公证、并且和当前应用由同一团队签名的更新才会提示安装，打开前还会再校验一次；所以没有 Developer ID 证书自己构建的版本不会装上任何更新。要更新这样的版本，请先审查上游改动，合并后重新运行 `scripts/build.sh`。

## 遇到问题

先升级到最新版。如果合盖后还是会睡，点菜单栏图标里的「体检…」，再点「复制诊断信息」，把内容贴到 [Issues](../../issues)。常见原因是远程桌面或清理类软件会定时改电源设置，新版会自动改回去，并在日志里记一笔。

开盖后屏幕如果还是黑的（极少见，比如合盖期间应用被强制结束），按键盘上的亮度增加键（F2）就能恢复；远程连着的话也可以运行 `macminimode screen-on`。

## 卸载

```bash
sudo /Applications/MacMiniMode.app/Contents/Resources/uninstall.sh
```

## 许可

[MIT](LICENSE)
