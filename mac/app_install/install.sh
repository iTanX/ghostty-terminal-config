#!/bin/bash

set -euo pipefail

BREW="/opt/homebrew/bin/brew"
failed_casks=()

progress() {
    printf '\n==> %s\n' "$1"
}

# 逐个安装并记录失败项，其他应用可以继续安装。
install_casks() {
    local cask
    for cask in "$@"; do
        printf '\n正在安装 %s\n' "$cask"
        if ! "$BREW" install --cask "$cask"; then
            failed_casks+=("$cask")
        fi
    done
}

# 1. 检查运行环境并选择 Thaw 稳定版
progress "1. 检查运行环境"
if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    echo "错误：请在 Apple Silicon Mac 上原生运行本脚本。" >&2
    exit 1
fi
if [ "$(id -u)" -eq 0 ] || [ ! -x "$BREW" ]; then
    echo "错误：请使用普通用户运行，并先完成 00-system-preparation.sh。" >&2
    exit 1
fi

macos_version="$(sw_vers -productVersion)"
macos_major="${macos_version%%.*}"
# 清单中的 Homebrew 图形应用和 LaunchOS 要求 macOS 26 或更新版本。
if [ "$macos_major" -lt 26 ]; then
    echo "错误：完整安装清单要求 macOS 26 或更新版本。" >&2
    exit 1
fi
if [ "$macos_major" -eq 26 ]; then
    thaw_cask="thaw-app/tap/thaw@2"
else
    thaw_cask="thaw"
fi

# 2. 安装辅助工具，保留 Mac Mouse Fix 2 免费版。
progress "2. 安装辅助工具"
install_casks \
    mac-mouse-fix@2 \
    wins \
    jeric-x/tap/syncclipboard \
    "$thaw_cask" \
    monitorcontrol \
    betterdisplay \
    motrix \
    stats \
    input-source-pro \
    snipaste \
    pastenow \
    swift-quit \
    etcher \
    switchhosts \
    homebrew-app \
    localsend \
    orbstack

# 3. 安装办公应用
progress "3. 安装办公应用"
install_casks \
    microsoft-word \
    microsoft-excel \
    microsoft-powerpoint \
    drawio \
    uuremote \
    windows-app \
    moonlight

# 4. 安装 AI 工具
progress "4. 安装 AI 工具"
install_casks \
    chatgpt \
    antigravity \
    deepseek-harness \
    magpie

# 5. 安装未分组的应用
progress "5. 安装未分组的应用"
install_casks \
    qspace-pro \
    google-chrome \
    wechat \
    telegram-desktop \
    qqmusic \
    tencent-lemon \
    ghostty \
    jetbrains-toolbox \
    visual-studio-code \
    dbx \
    typora \
    obsidian \
    launchos

# 6. 汇总安装结果
progress "6. 汇总安装结果"
if [ "${#failed_casks[@]}" -gt 0 ]; then
    printf '以下应用安装失败：\n' >&2
    printf '  %s\n' "${failed_casks[@]}" >&2
    exit 1
fi
echo "清单中的所有应用均已安装。"
