#!/usr/bin/env bash
# 通过 AppManager 安装或更新 WineGUI 官方 AppImage，并安装官方 wine-staging 及配套组件。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

# 1. 检查上游 AppImage 支持的 CPU 架构，以及是否已安装与 wine-staging 冲突的 wine。
if [[ "$(uname -m)" != x86_64 ]]; then
    printf 'WineGUI 未提供当前架构的 AppImage。\n' >&2
    exit 1
fi
if pacman -Q wine >/dev/null 2>&1 && ! pacman -Q wine-staging >/dev/null 2>&1; then
    printf '已安装与 wine-staging 冲突的 wine，请先移除该软件包后重试。\n' >&2
    exit 1
fi

# 2. 安装或更新官方稳定版 AppImage，并确保系统 wine-staging 与 WineGUI 所需宿主依赖已就绪。
install_github_appimage org.melroy.winegui.desktop winegui/WineGUI 'WineGUI-v*-x86_64.AppImage' \
    wine-staging wine-mono wine-gecko winetricks wget zenity cabextract unzip gnutls
