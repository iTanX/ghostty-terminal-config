#!/usr/bin/env bash
# 通过 AppManager 安装或更新 Notepad-- 官方 AppImage，并修复上游空图标与默认名称。
set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/github-appimage.sh"

# 上游 AppImage 内 .DirIcon 指向 0 字节的 default.png，且 default.desktop 写死 Name=ndd；
# 从包内提取真正的 ndd.svg 图标，同时修复桌面入口与 AppManager 元数据（含界面名称和图标）。
fix_notepad_desktop_metadata() (
    local installed="$1"
    local data_dir="${XDG_DATA_HOME:-${HOME}/.local/share}"
    local icons_dir="${data_dir}/icons"
    local apps_dir="${data_dir}/applications"
    local desktop_icon="${icons_dir}/notepad--.svg"
    local manager_icon="${icons_dir}/ndd.svg"
    local broken_icon="${icons_dir}/ndd.png"
    local offset temp_dir extracted_svg

    # 1. 从 AppImage 提取真正的 SVG 图标：
    #    - notepad--.svg 供桌面入口和 custom_icon_name 持久化使用，升级时不会被 AppManager 清理；
    #    - ndd.svg 供 AppManager 自身的 icon_path 在界面列表中显示。
    temp_dir="$(mktemp -d -- "$APPMANAGER_CACHE_DIR/ndd-icon.XXXXXXXX")"
    trap 'rm -rf -- "$temp_dir"' EXIT
    if [[ -d "$installed" && -s "$installed/ndd.svg" ]]; then
        extracted_svg="$installed/ndd.svg"
    elif [[ -f "$installed" ]]; then
        offset="$("$installed" --appimage-offset)"
        unsquashfs -no-xattrs -o "$offset" -d "$temp_dir/extract" "$installed" ndd.svg >/dev/null
        extracted_svg="$temp_dir/extract/ndd.svg"
    else
        printf '未找到已安装的 Notepad-- 文件：%s\n' "$installed" >&2
        return 1
    fi
    if [[ ! -s "$extracted_svg" ]]; then
        printf '未能从 Notepad-- AppImage 提取有效的 ndd.svg 图标。\n' >&2
        return 1
    fi
    mkdir -p -- "$icons_dir"
    install -m 0644 -- "$extracted_svg" "$desktop_icon"
    install -m 0644 -- "$extracted_svg" "$manager_icon"
    # 清理上游导出的 0 字节损坏图标。
    if [[ -f "$broken_icon" && ! -s "$broken_icon" ]]; then
        rm -f -- "$broken_icon"
    fi

    # 2. 更新 installations.json、custom.json 及桌面入口文件；元数据变更时先删后建桌面文件以刷新 GNOME 缓存。
    /usr/bin/python3 -I - "$data_dir" "$manager_icon" <<'PY'
from pathlib import Path
from stat import S_IMODE
from tempfile import NamedTemporaryFile
import json
import os
import sys
import time

data_dir = Path(sys.argv[1])
manager_icon = str(Path(sys.argv[2]).resolve())
store_dir = data_dir / "app-manager"
registry_path = store_dir / "installations.json"
custom_path = store_dir / "custom.json"

overrides = {
    "custom_name": "Notepad--",
    "custom_icon_name": "notepad--",
    "custom_categories": "Utility;TextEditor;",
    "custom_startup_wm_class": "Ndd",
}
desktop_updates = {
    "Name": "Notepad--",
    "Icon": "notepad--",
    "Categories": "Utility;TextEditor;",
    "StartupWMClass": "Ndd",
}

def write_text_atomic(path: Path, content: str, default_mode: int = 0o644) -> None:
    target = path.resolve()
    try:
        mode = S_IMODE(target.stat().st_mode)
    except FileNotFoundError:
        mode = default_mode
    target.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(mode="w", encoding="utf-8", newline="", dir=target.parent, delete=False) as handle:
        temp_path = Path(handle.name)
        try:
            handle.write(content)
            handle.flush()
            os.fchmod(handle.fileno(), mode)
            temp_path.replace(target)
        finally:
            temp_path.unlink(missing_ok=True)

registry_data = json.loads(registry_path.read_text(encoding="utf-8"))
records = registry_data.get("installations", [])
matches = [r for r in records if Path(r.get("desktop_file", "")).name == "default.desktop"]
if len(matches) != 1:
    sys.exit("无法唯一匹配 Notepad-- 的 AppManager 安装记录（default.desktop）。")
record = matches[0]
desktop_path = Path(record["desktop_file"])
key_name = (record.get("original_name") or record.get("name") or "").strip()
if not key_name:
    sys.exit("Notepad-- 安装记录缺少名称字段。")

# 2.1 同步更新 installations.json：AppManager 界面列表读取 name 与 icon_path，original_name 保持原始值作索引键。
registry_changed = False
desired_record = {
    "original_name": key_name,
    "name": "Notepad--",
    "icon_path": manager_icon,
    **overrides,
}
for k, v in desired_record.items():
    if record.get(k) != v:
        record[k] = v
        registry_changed = True
if registry_changed:
    write_text_atomic(registry_path, json.dumps(registry_data, ensure_ascii=False, indent=2) + "\n")

# 2.2 更新 custom.json，确保通过 AppManager 升级后自动保留名称、图标与分类。
custom_data = json.loads(custom_path.read_text(encoding="utf-8")) if custom_path.exists() else {}
entries = custom_data.get("entries")
if not isinstance(entries, list):
    entries = []
    custom_data["entries"] = entries
entry = next((item for item in entries
              if isinstance(item, dict) and item.get("name", "").lower() == key_name.lower()), None)
if entry is None:
    entry = {"name": key_name}
    entries.append(entry)
custom_changed = False
for k, v in overrides.items():
    if entry.get(k) != v:
        entry[k] = v
        custom_changed = True
if custom_changed:
    write_text_atomic(custom_path, json.dumps(custom_data, ensure_ascii=False, indent=2) + "\n")

# 2.3 仅更新 [Desktop Entry] 段中的 Name、Icon、Categories，保留 [Desktop Action Uninstall] 等其他段。
if not desktop_path.is_file():
    sys.exit(f"未找到桌面入口文件：{desktop_path}")
original = desktop_path.read_text(encoding="utf-8")
mode = S_IMODE(desktop_path.stat().st_mode)
eol = "\r\n" if "\r\n" in original else "\n"
out = []
in_entry = False
seen = set()

def flush_missing():
    for k, v in desktop_updates.items():
        if k not in seen:
            out.append(f"{k}={v}{eol}")
            seen.add(k)

for line in original.splitlines(keepends=True):
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        if in_entry:
            flush_missing()
            in_entry = False
        if stripped == "[Desktop Entry]":
            in_entry = True
        out.append(line)
        continue
    if in_entry and "=" in line and not line.lstrip().startswith("#"):
        key = line.split("=", 1)[0].strip()
        if key in desktop_updates:
            if key not in seen:
                out.append(f"{key}={desktop_updates[key]}{eol}")
                seen.add(key)
            continue
    out.append(line)
if in_entry:
    flush_missing()

updated = "".join(out)
desktop_changed = (updated != original)
if desktop_changed or registry_changed:
    # 先移除再重新写入桌面入口，促使 GNOME Shell 销毁旧 AppIcon 缓存并按新名称与图标重建。
    desktop_path.unlink(missing_ok=True)
    time.sleep(1.0)
    write_text_atomic(desktop_path, updated, default_mode=mode)
PY

    update-desktop-database "$apps_dir" >/dev/null 2>&1 || true
    printf '已修复 Notepad-- 桌面入口及 AppManager 名称与图标。\n'
)

main() {
    local installed

    # 1. 检查上游 AppImage 支持的 CPU 架构。
    if [[ "$(uname -m)" != x86_64 ]]; then
        printf 'Notepad-- 未提供当前架构的 AppImage。\n' >&2
        return 1
    fi

    # 2. 安装或更新官方稳定版 AppImage（上游包内桌面入口文件名为 default.desktop）。
    install_github_appimage default.desktop cxasm/notepad-- 'ndd-*-x86_64.AppImage'

    # 3. 修复上游打包的空图标与名称。
    installed="$(appmanager_installed_path default.desktop)"
    if [[ -z "$installed" ]]; then
        printf '未找到 AppManager 登记的 Notepad-- 安装路径。\n' >&2
        return 1
    fi
    fix_notepad_desktop_metadata "$installed"
}

main "$@"
