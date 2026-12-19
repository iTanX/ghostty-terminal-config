#!/bin/bash

set -euo pipefail

progress() {
    printf '\n==> %s\n' "$1"
}

# 只追加尚未写入的 Shell 配置，并处理文件末尾没有换行的情况。
append_zshrc() {
    local comment="$1" line="$2" target="$HOME/.zshrc"
    if grep -Fxq "$line" "$target" 2>/dev/null; then
        return
    fi
    if [ -s "$target" ]; then
        if [ -n "$(tail -c 1 "$target")" ]; then
            printf '\n' >> "$target"
        fi
        printf '\n' >> "$target"
    fi
    printf '%s\n%s\n' "$comment" "$line" >> "$target"
}

# 备份已有文件或软链接，备份目录独立生成以免覆盖上一次备份。
backup_existing() {
    local target="$1" backup_root="$2" backup_dir
    if [ ! -e "$target" ] && [ ! -L "$target" ]; then
        return
    fi
    mkdir -p "$backup_root"
    backup_dir="$(mktemp -d "$backup_root/$(date +%Y%m%d_%H%M%S)_XXXXXX")"
    cp -a "$target" "$backup_dir/"
    printf '已备份 %s 到 %s\n' "$target" "$backup_dir"
}

# 在目标目录准备完整文件，再替换配置本身，避免沿软链接改写原文件。
deploy_config() {
    local source="$1" target="$2" backup_root="$3" staged
    if [ -d "$target" ] && [ ! -L "$target" ]; then
        echo "错误：$target 是目录，无法部署配置。" >&2
        return 1
    fi
    if [ -f "$target" ] && cmp -s "$source" "$target"; then
        printf '配置已是最新：%s\n' "$target"
        return
    fi
    mkdir -p "$(dirname "$target")"
    backup_existing "$target" "$backup_root"
    staged="$(mktemp "$target.XXXXXX")"
    if ! cp "$source" "$staged" || ! mv -fh "$staged" "$target"; then
        rm -f "$staged"
        return 1
    fi
    printf '已部署 %s\n' "$target"
}

# 共享文件可以在重装后再同步，链接目标路径在安装时固定。
link_shared_instructions() {
    local source="$HOME/.agents/AGENTS.md" target="$1"
    if [ -d "$target" ] && [ ! -L "$target" ]; then
        echo "错误：$target 是目录，无法建立链接。" >&2
        return 1
    fi
    if [ ! -L "$target" ] || [ "$(readlink "$target")" != "$source" ]; then
        mkdir -p "$(dirname "$target")"
        backup_existing "$target" "$HOME/.config-backup"
        ln -sfh "$source" "$target"
    fi
    printf '%s -> %s\n' "$target" "$source"
}

# 1. 检查运行环境
progress "1. 检查运行环境"
if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
    echo "错误：请在 Apple Silicon Mac 上原生运行本脚本。" >&2
    exit 1
fi
if [ "$(id -u)" -eq 0 ] || [ ! -x /opt/homebrew/bin/brew ]; then
    echo "错误：请使用普通用户运行，并先完成 00-system-preparation.sh。" >&2
    exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MISE_CONFIG_SOURCE="$SCRIPT_DIR/assets/mise.toml"
MISE_CONFIG_TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/mise/config.toml"
MAVEN_SETTINGS_SOURCE="$SCRIPT_DIR/assets/settings.xml"
MAVEN_SETTINGS_TARGET="$HOME/.m2/settings.xml"
for source in "$MISE_CONFIG_SOURCE" "$MAVEN_SETTINGS_SOURCE"; do
    if [ ! -f "$source" ]; then
        echo "错误：未找到配置文件：$source" >&2
        exit 1
    fi
done
export PATH="/opt/homebrew/bin:$PATH"

# 2. 安装 mise
progress "2. 安装 mise"
brew install mise

# 3. 安装开发工具
progress "3. 安装开发工具"

# 3.1. 准备安装 mise 管理的工具
progress "3.1. 准备安装 mise 管理的工具"

# 3.1.1. 部署 mise 工具清单
progress "3.1.1. 部署 mise 工具清单"
deploy_config "$MISE_CONFIG_SOURCE" "$MISE_CONFIG_TARGET" "$HOME/.config-backup"

# 3.1.2. 安装 Python、uv、Node.js、Temurin 和 Maven
progress "3.1.2. 安装 Python 3.14、uv、Node.js 24、Temurin JDK 25 和 Maven 3.9"
mise --cd "$HOME" --yes install

# 3.1.3. 配置 Zsh 加载 mise
progress "3.1.3. 配置 Zsh 加载 mise"
# 初始化命令由新开的 Zsh 执行。
# shellcheck disable=SC2016
append_zshrc '# 初始化 mise 开发工具环境' 'eval "$(mise activate zsh)"'

# 3.2. 配置 npm 缓存和全局包路径
progress "3.2. 配置 npm 缓存和全局包路径"
mkdir -p "$HOME/.npm/bin" "$HOME/.npm/cache"
mise --cd "$HOME" exec -- npm --cache "$HOME/.npm/cache" config set cache "$HOME/.npm/cache"
mise --cd "$HOME" exec -- npm config set prefix "$HOME/.npm"
# 让 Zsh 使用启动时的 HOME 和 PATH。
# shellcheck disable=SC2016
append_zshrc '# 加载 npm 全局命令' 'export PATH="$HOME/.npm/bin:$PATH"'

# 3.3. 部署 Maven 配置
progress "3.3. 部署 Maven settings.xml"
deploy_config "$MAVEN_SETTINGS_SOURCE" "$MAVEN_SETTINGS_TARGET" "$HOME/.m2/settings-backup"

# 3.4. 启用 mise 工具自动更新
progress "3.4. 启用 mise 工具自动更新"
mise --cd "$HOME" --yes bootstrap services apply

# 4. 安装 AI 工具
progress "4. 安装 AI 工具"

# 4.1. 准备安装 Claude Code
progress "4.1. 准备安装 Claude Code"

# 4.1.1. 安装 Claude Code
progress "4.1.1. 通过 Homebrew 安装 Claude Code"
brew install --cask claude-code@latest

# 4.1.2. 配置 Claude Code 共享指令
progress "4.1.2. 配置 Claude Code 共享指令"
link_shared_instructions "$HOME/.claude/CLAUDE.md"

# 4.2. 准备安装 Codex
progress "4.2. 准备安装 Codex"

# 4.2.1. 安装 Codex
progress "4.2.1. 通过 Homebrew 安装 Codex"
brew install --cask codex

# 4.2.2. 配置 Codex 共享指令
progress "4.2.2. 配置 Codex 共享指令"
link_shared_instructions "$HOME/.codex/AGENTS.md"

if [ ! -f "$HOME/.agents/AGENTS.md" ]; then
    printf '同步 %s 后，Claude Code 和 Codex 即可读取共享指令。\n' "$HOME/.agents/AGENTS.md"
fi
printf '\n开发环境配置完成。请重新打开终端，使 Zsh 配置生效。\n'
