# --------------------------------------------------

if [ ! -f "deps" ]; then
  sudo rm -r deps
fi
if [ ! -f "prefix" ]; then
  sudo rm -r prefix
fi

./download.sh
./patch.sh

# --------------------------------------------------

if [ ! -f "scripts/ffmpeg" ]; then
  rm scripts/ffmpeg.sh
fi
cp flavors/default.sh scripts/ffmpeg.sh

# --------------------------------------------------

# 目标 ABI 由 ARCHS 决定（空格分隔，默认只编 arm64）：
#   ARCHS="arm64"        -> default-arm64-v8a.jar
#   ARCHS="x86_64"       -> default-x86_64.jar
#   ARCHS="arm64 x86_64" -> 两个 jar 各出一份
# x86_64 是给桌面模拟器用的原生分片（模拟器 abilist 一般是 x86_64,arm64-v8a,x86，
# 不编 x86_64 就会走 ARM 翻译层，性能与 GPU 表现都不代表真机）。
ARCHS="${ARCHS:-arm64}"

arch_prefix () {
  case "$1" in
    armv7l) echo armeabi-v7a ;;
    arm64)  echo arm64-v8a ;;
    x86)    echo x86 ;;
    x86_64) echo x86_64 ;;
    *) echo "Invalid architecture: $1" >&2; exit 1 ;;
  esac
}

# media-kit helper 的 APK 里四个 ABI 的 .so 都有，编一次就够，按目标 ABI 各取一份。
#
# ⚠️ 这一步必须硬失败：gradle 要连 Maven Central 拉插件，多个 job 并发时会回
# HTTP 429，一旦失败就产不出 APK，后面 cp 拿不到 libmediakitandroidhelper.so，
# jar 里只剩 libmpv.so —— 打包照样"成功"，App 一跑就崩。所以：带重试 + 失败即退出。
helper_dir=deps/media-kit-android-helper
helper_apk_zip="$helper_dir/app/build/outputs/apk/release/app-release.apk"

if [ ! -d "$helper_dir" ]; then
  echo "缺少 $helper_dir（download.sh 没跑成？）" >&2
  exit 1
fi

sudo chmod +x "$helper_dir/gradlew"

helper_ok=0
for attempt in 1 2 3 4; do
  if (
    cd "$helper_dir" || exit 1
    ./gradlew assembleRelease
  ); then
    helper_ok=1
    break
  fi
  echo "media-kit-android-helper 构建失败（第 $attempt 次），30 秒后重试" >&2
  sleep 30
done
if [ "$helper_ok" -ne 1 ]; then
  echo "media-kit-android-helper 连续 4 次构建失败，放弃" >&2
  exit 1
fi

unzip -o "$helper_apk_zip" -d "$helper_dir/app/build/outputs/apk/release" >/dev/null

for arch in $ARCHS; do
  abi=$(arch_prefix "$arch")

  ./build.sh --arch "$arch"

  helper_so="$helper_dir/app/build/outputs/apk/release/lib/$abi/libmediakitandroidhelper.so"
  if [ ! -f "$helper_so" ]; then
    echo "helper APK 里没有 $abi 的 libmediakitandroidhelper.so" >&2
    exit 1
  fi

  cp "$helper_so" "prefix/$abi/usr/local/lib"

  mkdir -p "temp/lib/$abi"

  cp prefix/"$abi"/usr/local/lib/*.so "temp/lib/$abi/"

  (
    cd temp || exit 1

    FIXED_TIME="2025-01-01 00:00:00"

    find "lib/$abi" -type d -exec touch -d "$FIXED_TIME" {} +
    find "lib/$abi" -type f -name "*.so" -exec touch -d "$FIXED_TIME" {} +

    md5sum lib/"$abi"/*.so

    rm -f "../default-$abi.jar"
    find "lib/$abi" -type f | sort | zip -r -X "../default-$abi.jar" -@
  )

  # 产物自检：两个 .so 都必须进 jar。缺 helper 说明上面某一步漏了，
  # 这种"能打包、装上去崩"的包不许进 release。
  for so in libmpv.so libmediakitandroidhelper.so; do
    if ! unzip -l "default-$abi.jar" | grep -q "$so"; then
      echo "default-$abi.jar 缺少 $so，产物不完整" >&2
      exit 1
    fi
  done
done

# --------------------------------------------------

pwd

md5sum *.jar
