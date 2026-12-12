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

# media-kit helper 的 APK 里四个 ABI 的 .so 都有，编一次就够，按目标 ABI 各取一份
(
  cd deps/media-kit-android-helper || exit 1
  sudo chmod +x gradlew
  ./gradlew assembleRelease
  unzip -o app/build/outputs/apk/release/app-release.apk -d app/build/outputs/apk/release
)

for arch in $ARCHS; do
  abi=$(arch_prefix "$arch")

  ./build.sh --arch "$arch"

  cp "deps/media-kit-android-helper/app/build/outputs/apk/release/lib/$abi/libmediakitandroidhelper.so" \
     "prefix/$abi/usr/local/lib"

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
done

# --------------------------------------------------

pwd

md5sum *.jar
