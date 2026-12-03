#!/usr/bin/env bash
# 构建 Android release APK。
#
# 用法：
#   scripts/build-android.sh                 # arm64 + debug 签名
#   scripts/build-android.sh --sign release  # 需要 android/key.properties 或 KEYSTORE* 环境变量
#   scripts/build-android.sh --abi all       # 三个 ABI 拆包（同 CI）
#   GRADLE_PROXY=127.0.0.1:7890 scripts/build-android.sh
#
# 需要 Flutter 3.32.0 + Java 17：本仓库依赖的 dynamic_color 1.8.1 与
# flutter_html 3.0.0 在这套工具链之外的版本组合编不过。
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

die() {
  echo "error: $*" >&2
  exit 1
}

usage() {
  sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 0
}

abi="arm64"
sign="debug"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --abi) abi="${2:?--abi 需要 arm64|armv7|x64|all}"; shift 2 ;;
    --sign) sign="${2:?--sign 需要 debug|release}"; shift 2 ;;
    -h|--help) usage ;;
    *) die "未知参数 $1（--help 查看用法）" ;;
  esac
done

case "$sign" in
  debug|release) ;;
  *) die "--sign 只支持 debug 或 release" ;;
esac

target_args=()
case "$abi" in
  arm64) target_args=(--target-platform android-arm64) ;;
  armv7) target_args=(--target-platform android-arm) ;;
  x64) target_args=(--target-platform android-x64) ;;
  all) target_args=(--split-per-abi) ;;
  *) die "--abi 只支持 arm64、armv7、x64 或 all" ;;
esac

# Flutter：CI 固定 3.32.0，优先用本机 fvm 里的同版本。
flutter_bin="${FLUTTER_BIN:-}"
if [[ -z "$flutter_bin" ]]; then
  if [[ -x "$HOME/fvm/versions/3.32.0/bin/flutter" ]]; then
    flutter_bin="$HOME/fvm/versions/3.32.0/bin/flutter"
  elif command -v flutter >/dev/null; then
    flutter_bin="$(command -v flutter)"
  else
    die "找不到 Flutter，设置 FLUTTER_BIN 或先 fvm install 3.32.0"
  fi
fi
flutter_version="$("$flutter_bin" --version 2>/dev/null | sed -n 's/^Flutter \([0-9.]*\).*/\1/p' | head -1)"
[[ "$flutter_version" == 3.32.* ]] ||
  echo "warning: Flutter $flutter_version，CI 用的是 3.32.0，构建结果可能不同" >&2

# Java：Gradle 8.11 / AGP 8.7 需要 Java 17 以上，系统默认的 11 会失败。
java_major() {
  "$1/bin/java" -version 2>&1 | sed -n 's/.*version "\([0-9][0-9]*\).*/\1/p' | head -1
}
if [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]] &&
   [[ "$(java_major "$JAVA_HOME")" -ge 17 ]]; then
  :
else
  found=""
  for candidate in "$HOME"/.sdkman/candidates/java/17* \
                   /Library/Java/JavaVirtualMachines/*17*/Contents/Home; do
    [[ -x "$candidate/bin/java" ]] || continue
    found="$candidate"
    break
  done
  if [[ -n "$found" ]]; then
    export JAVA_HOME="$found"
  elif ! java -version 2>&1 | grep -qE 'version "(1[7-9]|[2-9][0-9])'; then
    die "需要 Java 17+：设置 JAVA_HOME（本机可用 ~/.sdkman/candidates/java/17.0.20-tem）"
  fi
fi

# pub.dev 与 pub.flutter-io.cn 在 lock 里是不同的 source：切 registry 会让 pub
# 整体重解析，dynamic_color 升到 1.9.0 后 Gradle 脚本编不过。
export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"

if [[ "$sign" == "debug" ]]; then
  debug_keystore="$HOME/.android/debug.keystore"
  if [[ ! -f "$debug_keystore" ]]; then
    mkdir -p "$(dirname "$debug_keystore")"
    "${JAVA_HOME:+$JAVA_HOME/bin/}keytool" -genkeypair -v \
      -keystore "$debug_keystore" \
      -storepass android -alias androiddebugkey -keypass android \
      -keyalg RSA -keysize 2048 -validity 10000 \
      -dname "CN=Android Debug,O=Android,C=US" >/dev/null
  fi
  export KEYSTORE="$debug_keystore"
  export KEYSTORE_PASSWORD=android KEY_ALIAS=androiddebugkey KEY_PASSWORD=android
  echo "warning: 用 debug key 签名，无法覆盖安装 CI 发布的正式版" >&2
else
  if [[ ! -f "$root/android/key.properties" ]] &&
     [[ -z "${KEYSTORE:-}" || -z "${KEYSTORE_PASSWORD:-}" ||
        -z "${KEY_ALIAS:-}" || -z "${KEY_PASSWORD:-}" ]]; then
    die "--sign release 需要 android/key.properties 或 KEYSTORE/KEYSTORE_PASSWORD/KEY_ALIAS/KEY_PASSWORD"
  fi
fi

# dl.google.com 的 TLS 握手在本机偶发失败（Remote host terminated the handshake）。
if [[ -n "${GRADLE_PROXY:-}" ]]; then
  proxy_host="${GRADLE_PROXY%%:*}"
  proxy_port="${GRADLE_PROXY##*:}"
  export GRADLE_OPTS="${GRADLE_OPTS:-} -Dhttps.proxyHost=$proxy_host -Dhttps.proxyPort=$proxy_port -Dhttp.proxyHost=$proxy_host -Dhttp.proxyPort=$proxy_port"
fi

"$flutter_bin" pub get
"$flutter_bin" build apk --release "${target_args[@]}"

out_dir="$root/build/app/outputs/flutter-apk"
echo
echo "产物："
shopt -s nullglob
apks=("$out_dir"/*.apk)
shopt -u nullglob
[[ ${#apks[@]} -gt 0 ]] || die "没有在 $out_dir 找到 APK"

apksigner=""
if [[ -n "${ANDROID_HOME:-}" ]]; then
  apksigner="$(ls -1 "$ANDROID_HOME"/build-tools/*/apksigner 2>/dev/null | sort -V | tail -1)"
fi

for apk in "${apks[@]}"; do
  printf '  %s  %s\n' "$(basename "$apk")" "$(du -h "$apk" | cut -f1)"
  printf '    sha256 %s\n' "$(shasum -a 256 "$apk" | cut -d' ' -f1)"
  if [[ -n "$apksigner" ]]; then
    printf '    签名 %s\n' \
      "$("$apksigner" verify --print-certs "$apk" 2>/dev/null |
        sed -n 's/^Signer #1 certificate DN: //p' | head -1)"
  fi
done
