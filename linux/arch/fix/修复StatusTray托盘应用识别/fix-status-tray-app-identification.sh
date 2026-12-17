#!/usr/bin/env bash
# 为 GNOME Status Tray 扩展安装进程可执行文件 appId 兜底补丁，并配置更新后自动重打。
set -euo pipefail

readonly EXT_UUID='status-tray@keithvassallo.com'

# 以原子替换方式写入目标文件，避免中途中断留下半成品。
write_file_atomic() (
    local target="$1" mode="$2" staged
    mkdir -p -- "${target%/*}"
    staged=$(mktemp "${target}.tmp.XXXXXXXX")
    trap 'rm -f -- "$staged"' EXIT
    cat > "$staged"
    chmod "$mode" -- "$staged"
    mv -f -- "$staged" "$target"
)

# 1. 校验运行环境与依赖工具。
if (( EUID == 0 )); then
    printf '请以 GNOME 桌面用户运行，不要使用 sudo。\n' >&2
    exit 1
fi

for cmd in patch systemctl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        printf '缺少依赖命令：%s（在 Arch Linux 下可通过 pacman 安装）。\n' "$cmd" >&2
        exit 1
    fi
done

data_dir=${XDG_DATA_HOME:-$HOME/.local/share}
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}
[[ "$data_dir" == /* ]] || data_dir="$HOME/.local/share"
[[ "$config_dir" == /* ]] || config_dir="$HOME/.config"

ext_dir="$data_dir/gnome-shell/extensions/$EXT_UUID"
updates_root="$data_dir/gnome-shell/extension-updates"
patch_file="$data_dir/status-tray-patch/process-fallback-appid.patch"
apply_script="$HOME/.local/bin/status-tray-apply-patch"
systemd_user_dir="$config_dir/systemd/user"
service_unit="$systemd_user_dir/status-tray-patch.service"
path_unit="$systemd_user_dir/status-tray-patch.path"

if [[ ! -d "$ext_dir" ]]; then
    printf '未找到已安装的 Status Tray 扩展目录：%s\n' "$ext_dir" >&2
    exit 1
fi

# 若扩展目录当前打的是旧版补丁（仅有 readProcessFallbackAppId 而无 isUsableSniId），先用旧补丁干净还原以便升级。
revert_legacy_patch_if_needed() {
    local dir="$1"
    [[ -d "$dir" && -f "$patch_file" ]] || return 0
    if grep -Fq 'isUsableSniId' "$dir/iconLookup.js" 2>/dev/null; then
        return 0
    fi
    if ! grep -Fq 'readProcessFallbackAppId' "$dir/iconLookup.js" 2>/dev/null; then
        return 0
    fi
    if patch -d "$dir" -p1 -R --batch --dry-run < "$patch_file" >/dev/null 2>&1; then
        patch -d "$dir" -p1 -R --batch -r - < "$patch_file"
        printf '已还原旧版补丁以便升级：%s\n' "$dir"
    fi
}

revert_legacy_patch_if_needed "$ext_dir"
revert_legacy_patch_if_needed "$updates_root/$EXT_UUID"

# 2. 写入补丁文件：在 SNI Id / Flatpak IconThemePath / ToolTip 缺失或包含动态多行文本时，按 PID 兜底（优先识别 Flatpak / AppImage）。
write_file_atomic "$patch_file" 644 <<'PATCH'
diff -ruN orig/extension.js patched/extension.js
--- orig/extension.js	2026-12-17 21:12:43.334739659 +0800
+++ patched/extension.js	2026-12-17 21:12:43.344294770 +0800
@@ -34,8 +34,10 @@
     findIconInTheme,
     isSandboxAppPath,
     isSymbolicIconFileName,
+    isUsableSniId,
     precomputeThemeChain,
     readFlatpakAppPath,
+    readProcessFallbackAppId,
     resetThemeChain,
     resolveIconFile,
 } from './iconLookup.js';
@@ -553,6 +555,28 @@
         }
     }
 
+    // 当 SNI Id、Flatpak 路径与 ToolTip 均无法提供稳定标识时，回退到进程可执行文件路径。
+    async _resolveProcessFallbackAppId() {
+        if (this._processFallbackPending)
+            return;
+        this._processFallbackPending = true;
+        try {
+            const fallbackId = await readProcessFallbackAppId(this._busName, this._cancellable);
+            if (!fallbackId || !this._cancellable || this._cancellable.is_cancelled())
+                return;
+            if (isUsableSniId(this._appId))
+                return;
+
+            const oldAppId = this._appId;
+            this._appId = fallbackId;
+            debug(`Updated appId from ${oldAppId} to ${this._appId} (from process fallback)`);
+            this.emit('appid-resolved', this._appId);
+            this._applyOverrideForResolvedAppId();
+        } finally {
+            this._processFallbackPending = false;
+        }
+    }
+
     _fetchPropertiesFromProxy() {
         const iconThemePath = this._proxy.get_cached_property('IconThemePath');
         if (iconThemePath) {
@@ -611,11 +635,14 @@
             id = this._proxy.get_cached_property('Id')?.deep_unpack() ?? null;
         } catch (_e) { /* ignore */ }
 
-        if (title && title.length > 0)
+        if (title && title.length > 0 && !/[\r\n]/.test(title))
             return cleanAppName(title);
-        if (toolTipTitle && toolTipTitle.length > 0)
-            return cleanAppName(normalizeToolTipId(toolTipTitle));
-        if (id && id.length > 0 && !id.startsWith('chrome_status_icon_'))
+        if (toolTipTitle && toolTipTitle.length > 0) {
+            const normalizedToolTip = normalizeToolTipId(toolTipTitle);
+            if (isUsableSniId(normalizedToolTip))
+                return cleanAppName(normalizedToolTip);
+        }
+        if (isUsableSniId(id))
             return cleanAppName(id);
         return null;
     }
@@ -628,7 +655,7 @@
         const idVariant = this._proxy.get_cached_property('Id');
         if (idVariant) {
             const sniId = idVariant.deep_unpack();
-            if (sniId && sniId.length > 0 && !sniId.startsWith(':') && !sniId.startsWith('chrome_status_icon_')) {
+            if (isUsableSniId(sniId)) {
                 newAppId = sniId;
                 debug(`Got app ID from SNI Id: ${newAppId}`);
             }
@@ -651,8 +678,11 @@
                     const toolTip = toolTipVariant.deep_unpack();
                     // ToolTip is (sa(iiay)ss): icon_name, icon_pixmap, title, description
                     if (toolTip && toolTip.length >= 3 && toolTip[2] && toolTip[2].length > 0) {
-                        newAppId = normalizeToolTipId(toolTip[2]);
-                        debug(`Got app ID from ToolTip title: ${newAppId}`);
+                        const normalizedToolTip = normalizeToolTipId(toolTip[2]);
+                        if (isUsableSniId(normalizedToolTip)) {
+                            newAppId = normalizedToolTip;
+                            debug(`Got app ID from ToolTip title: ${newAppId}`);
+                        }
                     }
                 } catch (e) {
                     debug(`Failed to parse ToolTip: ${e.message}`);
@@ -681,6 +711,10 @@
             debug(`Updated appId from ${oldAppId} to ${this._appId}`);
             this.emit('appid-resolved', this._appId);
         }
+
+        // 所有 SNI 属性都未解析出稳定 ID 时，尝试按连接进程可执行文件兜底。
+        if (!isUsableSniId(this._appId))
+            this._resolveProcessFallbackAppId();
     }
 
     // Re-read the user's icon override for the current appId. Returns the
@@ -1166,17 +1200,21 @@
                     const reply = conn.call_finish(result);
                     const [variant] = reply.deep_unpack();
                     const sniId = variant.deep_unpack();
-                    if (sniId && sniId.length > 0 && !sniId.startsWith(':') && !sniId.startsWith('chrome_status_icon_')) {
+                    if (isUsableSniId(sniId)) {
                         const oldAppId = this._appId;
                         this._appId = sniId;
                         debug(`Updated appId from ${oldAppId} to ${this._appId} (from SNI Id, fallback)`);
                         this.emit('appid-resolved', this._appId);
                         this._applyOverrideForResolvedAppId();
+                        return;
                     }
                 } catch (e) {
-                    if (!isCancelled(e))
-                        debug(`Failed to get SNI Id: ${e.message}`);
+                    if (isCancelled(e))
+                        return;
+                    debug(`Failed to get SNI Id: ${e.message}`);
                 }
+                if (!isUsableSniId(this._appId))
+                    this._resolveProcessFallbackAppId();
             }
         );
     }
diff -ruN orig/iconLookup.js patched/iconLookup.js
--- orig/iconLookup.js	2026-12-17 21:12:43.336411295 +0800
+++ patched/iconLookup.js	2026-12-17 21:12:43.340738815 +0800
@@ -258,6 +258,81 @@
     }
 }
 
+// 判断 SNI 提供的 Id/Title 等文本是否适合作为稳定标识：
+// 排除空值、临时 D-Bus 唯一名、通用 chrome_status_icon_* 以及包含换行的动态状态文本（如 SyncClipboard）。
+export function isUsableSniId(value) {
+    return typeof value === 'string' &&
+        value.length > 0 &&
+        !value.startsWith(':') &&
+        !value.startsWith('chrome_status_icon_') &&
+        !/[\r\n]/.test(value);
+}
+
+// 当 SNI 自身未提供稳定的 Id、Flatpak IconThemePath 或 ToolTip 时，
+// 通过 D-Bus 连接所属进程 PID 回退到 Flatpak 应用 ID、AppImage 路径或可执行文件路径。
+export async function readProcessFallbackAppId(busName, cancellable = null) {
+    try {
+        const [pid] = await new Promise((resolve, reject) => {
+            Gio.DBus.session.call(
+                'org.freedesktop.DBus',
+                '/org/freedesktop/DBus',
+                'org.freedesktop.DBus',
+                'GetConnectionUnixProcessID',
+                new GLib.Variant('(s)', [busName]),
+                new GLib.VariantType('(u)'),
+                Gio.DBusCallFlags.NONE,
+                -1,
+                cancellable,
+                (conn, res) => {
+                    try {
+                        resolve(conn.call_finish(res).deep_unpack());
+                    } catch (e) {
+                        reject(e);
+                    }
+                });
+        });
+
+        // 优先识别 Flatpak 沙盒应用，避免将 xdg-dbus-proxy 误识别为应用本体。
+        try {
+            const infoFile = Gio.File.new_for_path(`/proc/${pid}/root/.flatpak-info`);
+            const [, contents] = await _loadContentsAsync(infoFile, cancellable);
+            const keyFile = new GLib.KeyFile();
+            keyFile.load_from_bytes(new GLib.Bytes(contents), GLib.KeyFileFlags.NONE);
+            const flatpakId = keyFile.get_string('Application', 'name');
+            if (flatpakId)
+                return flatpakId;
+        } catch {
+            // 非 Flatpak 进程，继续尝试读取 AppImage 与宿主可执行文件路径。
+        }
+
+        // 优先识别 AppImage，避免 /proc/<pid>/exe 指向每次启动都会变化的 /tmp/.mount_* 临时路径。
+        try {
+            const environFile = Gio.File.new_for_path(`/proc/${pid}/environ`);
+            const [, contents] = await _loadContentsAsync(environFile, cancellable);
+            const envText = new TextDecoder('utf-8').decode(contents);
+            for (const entry of envText.split('\0')) {
+                if (entry.startsWith('APPIMAGE=')) {
+                    const appImagePath = entry.slice('APPIMAGE='.length);
+                    if (appImagePath.startsWith('/'))
+                        return `executable:${appImagePath}`;
+                }
+            }
+        } catch {
+            // 读取环境变量失败时回退到 /proc/<pid>/exe。
+        }
+
+        const exePath = GLib.file_read_link(`/proc/${pid}/exe`);
+        if (exePath && exePath.length > 0) {
+            // 去除软件包热升级后内核附加的 " (deleted)" 后缀。
+            const cleanPath = exePath.replace(/ \(deleted\)$/, '');
+            return `executable:${cleanPath}`;
+        }
+        return null;
+    } catch {
+        return null;
+    }
+}
+
 // The icon file for an SNI IconName, searched in the order the tray always
 // has: the name itself when it's an absolute path to a file that exists;
 // then, if the app supplies an IconThemePath, that directory followed by the
diff -ruN orig/prefs.js patched/prefs.js
--- orig/prefs.js	2026-12-17 21:12:43.336881702 +0800
+++ patched/prefs.js	2026-12-17 21:12:43.345936115 +0800
@@ -12,8 +12,10 @@
     extractFlatpakAppId,
     findIconInTheme,
     isSymbolicIconFileName,
+    isUsableSniId,
     precomputeThemeChain,
     readFlatpakAppPath,
+    readProcessFallbackAppId,
     resetThemeChain,
     resolveIconFile,
 } from './iconLookup.js';
@@ -346,7 +348,7 @@
             const oldAppId = this._appId;
             let newAppId = null;
 
-            if (id && id.length > 0 && !id.startsWith(':') && !id.startsWith('chrome_status_icon_')) {
+            if (isUsableSniId(id)) {
                 newAppId = id;
                 debug(`Got app ID from SNI Id: ${newAppId}`);
             } else if (this._iconThemePath) {
@@ -358,18 +360,32 @@
             }
 
             if (!newAppId && toolTipTitle && toolTipTitle.length > 0) {
-                newAppId = normalizeToolTipId(toolTipTitle);
-                debug(`Got app ID from ToolTip title: ${newAppId}`);
+                const normalizedToolTip = normalizeToolTipId(toolTipTitle);
+                if (isUsableSniId(normalizedToolTip)) {
+                    newAppId = normalizedToolTip;
+                    debug(`Got app ID from ToolTip title: ${newAppId}`);
+                }
+            }
+
+            // 当所有 SNI 属性都无法提供稳定 ID 时，按进程可执行文件兜底。
+            if (!newAppId && !isUsableSniId(oldAppId)) {
+                const fallbackId = await readProcessFallbackAppId(this._busName);
+                if (fallbackId) {
+                    newAppId = fallbackId;
+                    debug(`Got app ID from process fallback: ${newAppId}`);
+                }
             }
 
             // Determine the tentative display name early so we can consult
             // the title-aliases map; an alias hit supersedes the SNI-derived ID.
             let tentativeDisplayName = null;
-            if (title && title.length > 0)
+            if (title && title.length > 0 && !/[\r\n]/.test(title))
                 tentativeDisplayName = cleanAppName(title);
-            else if (toolTipTitle && toolTipTitle.length > 0)
-                tentativeDisplayName = cleanAppName(normalizeToolTipId(toolTipTitle));
-            else if (id && id.length > 0 && !id.startsWith('chrome_status_icon_'))
+            else if (toolTipTitle && toolTipTitle.length > 0) {
+                const normalizedToolTip = normalizeToolTipId(toolTipTitle);
+                if (isUsableSniId(normalizedToolTip))
+                    tentativeDisplayName = cleanAppName(normalizedToolTip);
+            } else if (isUsableSniId(id))
                 tentativeDisplayName = cleanAppName(id);
 
             if (tentativeDisplayName) {
@@ -391,15 +407,18 @@
             }
 
             // Display name priority: Title > ToolTip title > Id
-            if (title && title.length > 0) {
+            if (title && title.length > 0 && !/[\r\n]/.test(title)) {
                 this._displayName = cleanAppName(title) || this._appId;
-            } else if (toolTipTitle && toolTipTitle.length > 0) {
+            } else if (toolTipTitle && toolTipTitle.length > 0 && !/[\r\n]/.test(normalizeToolTipId(toolTipTitle))) {
                 this._displayName = cleanAppName(toolTipTitle) || this._appId;
-            } else if (id && id.length > 0) {
-                // Fall back to Id (but skip generic chrome_status_icon_N names)
-                if (!id.startsWith('chrome_status_icon_')) {
-                    this._displayName = cleanAppName(id) || this._appId;
-                }
+            } else if (isUsableSniId(id)) {
+                this._displayName = cleanAppName(id) || this._appId;
+            } else if (this._appId.startsWith('executable:')) {
+                // 仅通过进程可执行文件兜底识别时，使用可执行文件名作为更易读的标题。
+                const execName = GLib.path_get_basename(this._appId.slice('executable:'.length));
+                this._displayName = cleanAppName(execName) || this._appId;
+            } else {
+                this._displayName = this._appId;
             }
 
             this.set_title(this._displayName);
PATCH
printf '已写入补丁文件：%s\n' "$patch_file"

# 3. 写入可重复执行的补丁应用脚本，供当前安装和后续更新监控复用。
write_file_atomic "$apply_script" 755 <<'BASH'
#!/usr/bin/env bash
# 将进程可执行文件 appId 兜底补丁安全地应用到 Status Tray 扩展目录。
set -euo pipefail

readonly EXT_UUID='status-tray@keithvassallo.com'
readonly MARKER='isUsableSniId'

data_dir=${XDG_DATA_HOME:-$HOME/.local/share}
[[ "$data_dir" == /* ]] || data_dir="$HOME/.local/share"
patch_file="$data_dir/status-tray-patch/process-fallback-appid.patch"

notify_failure() {
    local message="$1"
    printf '%s\n' "$message" >&2
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -u normal -a 'Status Tray 补丁' 'Status Tray 补丁应用失败' "$message" || true
    fi
}

# 等待扩展更新包解压完成，避免在文件写入中途误判。
wait_for_files() {
    local dir="$1" attempt
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        if [[ -s "$dir/iconLookup.js" && -s "$dir/extension.js" && -s "$dir/prefs.js" ]]; then
            return 0
        fi
        sleep 0.3
    done
    return 1
}

apply_to_dir() {
    local dir="$1" f hits=0
    local -a files=('iconLookup.js' 'extension.js' 'prefs.js')

    [[ -d "$dir" ]] || return 0
    if ! wait_for_files "$dir"; then
        printf '目录文件不完整，跳过：%s\n' "$dir" >&2
        return 0
    fi

    for f in "${files[@]}"; do
        if grep -Fq "$MARKER" "$dir/$f"; then
            hits=$((hits + 1))
        fi
    done

    if (( hits == ${#files[@]} )); then
        printf '已存在补丁，跳过：%s\n' "$dir"
        return 0
    elif (( hits > 0 )); then
        notify_failure "目录 $dir 仅部分文件包含补丁标记，请人工检查。"
        return 1
    fi

    # 先用 dry-run 预检，匹配不上时保持原文件不变。
    if ! patch -d "$dir" -p1 --batch --forward --dry-run < "$patch_file" >/dev/null 2>&1; then
        notify_failure "上游版本与当前补丁不兼容，未修改：$dir（请根据新版更新 $patch_file）"
        return 1
    fi

    patch -d "$dir" -p1 --batch --forward -r - < "$patch_file"
    printf '已应用补丁：%s\n' "$dir"
}

if [[ ! -f "$patch_file" ]]; then
    notify_failure "未找到补丁文件：$patch_file"
    exit 1
fi

if (( $# > 0 )); then
    targets=("$@")
else
    targets=(
        "$data_dir/gnome-shell/extensions/$EXT_UUID"
        "$data_dir/gnome-shell/extension-updates/$EXT_UUID"
    )
fi

status=0
for dir in "${targets[@]}"; do
    if ! apply_to_dir "$dir"; then
        status=1
    fi
done
exit "$status"
BASH
printf '已安装应用脚本：%s\n' "$apply_script"

# 4. 配置 systemd 用户路径监控，当 Extension Manager 下载新版扩展时自动给待安装目录打补丁。
mkdir -p -- "$updates_root"

write_file_atomic "$service_unit" 644 <<UNIT
[Unit]
Description=为 Status Tray 扩展应用进程可执行文件 appId 兜底补丁

[Service]
Type=oneshot
ExecStart=$apply_script
UNIT

write_file_atomic "$path_unit" 644 <<UNIT
[Unit]
Description=监控 Status Tray 扩展更新并自动应用补丁

[Path]
# 仅监控父目录，避免 MakeDirectory 在无更新时预先创建空的扩展子目录干扰 GNOME Shell 更新逻辑。
PathChanged=$updates_root
MakeDirectory=yes

[Install]
WantedBy=default.target
UNIT

systemctl --user daemon-reload
systemctl --user enable status-tray-patch.path
systemctl --user restart status-tray-patch.path
printf '已启用用户路径监控：status-tray-patch.path\n'

# 5. 立即对当前已安装的扩展（及已下载的更新包）应用补丁。
"$apply_script"

printf '\n完成。请注销并重新登录 GNOME 桌面，使托盘主进程加载补丁（扩展设置窗口下次打开即可生效）。\n'
