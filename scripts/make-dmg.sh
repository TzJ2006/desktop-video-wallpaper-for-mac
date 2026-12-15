#!/bin/bash
# 制作发布用的 .dmg 安装包：带背景图、左侧 App 图标、右侧「应用程序」快捷方式
# 用法: ./scripts/make-dmg.sh "<App.app 路径>" [输出 dmg 路径] [卷名]
#
# 打包前会校验：
#   - 可执行文件是通用二进制（同时包含 arm64 与 x86_64）
#   - Info.plist 中 LSRequiresNativeExecution = YES（禁止 Rosetta 转译运行）
#   - 代码签名完整（codesign --verify）
#
# 可选环境变量（都不设置时只做 ad-hoc 打包，不需要任何证书）：
#   DV_SIGN_IDENTITY   给 DMG 签名的证书名，例如 "Developer ID Application: 名字 (TEAMID)"
#   DV_NOTARY_PROFILE  notarytool 的钥匙串配置名（先用 `xcrun notarytool store-credentials` 创建）；
#                      设置后会提交公证并 staple（需要同时设置 DV_SIGN_IDENTITY，
#                      且 App 必须是 Developer ID 签名并启用 Hardened Runtime，否则开始前就报错退出）
#
# 输出 DMG 先写到临时文件名，签名 / 公证 / staple 全部成功后才改名为最终文件名，
# 失败时不会留下最终文件名的未公证 DMG。
#   DV_SKIP_VERIFY=1   跳过上面的架构/签名校验（仅调试用，不建议用于正式发布）
set -euo pipefail

APP_PATH="${1:?用法: make-dmg.sh <App.app 路径> [输出 dmg] [卷名]}"
APP_NAME="$(basename "$APP_PATH" .app)"
# 卷名可用第 3 个参数覆盖；避免与已挂载的同名卷冲突
VOL_NAME="${3:-$APP_NAME}"
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BG="$REPO_DIR/scripts/dmg/background.png"
ICON="$REPO_DIR/scripts/dmg/icon.icns"
OUT_DMG="${2:-$REPO_DIR/releases/$APP_NAME.dmg}"

# 窗口尺寸（背景图 1920x1080 在 Retina @2x 下显示为 960x540pt）
# 窗口高度需额外预留标题栏，才能完整显示 540pt 高的背景
WIN_W=960
WIN_H=568
ICON_SIZE=128
APP_X=255; APP_Y=270      # 左侧 App 图标，对准背景左虚线框中心
LINK_X=703; LINK_Y=270    # 右侧「应用程序」，对准背景右虚线框中心

[ -d "$APP_PATH" ] || { echo "找不到 App: $APP_PATH"; exit 1; }

# ---------- 公证前置检查（不受 DV_SKIP_VERIFY 影响：不满足时公证必然失败，尽早报错） ----------
if [ -n "${DV_NOTARY_PROFILE:-}" ]; then
  echo "==> 公证前置检查"
  if [ -z "${DV_SIGN_IDENTITY:-}" ]; then
    echo "错误: 设置了 DV_NOTARY_PROFILE 但未设置 DV_SIGN_IDENTITY；公证要求 DMG 用 Developer ID 签名"; exit 1
  fi
  # 先捕获输出再匹配，避免 pipefail 下 grep -q 提前退出导致 SIGPIPE
  NOTARY_SIGINFO="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1 || true)"
  case "$NOTARY_SIGINFO" in
    *"Authority=Developer ID Application:"*) ;;
    *) echo "错误: App 不是 Developer ID Application 证书签名，无法公证。请用 Developer ID 导出 Release 版本。"; exit 1 ;;
  esac
  # Hardened Runtime：CodeDirectory 的 flags 中应包含 runtime
  case "$NOTARY_SIGINFO" in
    *"(runtime)"*|*",runtime"*|*"runtime)"*) ;;
    *) echo "错误: App 未启用 Hardened Runtime（codesign flags 中没有 runtime），公证会被拒绝。"; exit 1 ;;
  esac
  echo "    Developer ID 签名与 Hardened Runtime: OK"
fi

# ---------- 打包前校验 ----------
if [ "${DV_SKIP_VERIFY:-0}" != "1" ]; then
  echo "==> 校验 App"
  INFO_PLIST="$APP_PATH/Contents/Info.plist"
  EXEC_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$INFO_PLIST" 2>/dev/null || echo "$APP_NAME")"
  EXEC_PATH="$APP_PATH/Contents/MacOS/$EXEC_NAME"
  [ -f "$EXEC_PATH" ] || { echo "找不到可执行文件: $EXEC_PATH"; exit 1; }

  # 必须是通用二进制：Debug 构建（ONLY_ACTIVE_ARCH）只有单一架构，不能发布
  ARCHS_FOUND="$(lipo -archs "$EXEC_PATH")"
  for arch in arm64 x86_64; do
    case " $ARCHS_FOUND " in
      *" $arch "*) ;;
      *) echo "错误: 可执行文件缺少 $arch 架构（实际: $ARCHS_FOUND）。请用 Release 配置构建通用二进制。"; exit 1 ;;
    esac
  done
  echo "    架构: $ARCHS_FOUND"

  # 必须禁止 Rosetta 转译运行
  NATIVE="$(plutil -extract LSRequiresNativeExecution raw -o - "$INFO_PLIST" 2>/dev/null || echo missing)"
  if [ "$NATIVE" != "true" ]; then
    echo "错误: Info.plist 缺少 LSRequiresNativeExecution = YES（当前: $NATIVE）"; exit 1
  fi
  echo "    LSRequiresNativeExecution: $NATIVE"

  # 签名必须完整（ad-hoc 也可通过；发布前建议使用 Developer ID 导出的 App）
  codesign --verify --strict --deep "$APP_PATH" || { echo "错误: App 代码签名校验失败"; exit 1; }
  # 先捕获输出再匹配，避免 pipefail 下 grep -q 提前退出导致 codesign 收到 SIGPIPE 而漏报
  SIGINFO="$(codesign -dv "$APP_PATH" 2>&1 || true)"
  case "$SIGINFO" in
    *Signature=adhoc*)
      echo "    警告: App 为 ad-hoc 签名，下载用户会被 Gatekeeper 拦截。正式发布请用 Developer ID 导出。" ;;
  esac
fi

# ---------- 临时目录与失败清理 ----------
TMP_DIR="$(mktemp -d)"
MOUNT_DIR=""
# 输出 DMG 的临时文件名（与最终文件同目录，保证最后的改名是原子操作）
PARTIAL_DMG=""
# 退出（成功或失败）时清理：只卸载本次运行自己挂载的卷，删除临时目录与未完成的 DMG
cleanup() {
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
  fi
  if [ -n "$PARTIAL_DMG" ]; then
    rm -f "$PARTIAL_DMG"
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

STAGE="$TMP_DIR/stage"
mkdir -p "$STAGE/.background"
echo "==> 拷贝 App 到暂存目录"
# ditto 保留扩展属性、资源分叉与签名相关元数据
ditto "$APP_PATH" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"
cp "$BG" "$STAGE/.background/background.png"

RW_DMG="$TMP_DIR/rw.dmg"
echo "==> 创建可写 DMG"
hdiutil create -srcfolder "$STAGE" -volname "$VOL_NAME" -fs HFS+ \
  -format UDRW -ov "$RW_DMG" >/dev/null

echo "==> 挂载并布局"
# Finder 需要卷挂在 /Volumes 下才能按名字布局；卷名应唯一以免与已挂载卷冲突
if [ -e "/Volumes/$VOL_NAME" ]; then
  echo "错误: /Volumes/$VOL_NAME 已存在（同名卷已挂载？），请先卸载或通过第 3 个参数换一个卷名"; exit 1
fi
hdiutil attach "$RW_DMG" -mountpoint "/Volumes/$VOL_NAME" -nobrowse >/dev/null
# 挂载成功后才记录，确保 cleanup 只会卸载本次挂载的卷
MOUNT_DIR="/Volumes/$VOL_NAME"

# 卷图标：自定义图标标志必须设在挂载后的卷根目录上，设在暂存目录上不会被带进卷
if [ -f "$ICON" ]; then
  cp "$ICON" "$MOUNT_DIR/.VolumeIcon.icns"
  if command -v SetFile >/dev/null 2>&1; then
    SetFile -c icnC "$MOUNT_DIR/.VolumeIcon.icns" || echo "    警告: 设置 .VolumeIcon.icns 类型失败"
    SetFile -a C "$MOUNT_DIR" || echo "    警告: 设置卷自定义图标标志失败"
  else
    echo "    警告: 未找到 SetFile（需安装 Xcode Command Line Tools），卷图标不会生效"
  fi
fi

osascript <<EOF
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 200 + $WIN_W, 120 + $WIN_H}
    set theView to icon view options of container window
    set arrangement of theView to not arranged
    set icon size of theView to $ICON_SIZE
    set background picture of theView to file ".background:background.png"
    set position of item "$APP_NAME.app" of container window to {$APP_X, $APP_Y}
    set position of item "Applications" of container window to {$LINK_X, $LINK_Y}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

sync
# Finder / QuickLook 可能仍占用挂载点，重试几次，最后回退到 diskutil 强制卸载
# 管道末尾加 || true：pipefail 下 grep 无匹配不应让脚本在重试前直接退出
# 挂载点按「行尾 = 制表符 + 挂载点」做字面比较（经 ENVIRON 传入，不当作正则、也不处理反斜杠转义），
# 卷名含 . * [ ( 等正则元字符或是另一个卷名的前缀时也不会误匹配
DEV="$(hdiutil info | DV_MP="$MOUNT_DIR" awk '
  BEGIN { want = "\t" ENVIRON["DV_MP"] }
  length($0) >= length(want) && substr($0, length($0) - length(want) + 1) == want { print $1 }
' | grep -o '/dev/disk[0-9]*' | head -1 || true)"
for i in 1 2 3 4 5; do
  hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 && break
  sleep 1
  if [ "$i" = 5 ]; then
    hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 \
      || { [ -n "$DEV" ] && diskutil unmountDisk force "$DEV" >/dev/null 2>&1; } \
      || true
  fi
done
if [ -d "$MOUNT_DIR" ]; then
  echo "错误: 无法卸载 $MOUNT_DIR"; exit 1
fi
MOUNT_DIR=""

echo "==> 压缩为只读 DMG"
mkdir -p "$(dirname "$OUT_DMG")"
# 先写临时文件名（以 .dmg 结尾，hdiutil 不会再追加扩展名），全部成功后再改名
PARTIAL_DMG="$(dirname "$OUT_DMG")/.$(basename "$OUT_DMG" .dmg).partial-$$.dmg"
rm -f "$PARTIAL_DMG"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$PARTIAL_DMG" >/dev/null

# ---------- 可选：签名 / 公证 / staple（由环境变量驱动，不设置则跳过） ----------
if [ -n "${DV_SIGN_IDENTITY:-}" ]; then
  echo "==> 给 DMG 签名: $DV_SIGN_IDENTITY"
  codesign --sign "$DV_SIGN_IDENTITY" --timestamp "$PARTIAL_DMG"
  if [ -n "${DV_NOTARY_PROFILE:-}" ]; then
    echo "==> 提交公证（可能需要几分钟）"
    NOTARY_JSON="$TMP_DIR/notary.json"
    # 不依赖 notarytool 的退出码：读取 JSON 结果中的 status，只有 Accepted 才算成功
    xcrun notarytool submit "$PARTIAL_DMG" --keychain-profile "$DV_NOTARY_PROFILE" \
      --wait --output-format json >"$NOTARY_JSON" || true
    NOTARY_STATUS="$(plutil -extract status raw -o - "$NOTARY_JSON" 2>/dev/null || echo unknown)"
    NOTARY_ID="$(plutil -extract id raw -o - "$NOTARY_JSON" 2>/dev/null || echo "")"
    echo "    公证结果: $NOTARY_STATUS${NOTARY_ID:+ (id: $NOTARY_ID)}"
    if [ "$NOTARY_STATUS" != "Accepted" ]; then
      echo "错误: 公证未通过（状态: $NOTARY_STATUS）"
      cat "$NOTARY_JSON" 2>/dev/null || true
      echo
      if [ -n "$NOTARY_ID" ]; then
        echo "==> 公证日志"
        xcrun notarytool log "$NOTARY_ID" --keychain-profile "$DV_NOTARY_PROFILE" || true
      fi
      exit 1
    fi
    xcrun stapler staple "$PARTIAL_DMG"
    xcrun stapler validate "$PARTIAL_DMG"
    spctl -a -t open --context context:primary-signature -v "$PARTIAL_DMG"
  fi
fi

# 全部成功：改名为最终文件名（覆盖旧文件）
mv -f "$PARTIAL_DMG" "$OUT_DMG"
PARTIAL_DMG=""

echo "==> 完成: $OUT_DMG"
du -h "$OUT_DMG"
