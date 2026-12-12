#!/bin/bash -e

. ../../include/depinfo.sh
. ../../include/path.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$ndk_suffix
	exit 0
else
	exit 255
fi

[ -f configure ] || ./autogen.sh

mkdir -p _build$ndk_suffix
cd _build$ndk_suffix

# 注意：不能用 --with-minimum —— 它会关掉 push parser 与 tree 输出，
# 而 FFmpeg 9.1 的 ttmldec/dash 要用 xmlCreatePushParserCtxt / xmlParseChunk /
# xmlDocDumpMemoryEnc，最小化构建下这些声明直接不存在，编译报 undeclared function。
../configure \
    CFLAGS=-fPIC CXXFLAGS=-fPIC \
	--host=$ndk_triple \
    --disable-shared \
    --enable-static \
    --with-threads \
    --with-tree \
    --with-push \
    --with-output \
    --without-python \
    --without-zlib \
    --without-lzma \
    --without-iconv

make -j$cores
make DESTDIR="$prefix_dir" install
