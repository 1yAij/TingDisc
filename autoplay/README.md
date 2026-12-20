# 插盘自动播放 · Optional autoplay

手动听 CD 只需主应用。以下步骤为单个 macOS 用户添加 LaunchAgent，在登录或挂载卷时检查 `cddafs`。有多张音乐 CD 时会跳过。无需管理员权限。

### 首次安装

1. 把构建好的 `听碟.app` 放到 `~/Applications/`，打开一次并确认能播放。退出应用。
2. 连接光驱，在系统设置的「CD 与 DVD」里记下原来的插入音乐 CD 动作，再选「忽略」，避免多个播放器同时启动。脚本不会改写系统偏好。
3. 使用路径不含空格、长期保留的 Python 3 解释器，在仓库根目录执行以下命令。若已有配置、旧服务或同名文件，安装程序会停止，请保留原有文件。

```sh
python3 -I autoplay/setup.py && \
  launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/local.audio-cd.autoplay.plist"
```

服务加载时，已挂载的单张音乐 CD 也可能开始播放。可在应用右下角选择用听碟播放、用网易云音乐播放或不自动播放。更换 Python 安装路径后需重新配置服务。

```sh
~/.local/bin/auto_play_cd.py status
~/.local/bin/auto_play_cd.py eject
```

退盘会检查占用。若网易云音乐持有音轨，会请求其正常退出。多个光驱并存或仍有占用时，请用访达确认目标后退盘。事件日志和插盘状态在 `~/Library/Application Support/CD-Autoplay/`。

### 可选的 Apple「音乐」退出请求

默认关闭。仅在已经设置「忽略」后 Apple「音乐」仍自行打开时考虑启用。检测新盘前 8 秒到检测后约 2 秒内启动的「音乐」可能收到正常退出请求，包括你手动打开的窗口。该功能不会强制关闭进程。切换到不自动播放也不会单独关闭这项保护。

```sh
swiftc MusicOnInsert.swift -o "$HOME/Library/Application Support/CD-Autoplay/music-on-insert"
```

在上面目录的 `config.json` 中将 `"quietMusic": false` 改成 `"quietMusic": true`，保留 `player` 字段。改回 `false` 即可关闭。

### 移除本页安装的服务

```sh
launchctl bootout "gui/$(id -u)/local.audio-cd.autoplay"
```

确认服务已卸载后，在访达中用 ⇧⌘G 定位下列路径。仅将本次安装创建的文件移到废纸篓，再恢复原先的 CD 插入动作。

- `~/Library/LaunchAgents/local.audio-cd.autoplay.plist`
- `~/.local/bin/auto_play_cd.py`
- `~/Library/Application Support/CD-Autoplay/`，先检查是否含有需要保留的内容。

### English

After testing the app in `~/Applications`, quit it and choose **Ignore** for music CDs in macOS Settings. Run the first command block above from the repo root using a stable Python 3 installation. This creates a user LaunchAgent that scans for a single audio CD on login and mount. A mounted disc may start playing immediately. Existing installations are left intact. No system preferences are written. The optional Apple Music quit helper is disabled by default. To remove the agent, run the `bootout` command above, move only the three items created during setup to the Trash and restore your original CD insertion setting.
