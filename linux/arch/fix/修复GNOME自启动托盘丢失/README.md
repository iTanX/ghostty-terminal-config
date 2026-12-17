# 修复 GNOME 自启动托盘丢失

## 作用

解决 GNOME 桌面登录后，部分开机自启动应用早于系统托盘宿主（`org.kde.StatusNotifierWatcher`）就绪而启动，导致托盘图标丢失或未注册的问题。

脚本会完成以下操作：

1. 在 `~/.local/bin/gnome-tray-autostart` 安装等待包装脚本（若文件已存在则直接复用，不会覆盖）。该脚本在启动应用前通过 `busctl` 轮询检查 `IsStatusNotifierHostRegistered` 是否为 `true`，最长等待 30 秒，就绪或超时后用 `exec` 启动原应用；若缺少 `busctl` 则直接启动。
2. 扫描 `${XDG_CONFIG_HOME:-$HOME/.config}/autostart/*.desktop`，为尚未包裹的主段 `[Desktop Entry]` 中的 `Exec=` 添加等待脚本前缀，保留其余字段、注释与参数。
3. 修改前自动将原 `.desktop` 文件备份至 `${XDG_STATE_HOME:-$HOME/.local/state}/gnome-tray-autostart.XXXXXXXX`。

## 使用方法

以 GNOME 桌面普通用户进入本目录运行（不要使用 `sudo`）：

```bash
bash fix-gnome-tray-autostart.sh
```

脚本可重复执行：已经配置过的自启动项会被跳过；后续新增自启动应用后再次运行即可为其补上托盘就绪等待。完成后注销并重新登录（或重启）验证。

## 撤销

如需还原某个或全部自启动项，可从脚本运行时输出的备份目录（`~/.local/state/gnome-tray-autostart.*`）将原 `.desktop` 文件复制回 `~/.config/autostart/`，并在确认不再需要后删除 `~/.local/bin/gnome-tray-autostart`。
