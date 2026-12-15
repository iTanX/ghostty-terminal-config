# 供 AppImage 安装脚本复用：准备 AppManager 并设置默认安装目录。

source "$(dirname -- "${BASH_SOURCE[0]}")/github-release.sh"

APPMANAGER_APPS_DIR="${HOME}/.appimages"
APPMANAGER_CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/appmanager-install"

appmanager_installed_path() {
    /usr/bin/python3 -I - "${XDG_DATA_HOME:-${HOME}/.local/share}" "$1" "${2:-}" <<'PY'
from pathlib import Path
import json
import os
import sys

# 用官方菜单入口名定位 AppManager 已登记的安装。
data_dir, desktop_id, digest = sys.argv[1:]
registry = Path(data_dir) / "app-manager" / "installations.json"
if not registry.exists():
    sys.exit(0)
records = json.loads(registry.read_text(encoding="utf-8")).get("installations", [])
matches = [record for record in records
           if Path(record.get("desktop_file", "")).name == desktop_id]
if len(matches) > 1:
    sys.exit(f"找到多个 AppManager 安装记录：{desktop_id}")
if matches:
    record = matches[0]
    path = Path(record.get("installed_path", ""))
    if path.is_absolute() and path.exists() and (not digest or record.get("source_checksum") == digest):
        print(path)
PY
}

# 更新 AppManager AppImage 使用的 GLib keyfile 设置，保留其他分组、键和注释。
configure_appmanager_settings() {
    local keyfile="${XDG_CONFIG_HOME:-${HOME}/.config}/glib-2.0/settings/keyfile"

    /usr/bin/python3 -I - "$keyfile" "$APPMANAGER_APPS_DIR" <<'PY'
from pathlib import Path
from stat import S_IMODE
from tempfile import NamedTemporaryFile
import json
import os
import re
import sys

path = Path(sys.argv[1])
apps_dir = sys.argv[2]
section = "com/github/AppManager"
# 按 GLib GVariant 字符串格式编码目录路径。
if any(ch in apps_dir for ch in ("'", "\\")) or any(ord(ch) < 32 for ch in apps_dir):
    dir_value = json.dumps(apps_dir, ensure_ascii=False)
else:
    dir_value = f"'{apps_dir}'"
updates = {
    "applications-dir": dir_value,
}

try:
    with path.open(encoding="utf-8", newline="") as handle:
        original = handle.read()
        mode = S_IMODE(os.fstat(handle.fileno()).st_mode)
except FileNotFoundError:
    original = ""
    mode = 0o600

eol = "\r\n" if "\r\n" in original else "\n"
lines = original.splitlines(keepends=True)
out = []
in_target = False
found_section = False
seen = set()

def flush_missing():
    # 将尚未写入的默认项插在目标段末尾空行之前，避免破坏段间分隔。
    trailing_blanks = []
    while out and out[-1].strip() == "":
        trailing_blanks.append(out.pop())
    if out and not out[-1].endswith(("\r", "\n")):
        out[-1] += eol
    for key, value in updates.items():
        if key not in seen:
            out.append(f"{key}={value}{eol}")
            seen.add(key)
    out.extend(reversed(trailing_blanks))

for line in lines:
    header = re.match(r"^\s*\[([^\]]+)\]\s*$", line)
    if header:
        if in_target:
            flush_missing()
            in_target = False
        if header.group(1) == section:
            in_target = True
            found_section = True
        out.append(line)
        continue
    if in_target and not line.lstrip().startswith("#"):
        match = re.match(r"^([A-Za-z0-9_-]+)[ \t]*=", line)
        if match and match.group(1) in updates:
            key = match.group(1)
            if key not in seen:
                out.append(f"{key}={updates[key]}{eol}")
                seen.add(key)
            continue
    out.append(line)

if in_target:
    flush_missing()
elif not found_section:
    if out:
        if not out[-1].endswith(("\r", "\n")):
            out[-1] += eol
        if out[-1].strip() != "":
            out.append(eol)
    out.append(f"[{section}]{eol}")
    for key, value in updates.items():
        out.append(f"{key}={value}{eol}")

updated = "".join(out)
if updated != original:
    target = path.resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(mode="w", encoding="utf-8", newline="", dir=target.parent, delete=False) as handle:
        temp_path = Path(handle.name)
        try:
            handle.write(updated)
            handle.flush()
            os.fchmod(handle.fileno(), mode)
            temp_path.replace(target)
        finally:
            temp_path.unlink(missing_ok=True)
PY
}

install_appmanager() (
    local arch asset url digest temp_dir archive installed="$1"

    # 复用已登记的安装包来迁移 AppManager，自身首次安装时下载官方包。
    temp_dir="$(mktemp -d -- "$APPMANAGER_CACHE_DIR/bootstrap.XXXXXXXX")"
    trap 'rm -rf -- "$temp_dir"' EXIT
    if [[ -n "$installed" ]]; then
        archive="$temp_dir/AppManager.AppImage"
        cp -- "$installed" "$archive"
    else
        arch="$(uname -m)"
        asset="$(github_appimage_asset kem-a/AppManager "AppManager-*-anylinux-${arch}.AppImage")"
        IFS=$'\t' read -r url digest _ <<< "$asset"
        archive="$temp_dir/${url##*/}"
        download_verified_appimage "$url" "$archive" "$digest"
    fi
    chmod u+x -- "$archive"
    # AppManager 官方 AppImage 能直接用自身的安装命令登记到应用菜单。
    "$archive" install "$archive"
)

# 将已安装的 AppManager 路径写入调用方的变量。
# shellcheck disable=SC2034
prepare_appmanager() {
    local -n command_path="$1"
    shift
    local pkg archive_path appmanager_lock_fd
    local -a dependencies=()

    # 1. 检查运行环境，并安装缺少的系统依赖。
    if [[ "$EUID" -eq 0 || "$(uname -s)" != Linux ]]; then
        printf '请在 Arch Linux 上以普通用户运行。\n' >&2
        return 1
    fi
    for pkg in curl python fuse2 squashfs-tools desktop-file-utils "$@"; do
        pacman -Q "$pkg" >/dev/null 2>&1 || dependencies+=("$pkg")
    done
    if (("${#dependencies[@]}")); then
        sudo pacman -S --needed --noconfirm "${dependencies[@]}"
    fi

    # 2. 串行写入 GLib keyfile 设置和安装记录，匹配 AppManager 官方 AppImage 的配置后端。
    mkdir -p -- "$APPMANAGER_CACHE_DIR" "$APPMANAGER_APPS_DIR"
    exec {appmanager_lock_fd}> "$APPMANAGER_CACHE_DIR/install.lock"
    flock "$appmanager_lock_fd"
    configure_appmanager_settings

    # 3. 复用默认目录中的 AppManager，或由官方 AppImage 安装。
    archive_path="$(appmanager_installed_path com.github.AppManager.desktop)"
    if [[ "$archive_path" != "$APPMANAGER_APPS_DIR/"* || ! -f "$archive_path" || ! -x "$archive_path" ]]; then
        if [[ -n "$archive_path" && ! -f "$archive_path" ]]; then
            printf '当前 AppManager 为解包安装，请先在 AppManager 中迁移安装目录。\n' >&2
            return 1
        fi
        install_appmanager "$archive_path"
        archive_path="$(appmanager_installed_path com.github.AppManager.desktop)"
        if [[ "$archive_path" != "$APPMANAGER_APPS_DIR/"* || ! -f "$archive_path" || ! -x "$archive_path" ]]; then
            printf '未找到安装在 %s 的 AppManager。\n' "$APPMANAGER_APPS_DIR" >&2
            return 1
        fi
    fi
    command_path="$archive_path"
}

appmanager_install_image() {
    local manager="$1" archive="$2" desktop_id="$3" previous="$4" digest="$5" installed

    # 先在 AppManager 中迁移旧目录的便携数据，避免更新后应用找不到原来的数据。
    if [[ -n "$previous" && "$previous" != "$APPMANAGER_APPS_DIR/"* ]] &&
        [[ -e "$previous.home" || -L "$previous.home" || -e "$previous.config" || -L "$previous.config" ]]; then
        printf '请先通过 AppManager 迁移 %s 的便携数据，再运行安装脚本。\n' "$desktop_id" >&2
        return 1
    fi

    "$manager" install "$archive"
    installed="$(appmanager_installed_path "$desktop_id" "$digest")"
    if [[ "$installed" != "$APPMANAGER_APPS_DIR/"* ]] ||
        { [[ -f "$installed" ]] && ! appimage_matches_sha256 "$installed" "$digest"; }; then
        printf 'AppManager 安装后的 %s 验证失败。\n' "$desktop_id" >&2
        return 1
    fi
}

# 将应用的更新链接写入 AppManager 的 custom.json，并按需补齐版本标签避免误报更新。
appmanager_set_update_link() {
    local desktop_id="$1" update_url="$2" release_tag="${3:-}"

    /usr/bin/python3 -I - "${XDG_DATA_HOME:-${HOME}/.local/share}" "$desktop_id" "$update_url" "$release_tag" <<'PY'
from pathlib import Path
from stat import S_IMODE
from tempfile import NamedTemporaryFile
import json
import os
import re
import sys

data_dir, desktop_id, update_url, release_tag = sys.argv[1:]
store_dir = Path(data_dir) / "app-manager"
registry_path = store_dir / "installations.json"
custom_path = store_dir / "custom.json"

def write_json_atomic(path, payload, default_mode=0o644):
    target = path.resolve()
    try:
        mode = S_IMODE(target.stat().st_mode)
    except FileNotFoundError:
        mode = default_mode
    target.parent.mkdir(parents=True, exist_ok=True)
    rendered = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    with NamedTemporaryFile(mode="w", encoding="utf-8", dir=target.parent, delete=False) as handle:
        temp_path = Path(handle.name)
        try:
            handle.write(rendered)
            handle.flush()
            os.fchmod(handle.fileno(), mode)
            temp_path.replace(target)
        finally:
            temp_path.unlink(missing_ok=True)

if not registry_path.exists():
    sys.exit(f"未找到 AppManager 安装记录文件：{registry_path}")

registry_data = json.loads(registry_path.read_text(encoding="utf-8"))
records = registry_data.get("installations", [])
matches = [record for record in records
           if Path(record.get("desktop_file", "")).name == desktop_id]
if len(matches) != 1:
    sys.exit(f"无法唯一匹配 AppManager 安装记录：{desktop_id}")

record = matches[0]
# 与 AppManager 的 CustomValuesStore.key_for() 保持一致，优先使用原始名称作为 custom.json 索引键。
app_name = (record.get("original_name") or record.get("name") or "").strip()
if not app_name:
    sys.exit(f"AppManager 安装记录缺少应用名称：{desktop_id}")

# 1. 更新 custom.json，保留同一应用的其他自定义字段以及其他应用条目。
if custom_path.exists():
    custom_data = json.loads(custom_path.read_text(encoding="utf-8"))
else:
    custom_data = {}
entries = custom_data.get("entries")
if not isinstance(entries, list):
    entries = []
    custom_data["entries"] = entries

entry = next((item for item in entries
              if isinstance(item, dict) and item.get("name", "").lower() == app_name.lower()), None)
custom_changed = False
if entry is None:
    entry = {
        "name": app_name,
        "updates_enabled": True,
        "prerelease_enabled": False,
        "custom_update_link": update_url,
    }
    entries.append(entry)
    custom_changed = True
else:
    desired = {
        "updates_enabled": True,
        "prerelease_enabled": False,
        "custom_update_link": update_url,
    }
    for key, value in desired.items():
        if entry.get(key) != value:
            entry[key] = value
            custom_changed = True

if custom_changed:
    write_json_atomic(custom_path, custom_data)

# 2. 对从 GitHub Release 安装的应用补齐 last_release_tag 和缺失的 version。
if release_tag:
    registry_changed = False
    if record.get("last_release_tag") != release_tag:
        record["last_release_tag"] = release_tag
        registry_changed = True
    if not (record.get("version") or "").strip():
        # 从常见发布标签（如 v0.6.80、notepad-v3.9.3）提取版本号，无法匹配时保留原标签。
        version_match = re.search(r"(\d+(?:\.\d+)+)", release_tag)
        record["version"] = version_match.group(1) if version_match else release_tag
        registry_changed = True
    if registry_changed:
        write_json_atomic(registry_path, registry_data)
PY
}

# 从已安装的 AppImage 提取指定图标到用户 hicolor 主题目录，
# 优先覆盖 AppManager 从 .DirIcon 提取的低分辨率图标，且在 AppManager 升级应用后仍保持生效。
appmanager_install_hicolor_icon() (
    local desktop_id="$1" source_relpath="$2" size_dir="$3" icon_filename="$4"
    local installed hicolor_dir target_dir target_icon offset temp_dir extracted staged

    # 1. 定位 AppManager 登记的已安装 AppImage，并提取包内指定图标。
    installed="$(appmanager_installed_path "$desktop_id")"
    if [[ -z "$installed" ]]; then
        printf '未找到 AppManager 登记的 %s 安装路径。\n' "$desktop_id" >&2
        return 1
    fi
    mkdir -p -- "$APPMANAGER_CACHE_DIR"
    temp_dir="$(mktemp -d -- "$APPMANAGER_CACHE_DIR/icon.XXXXXXXX")"
    trap 'rm -rf -- "$temp_dir"' EXIT
    if [[ -d "$installed" && -s "$installed/$source_relpath" ]]; then
        extracted="$installed/$source_relpath"
    elif [[ -f "$installed" ]]; then
        offset="$("$installed" --appimage-offset)"
        unsquashfs -no-xattrs -o "$offset" -d "$temp_dir/extract" "$installed" "$source_relpath" >/dev/null
        extracted="$temp_dir/extract/$source_relpath"
    else
        printf '未找到有效的 %s 安装文件：%s\n' "$desktop_id" "$installed" >&2
        return 1
    fi
    if [[ ! -s "$extracted" ]]; then
        printf '未能从 %s 提取有效图标：%s\n' "$desktop_id" "$source_relpath" >&2
        return 1
    fi

    # 2. 仅在图标不存在或内容变化时原子写入 hicolor 主题目录，并刷新图标缓存。
    hicolor_dir="${XDG_DATA_HOME:-${HOME}/.local/share}/icons/hicolor"
    target_dir="${hicolor_dir}/${size_dir}/apps"
    target_icon="${target_dir}/${icon_filename}"
    if [[ -f "$target_icon" ]] && cmp -s -- "$extracted" "$target_icon"; then
        return 0
    fi
    mkdir -p -- "$target_dir"
    staged="$(mktemp -- "${target_dir}/.${icon_filename}.XXXXXXXX")"
    trap 'rm -rf -- "$temp_dir" "$staged"' EXIT
    cp -- "$extracted" "$staged"
    chmod 0644 -- "$staged"
    mv -f -- "$staged" "$target_icon"

    if command -v gtk-update-icon-cache >/dev/null 2>&1; then
        gtk-update-icon-cache -f -t "$hicolor_dir" >/dev/null 2>&1 || true
    elif command -v gtk4-update-icon-cache >/dev/null 2>&1; then
        gtk4-update-icon-cache -f -t "$hicolor_dir" >/dev/null 2>&1 || true
    else
        rm -f -- "${hicolor_dir}/icon-theme.cache"
    fi
)
