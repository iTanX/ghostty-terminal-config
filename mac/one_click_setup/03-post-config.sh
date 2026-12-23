#!/bin/bash

set -euo pipefail

progress() {
    printf '\n==> %s\n' "$1"
}

# 1. 检查运行环境
progress "1. 检查运行环境"
if [ "$(uname -s)" != "Darwin" ] || [ "$(id -u)" -eq 0 ]; then
    echo "错误：请在 macOS 上以当前登录用户运行本脚本。" >&2
    exit 1
fi

# 2. 设置登录时去除 Caps Lock 切换延迟
progress "2. 设置登录时去除 Caps Lock 切换延迟"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CAPS_LOCK_AGENT_LABEL="local.capslock-no-delay"
CAPS_LOCK_AGENT_PATH="$HOME/Library/LaunchAgents/$CAPS_LOCK_AGENT_LABEL.plist"
LAUNCHD_DOMAIN="gui/$(id -u)"

mkdir -p "$HOME/Library/LaunchAgents"
install -m 0644 "$SCRIPT_DIR/assets/$CAPS_LOCK_AGENT_LABEL.plist" "$CAPS_LOCK_AGENT_PATH"

# 重新加载已注册的任务，使当前会话也运行刚部署的配置。
if launchctl print "$LAUNCHD_DOMAIN/$CAPS_LOCK_AGENT_LABEL" >/dev/null 2>&1; then
    launchctl bootout "$LAUNCHD_DOMAIN/$CAPS_LOCK_AGENT_LABEL"
fi
launchctl bootstrap "$LAUNCHD_DOMAIN" "$CAPS_LOCK_AGENT_PATH"

# 3. 设置 Finder 的 .DS_Store 偏好
progress "3. 设置 Finder 的 .DS_Store 偏好"

# 3.1. 禁止在网络共享生成 .DS_Store
progress "3.1. 禁止在网络共享生成 .DS_Store"
defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true

# 3.2. 设置 USB 存储的 .DS_Store 禁写偏好
progress "3.2. 设置 USB 存储的 .DS_Store 禁写偏好"
# 写入只代表偏好已保存，Finder 是否采用仍需在实际 USB 卷上验证。
defaults write com.apple.desktopservices DSDontWriteUSBStores -bool true

printf '\n后置配置完成。Finder 偏好请注销后重新登录生效。\n'
