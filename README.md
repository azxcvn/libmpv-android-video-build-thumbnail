# libmpv-android-video-build-thumbnail

为 Android 平台构建 **libmpv**（基于 mpv 播放器内核）的项目。在默认启用 **gpu-next / vulkan** 渲染的基础上，新增视频进度条缩略图能力，并使用 **FongMi** 的内核分叉带出 **motion 补帧（MEMC）**。

## 内核来源：FongMi 分叉

mpv、libplacebo、FFmpeg 三者均使用 [FongMi](https://github.com/FongMi) 的分支构建（不是 mpv 官方、也不是 libplacebo 上游）：

| 组件 | 仓库 | 用途 |
|---|---|---|
| mpv | [FongMi/mpv](https://github.com/FongMi/mpv) | 含 motion 补帧补丁：`--motion-interpolation`（目标帧率）与 `motion-interpolation-info` 等统计属性 |
| libplacebo | [FongMi/libplacebo](https://github.com/FongMi/libplacebo) | 提供补帧需要的 `PL_HAVE_*` 扩展，上游 libplacebo 没有 |
| FFmpeg | [FongMi/FFmpeg](https://github.com/FongMi/FFmpeg) | 9.1 分叉：`av_mediacodec_release_buffer_status` 等接口，`vo_mediacodec_embed` 依赖 |

固定提交号见 `buildscripts/include/depinfo.sh` 的 `v_mpv` / `v_libplacebo` / `sha_ffmpeg`。

> ⚠️ 这些分支会被 **rebase**，按提交号 clone 会拿不到对象，所以 `download.sh` 一律 `git init` + `git fetch --depth 1 <sha>` 取固定提交，不要改成 `git clone --branch`。

## 产物

CI 每次出四个 jar，一个 ABI 一个：

| jar | ABI | 用途 |
|---|---|---|
| `default-armeabi-v7a.jar` | `armeabi-v7a` | 32 位真机 |
| `default-arm64-v8a.jar` | `arm64-v8a` | 64 位真机 |
| `default-x86.jar` | `x86` | 32 位模拟器 |
| `default-x86_64.jar` | `x86_64` | 64 位模拟器（原生分片，不走 ARM 翻译层） |

每个 jar 里只有对应 ABI 的 `lib/<abi>/*.so`（`libmpv.so` 与 media-kit 的 `libmediakitandroidhelper.so`）。

## 来源与上游

本项目 fork 自 [@Predidit](https://github.com/Predidit) 的 [libmpv-android-video-build](https://github.com/Predidit/libmpv-android-video-build)。该版本在 [media-kit/libmpv-android-video-build](https://github.com/media-kit/libmpv-android-video-build) 基础上开启了 gpu-next / vulkan 渲染。

- **祖父源头**：media-kit/libmpv-android-video-build — media-kit（Flutter 跨平台音视频库）的 Android 后端。
- **直接上游**：[@Predidit](https://github.com/Predidit) 的 libmpv-android-video-build — 在 media-kit 版本基础上开启 gpu-next / vulkan。
- **本项目**：在 [@Predidit](https://github.com/Predidit) 版本基础上新增视频进度条缩略图能力。

## 相对上游的改动

- 内核换成 FongMi 分叉：mpv / libplacebo / FFmpeg 三个依赖都指到 [FongMi](https://github.com/FongMi) 的提交（见上节），带出 motion 补帧（MEMC）。
- 新增 mpv 缩略图补丁 `buildscripts/patches/mpv/mk_thumbnail.patch`，为 mpv 加入 `libmpv/thumbnail.c`，支持视频进度条缩略图。
- 新增 `buildscripts/patches/mpv/hwdec_aimagereader_no_fence.patch`：驱动不声明 native fence 时不整条放弃硬解。
- 单独拉一份 Vulkan-Headers 1.4.309 进 prefix（NDK 自带的 1.3.x 不满足 mpv 0.42 的 `vulkan >= 1.4.309`）。
- NDK 升到 r28c（FongMi 内核用到 r28 才有的 `ADATASPACE_STANDARD_BT2020`）。
- `bundle_default.sh` 支持按 `ARCHS` 出包，CI 矩阵覆盖四个 ABI（`armv7l` / `arm64` / `x86` / `x86_64`）。
- 修复 CI 产物路径（`.github/workflows/build.yaml`），改为相对路径 `buildscripts/*.jar`。
- 修复 zip 解压后丢失的 `.sh` / `gradlew` 可执行权限。
- `flavors/default.sh` 解码器/解封装器/解析器改为全部打开，修复上游白名单漏项导致的 PGS 字幕不显示与 TrueHD 音频无声问题；协议/编码器/滤镜仍保持上游白名单，同步上游时勿被覆盖。

> 改动原因、自检方法与踩坑记录见 [`DOCS/自有改动说明与踩坑.md`](DOCS/自有改动说明与踩坑.md)。

## 重新生成缩略图补丁

当上游 mpv 版本更新（见 `buildscripts/include/depinfo.sh` 中的 `v_mpv`）时，原有 `mk_thumbnail.patch` 可能不再适用。此时用 `tools/gen_patch.ps1` 重新生成（默认自动读取 `v_mpv` 作为目标 commit，无需改脚本）：

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\gen_patch.ps1
```

脚本从 mpv 上游拉取目标 commit 的 `include/mpv/client.h` 与 `meson.build`，以旧补丁为唯一真源提取缩略图声明与 `thumbnail.c` 全文并原地覆盖补丁，最后在临时目录用真实源码跑一遍 `git apply --check` 自检。需要临时指定其它 commit 加 `-Sha <40 位哈希>`，想跳过自检加 `-SkipVerify`。

## 许可

见 [LICENSE](LICENSE)。

上游 mpv 及各自依赖遵循其原有许可。
