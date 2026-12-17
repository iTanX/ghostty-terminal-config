#!/usr/bin/env bash
# 从 deb-transfer 仓库安装或更新 Typora，并关闭桌面入口的 StartupNotify 以避免 GNOME Wayland 启动转圈。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/deb-transfer.sh"

# 通过用户级桌面入口覆盖系统入口，将 [Desktop Entry] 段的 StartupNotify 改为 false，
# 避免 Electron 在 GNOME Wayland 下未完成启动通知握手导致鼠标长时间转圈，
# 同时防止后续 pacman 升级软件包时还原修改。
disable_typora_startup_notify() (
    local apps_dir="${XDG_DATA_HOME:-${HOME}/.local/share}/applications"
    local src_desktop=/usr/share/applications/typora.desktop
    local dst_desktop temp_desktop

    # 1. 定位软件包安装的系统级桌面入口文件。
    if [[ ! -f "$src_desktop" ]]; then
        printf '未找到 Typora 的系统桌面入口文件。\n' >&2
        return 1
    fi

    dst_desktop="${apps_dir}/$(basename -- "$src_desktop")"
    mkdir -p -- "$apps_dir"

    # 2. 仅替换或补齐 [Desktop Entry] 段的 StartupNotify 字段，保留其余段与字段。
    temp_desktop="$(mktemp -- "${apps_dir}/.typora-desktop.XXXXXXXX")"
    trap 'rm -f -- "$temp_desktop"' EXIT
    awk '
        function flush_startup_notify() {
            if (!startup_notify_written) {
                print "StartupNotify=false"
                startup_notify_written = 1
            }
        }
        /^[[:space:]]*\[.*\][[:space:]]*$/ {
            if (in_entry) {
                flush_startup_notify()
            }
            section = $0
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", section)
            in_entry = (section == "[Desktop Entry]")
            print
            next
        }
        in_entry && /^[[:space:]]*StartupNotify[[:space:]]*=/ {
            flush_startup_notify()
            next
        }
        { print }
        END {
            if (in_entry) {
                flush_startup_notify()
            }
        }
    ' "$src_desktop" > "$temp_desktop"

    # 3. 仅在内容有变化时原子替换目标文件，并刷新用户级桌面入口缓存。
    if [[ ! -f "$dst_desktop" ]] || ! cmp -s -- "$temp_desktop" "$dst_desktop"; then
        chmod 0644 -- "$temp_desktop"
        mv -f -- "$temp_desktop" "$dst_desktop"
        update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
    fi
)

main() {
    install_deb_transfer_package deb-transfer-typora typora
    disable_typora_startup_notify

    # 安装完成后提示许可证要求。
    printf 'Typora 安装完成；完整功能需购买许可证。\n'
}

main "$@"
