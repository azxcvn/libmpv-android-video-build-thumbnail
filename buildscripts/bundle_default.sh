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

# 补帧实验分支：只编 arm64-v8a，验证"能不能编过 + 选项可用"，四 ABI 留给正式版
./build.sh --arch arm64

# --------------------------------------------------

cd deps/media-kit-android-helper

sudo chmod +x gradlew
./gradlew assembleRelease

unzip -o app/build/outputs/apk/release/app-release.apk -d app/build/outputs/apk/release

cp app/build/outputs/apk/release/lib/arm64-v8a/libmediakitandroidhelper.so      ../../prefix/arm64-v8a/usr/local/lib

cd ../..

mkdir -p temp/lib/arm64-v8a

cp prefix/arm64-v8a/usr/local/lib/*.so temp/lib/arm64-v8a/

cd temp

FIXED_TIME="2025-01-01 00:00:00"

find "lib" -type d -exec touch -d "$FIXED_TIME" {} +
find "lib/arm64-v8a" -type f -name "*.so" -exec touch -d "$FIXED_TIME" {} +

md5sum lib/arm64-v8a/*.so

find lib/arm64-v8a -type f | sort | zip -r -X ../default-arm64-v8a.jar -@

cd ../

pwd

md5sum *.jar