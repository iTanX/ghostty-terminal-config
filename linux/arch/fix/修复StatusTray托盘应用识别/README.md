# 修复 Status Tray 托盘应用识别

## 作用

为 GNOME Shell 扩展 Status Tray（`status-tray@keithvassallo.com`）安装进程可执行文件 `appId` 兜底补丁，并配置扩展更新后自动重打补丁。

部分应用通过 SNI（StatusNotifierItem）上报的 `Id`、`Title` 或 `ToolTip` 缺失、为临时 D-Bus 唯一名（`:...`）、使用通用名 `chrome_status_icon_*`，或包含带换行的动态状态文本（例如 SyncClipboard），导致 Status Tray 无法生成稳定应用 ID，从而无法正确保存图标覆写、隐藏规则或显示名称。

本脚本会完成以下操作：

1. 将补丁写入 `${XDG_DATA_HOME:-$HOME/.local/share}/status-tray-patch/process-fallback-appid.patch`：过滤不可用的 SNI 标识，并在 SNI 属性无法提供稳定 ID 时通过 D-Bus 连接所属进程 PID 依次回退识别 Flatpak 应用 ID、`APPIMAGE` 环境变量路径或 `/proc/<pid>/exe` 路径。
2. 安装可重复执行的补丁应用脚本 `~/.local/bin/status-tray-apply-patch`（支持 `--dry-run` 预检，上游版本不兼容时保持原文件不变并尝试通过 `notify-send` 提示）。
3. 创建并启用 systemd 用户路径监控 `~/.config/systemd/user/status-tray-patch.path` 与 `status-tray-patch.service`，当 Extension Manager 下载新版扩展到 `extension-updates` 目录时自动重打补丁。
4. 立即对当前已安装的扩展目录（及待安装更新目录）应用补丁；若检测到旧版补丁会先干净还原再升级。

## 使用方法

前置条件：

- 以 GNOME 桌面普通用户运行（不要使用 `sudo`）。
- 系统已安装 `patch` 和 `systemctl`。
- 已在用户目录安装 Status Tray 扩展（`~/.local/share/gnome-shell/extensions/status-tray@keithvassallo.com`）。

进入本目录执行：

```bash
bash fix-status-tray-app-identification.sh
```

执行完成后，**注销并重新登录 GNOME 桌面**使托盘主进程加载补丁（扩展设置窗口下次打开即可生效）。

## 撤销

停用自动重打补丁监控并清理生成的补丁文件与脚本，然后在 Extension Manager 中重装或还原 Status Tray 扩展：

```bash
systemctl --user disable --now status-tray-patch.path
rm -f -- \
    "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/status-tray-patch.path" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/status-tray-patch.service" \
    "$HOME/.local/bin/status-tray-apply-patch" \
    "${XDG_DATA_HOME:-$HOME/.local/share}/status-tray-patch/process-fallback-appid.patch"
systemctl --user daemon-reload
```
