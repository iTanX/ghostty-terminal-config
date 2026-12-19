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

# 2. 去除 Caps Lock 切换延迟
progress "2. 去除 Caps Lock 切换延迟"
# HID 覆盖值在重启后会重置。
hidutil property --set '{"CapsLockDelayOverride":0}'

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
printf '重启后需要重新应用 Caps Lock 延迟设置。\n'
