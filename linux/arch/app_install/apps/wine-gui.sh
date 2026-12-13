#!/usr/bin/env bash
# 通过 AppManager 安装或更新 WineGUI 官方 AppImage，并预装 Kron4ek 最新稳定版 Wine Staging runner。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

# 解析 Kron4ek/Wine-Builds 最新正式版（排除 rc/proton）的 wine-staging-amd64.tar.xz，绕过 GitHub API 限流。
resolve_kron4ek_staging_asset() {
    /usr/bin/python3 -I - <<'PY'
from urllib.request import Request, urlopen
import re
import sys

repo = "Kron4ek/Wine-Builds"
base = f"https://github.com/{repo}/releases"
prefix = base + "/download/"

def open_github(url):
    return urlopen(Request(url, headers={"User-Agent": "arch-app-install"}), timeout=30)

with open_github(base) as response:
    releases_html = response.read().decode("utf-8", "ignore")

# 只匹配纯数字版本号（如 11.23），避免命中 12.0-rc2、proton-11.0-3 等非 Staging 分类版本。
tags = []
for tag in re.findall(rf'/{re.escape(repo)}/releases/tag/([0-9]+(?:\.[0-9]+)+)"', releases_html):
    if tag not in tags:
        tags.append(tag)

for tag in tags[:5]:
    with open_github(f"{base}/expanded_assets/{tag}") as response:
        rows = response.read().decode("utf-8", "ignore").split("</li>")
    target = f"wine-{tag}-staging-amd64.tar.xz"
    for row in rows:
        match = re.search(rf'href="(/[^"]+/{re.escape(target)})"', row)
        if not match:
            continue
        url = "https://github.com" + match.group(1)
        digest_match = re.search(r'value="(sha256:[0-9a-f]{64})"', row)
        digest = digest_match.group(1) if digest_match else ""
        if url.startswith(prefix) and digest:
            print(tag, target, url, digest.removeprefix("sha256:"), sep="\t")
            sys.exit(0)

sys.exit("未在 Kron4ek/Wine-Builds 中找到可用的最新稳定版 wine-staging-amd64.tar.xz。")
PY
}

# 按 WineGUI 的目录与命名规范安装 Wine Staging runner，使 WineGUI 将其识别为已下载的内置 runner。
install_wine_staging_runner() (
    local installed="$1" runners_dir asset tag asset_name url digest runner_name target_dir
    local temp_dir archive staging_dir extracted_dir
    local -a top_entries

    # 1. 对齐 WineGUI 运行时的 Glib::get_user_data_dir()/winegui/runners 路径。
    if [[ -d "$installed.home" ]]; then
        runners_dir="$installed.home/.local/share/winegui/runners"
    else
        runners_dir="${XDG_DATA_HOME:-${HOME}/.local/share}/winegui/runners"
    fi

    # 2. 解析最新稳定版 wine-staging，已存在同版本时跳过重复下载。
    asset="$(resolve_kron4ek_staging_asset)"
    IFS=$'\t' read -r tag asset_name url digest <<< "$asset"
    runner_name="${asset_name%.tar.xz}"
    target_dir="$runners_dir/$runner_name"
    if [[ -d "$target_dir" && ( -f "$target_dir/bin/wine" || -f "$target_dir/bin/wine64" ) ]]; then
        printf 'Wine %s Staging runner 已安装：%s\n' "$tag" "$target_dir"
        return 0
    fi

    # 3. 下载并校验 SHA-256，解压到同文件系统隐藏目录后原子移入，完全匹配 WineGUI 的安装结构。
    mkdir -p -- "$APPMANAGER_CACHE_DIR" "$runners_dir"
    temp_dir="$(mktemp -d -- "$APPMANAGER_CACHE_DIR/runner.XXXXXXXX")"
    staging_dir="$(mktemp -d -- "$runners_dir/.staging-install.XXXXXXXX")"
    trap 'rm -rf -- "$temp_dir" "$staging_dir"' EXIT

    archive="$temp_dir/$asset_name"
    download_verified_appimage "$url" "$archive" "$digest"
    printf '正在解压 %s……\n' "$asset_name"
    tar -xf "$archive" -C "$staging_dir" --no-same-owner

    shopt -s nullglob
    top_entries=("$staging_dir"/*)
    if ((${#top_entries[@]} != 1)) || [[ ! -d "${top_entries[0]}" ]]; then
        printf 'Wine runner 压缩包目录结构异常：%s\n' "$asset_name" >&2
        return 1
    fi
    extracted_dir="${top_entries[0]}"
    if [[ ! -f "$extracted_dir/bin/wine" && ! -f "$extracted_dir/bin/wine64" ]]; then
        printf '解压后的 Wine runner 缺少可执行文件：%s\n' "$extracted_dir" >&2
        return 1
    fi
    if [[ -e "$target_dir" ]]; then
        printf '目标 runner 目录已存在但结构不完整，请手动清理后重试：%s\n' "$target_dir" >&2
        return 1
    fi
    mv -- "$extracted_dir" "$target_dir"
    printf '已安装 Wine %s Staging runner：%s\n' "$tag" "$target_dir"
)

main() {
    local installed pkg
    local -a runtime_deps=()

    # 1. 检查上游 AppImage 支持的 CPU 架构。
    if [[ "$(uname -m)" != x86_64 ]]; then
        printf 'WineGUI 未提供当前架构的 AppImage。\n' >&2
        exit 1
    fi

    # 2. 安装或更新官方稳定版 AppImage。
    install_github_appimage org.melroy.winegui.desktop winegui/WineGUI 'WineGUI-v*-x86_64.AppImage' xz

    # 3. 预装最新稳定版 Kron4ek Wine Staging runner，避免 WineGUI 内因 GitHub API 限流无法下载。
    installed="$(appmanager_installed_path org.melroy.winegui.desktop)"
    if [[ -z "$installed" ]]; then
        printf '未找到 AppManager 登记的 WineGUI 安装路径。\n' >&2
        return 1
    fi
    install_wine_staging_runner "$installed"

    # 4. 安装 Wine 常用运行依赖与 WineGUI 内部调用的宿主工具（wget 用于下载 runner 与 winetricks）。
    for pkg in wget winetricks wine-mono wine-gecko gnutls; do
        pacman -Q "$pkg" >/dev/null 2>&1 || runtime_deps+=("$pkg")
    done
    if (("${#runtime_deps[@]}")); then
        sudo pacman -S --needed --noconfirm "${runtime_deps[@]}"
    fi
}

main "$@"
