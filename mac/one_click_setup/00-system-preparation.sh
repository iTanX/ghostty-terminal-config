#!/bin/bash

set -euo pipefail

progress() {
    printf '\n==> %s\n' "$1"
}

# 1. 检查运行环境
progress "1. 检查运行环境"
if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    echo "错误：请在 Apple Silicon Mac 上原生运行本脚本。" >&2
    exit 1
fi
if [ "$(id -u)" -eq 0 ]; then
    echo "错误：请使用当前管理员账户直接运行本脚本。" >&2
    exit 1
fi

# 2. 验证当前账户的管理员授权
progress "2. 验证当前账户的管理员授权"
sudo -v

# 3. 安装 Xcode Command Line Tools
progress "3. 安装 Xcode Command Line Tools"
if xcode-select --print-path >/dev/null 2>&1 && xcrun --find clang >/dev/null 2>&1; then
    echo "Xcode 命令行工具已可用。"
else
    # 系统安装窗口异步打开，继续之前需要确认安装已经完成。
    xcode-select --install
    read -r -p "请在系统窗口完成安装，完成后按回车继续。" < /dev/tty
    if ! xcrun --find clang >/dev/null 2>&1; then
        echo "错误：Xcode 命令行工具尚不可用，请完成安装后重新运行。" >&2
        exit 1
    fi
fi

# 4. 使用官方安装器安装 Homebrew
progress "4. 使用官方安装器安装 Homebrew"
if [ -x /opt/homebrew/bin/brew ]; then
    echo "Homebrew 已安装。"
else
    # 先确认下载成功，再交给 Homebrew 官方命令使用的 Bash 执行。
    installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    /bin/bash -c "$installer"
fi
/opt/homebrew/bin/brew --version

printf '\n系统准备完成。可以继续运行 01-basic-config.sh。\n'
