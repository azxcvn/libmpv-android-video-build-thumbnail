#!/bin/bash -e

# Vulkan 头文件（KhronosGroup/Vulkan-Headers）。
#
# 为什么要单独装一份：NDK r27 的 vulkan 头是 1.3.275，而 FongMi 的 mpv
# （meson.build 的 dependency('vulkan', version: '>= 1.4.309')）要求 1.4.309。
# 这里把 1.4.309 的头装进 prefix，并写一个 vulkan.pc —— pkg-config 的
# PKG_CONFIG_LIBDIR 指的就是 "$prefix_dir/lib/pkgconfig"，所以这份会盖过 NDK 自带的那份。
# 链接仍然用 NDK sysroot 里的 libvulkan.so 桩（Android 上是系统库）。

. ../../include/depinfo.sh
. ../../include/path.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	exit 0
else
	exit 255
fi

mkdir -p "$prefix_dir/include" "$prefix_dir/lib/pkgconfig"

# vulkan_core.h 里会 #include "vk_video/..."，两套头必须一起装
for d in vulkan vk_video; do
	rm -rf "$prefix_dir/include/$d"
	cp -R "include/$d" "$prefix_dir/include/$d"
done

cat >"$prefix_dir/lib/pkgconfig/vulkan.pc" <<VULKANPC
prefix=/
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: vulkan
Description: Vulkan header only (Vulkan-Headers v$v_vulkan_headers)
Version: $v_vulkan_headers
Cflags: -I\${includedir}
Libs: -L\${libdir} -lvulkan
VULKANPC
