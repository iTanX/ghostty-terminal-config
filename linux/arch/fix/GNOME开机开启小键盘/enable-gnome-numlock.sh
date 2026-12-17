#!/usr/bin/env bash
set -euo pipefail

SCHEMA="org.gnome.desktop.peripherals.keyboard"

# 检查 gsettings 是否存在
if ! command -v gsettings >/dev/null 2>&1; then
    echo "错误：未找到 gsettings，请确认已安装 GNOME 桌面环境。" >&2
    exit 1
fi

# 设置 NumLock 状态为开启
gsettings set "$SCHEMA" numlock-state true

# 让 GNOME 记住 NumLock 状态
gsettings set "$SCHEMA" remember-numlock-state true

echo "已设置 NumLock 启动时开启，并记住状态。"
echo
echo "当前配置："
echo "  numlock-state          = $(gsettings get "$SCHEMA" numlock-state)"
echo "  remember-numlock-state = $(gsettings get "$SCHEMA" remember-numlock-state)"
echo
echo "建议重启系统后验证。"