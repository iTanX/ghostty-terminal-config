#!/usr/bin/env bash
# 通过 Gear Lever 安装或更新 WineGUI 官方 AppImage。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

# 1. 检查上游 AppImage 支持的 CPU 架构。
if [[ "$(uname -m)" != x86_64 ]]; then
    printf 'WineGUI 未提供当前架构的 AppImage。\n' >&2
    exit 1
fi

# 2. 集成官方稳定版 AppImage，并配置 Gear Lever 更新源。
install_github_appimage WineGUI winegui/WineGUI 'WineGUI-v*-x86_64.AppImage'
