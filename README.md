# 听屿 · EnjoyMusic iOS

Tingyu is a native SwiftUI iOS client for EnjoyMusic (iOS 17+, with native Liquid Glass on iOS 26+).

## Features

- Native `AVPlayer` background playback, Lock Screen & Control Center integration (`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`)
- Standard MP3 local LRU cache & lossless FLAC switching
- Classic & immersive full-screen player with synced scrollable lyrics
- Favorites, custom playlists, recent history, and listening statistics sync
- Zero third-party dependencies, single app target (no extensions, no paid entitlements)

## 启动与界面

冷启动时，B7「暮光」图标、应用名「听屿」和标语「在音乐里，找到自己的岛。」依次垂直居中排列。应用接手系统启动页后至少展示 1.5 秒，同时恢复账号。恢复时间超过 1.5 秒时才显示加载波形。从后台回到前台不会重新计时。

iPhone 和 iPad 的推荐、发现、音乐库、设置四个主页面以白色或炭黑为底，封面和歌手照片保留原色。音乐库分类卡片左侧叠放封面或歌手头像，专辑封面后露出黑胶唱片，空库显示分类图标。默认暮光紫配合顶部低饱和的杏粉色光晕，自选主题继续生效。主题色主要用于当前播放、选中项和主要操作。专辑、歌手、歌单详情和迷你播放条沿用原来的封面取色。全屏播放保留经典模式的封面模糊背景、沉浸模式的封面取色和歌词页的渐变。

界面使用 iOS 系统字体与动态字号。iOS 26 使用原生液态玻璃，旧系统使用系统材质。开启「降低透明度」时，玻璃控件采用实色底。

## 播放与锁屏

在播放页点封面或预览歌词进入完整歌词，点顶部封面返回。歌名下方显示歌手和专辑，有详情时可分别点开。音质位于进度条下方的两个时间之间，有其他可选音质时点按切换。从屏幕左边缘向右滑动时，播放页会随手指移动的距离向下收起，短滑或反向拖回可取消。点按歌手或专辑才会打开详情页。封面中间横滑切歌。拖动进度条时，两端时间之间会显示目标位置的歌词。点歌词使用当前曲目的时间偏移定位。手动滚动结束 2.4 秒后恢复跟随。

iOS 专辑页在封套右侧露出黑胶唱片，保留信息、播放和收藏三个圆形按钮，下方直接列出歌曲。点歌手姓名可以打开资料，点「收藏」保存整张专辑，单首歌的收藏和加入歌单放在曲目右侧的「…」里。点左侧信息按钮可查看发行资料、总时长和专辑简介。音乐库的歌曲列表可从右上角「…」排序或多选，超过六首时支持搜索。

在播放队列里点歌曲播放，长按拖动排序。「…」打开所选歌曲的操作，可以收藏、加入歌单、查看有资料的专辑或歌手。队列中的「下一首播放」与「移到队尾」移动选中的条目，重复歌曲互不影响。单曲循环时只调整顺序，保留循环模式。「从队列移除」不影响收藏和原歌单。当前曲目可以暂停或继续播放，不能移除。

系统媒体控制器支持收藏和取消收藏。iOS 决定哪些控制项会显示在锁屏、控制中心或外接设备上。

「设置 → 播放 → 播放页歌词」可关闭预览或选择 1 至 5 行，默认 3 行，仅保存在本机。没有歌词时收起预览，紧凑屏幕和大字号会按可用空间减少行数。关闭预览后仍可点封面查看完整歌词。

「设置 → 播放 → 锁屏歌词」默认关闭，仅保存在本机。开启后，当前歌词占用系统媒体的歌手栏，控制中心和部分车载设备也可能显示这行歌词。没有同步歌词或尚未到第一句时会显示歌手名。关闭开关可立即恢复歌手名。

## Building an Unsigned IPA

```bash
# Optional: bake a default server URL at build time
ENJOYMUSIC_API_BASE_URL="https://your-server.example/enjoy-music" ./scripts/build-ipa.sh 1.0.0
```

Or run the **Build Unsigned iOS IPA** GitHub Actions workflow directly (configure optional repository secret `ENJOYMUSIC_API_BASE_URL` if you want the server URL pre-filled; otherwise enter your server URL on the login screen).

## 界面预览与性能检查

推送到 `codex/ios-*` 分支会运行 **iOS preview**。该工作流不配置服务器地址，不写入 Release，构建产物保留 7 天。下载 `EnjoyMusic-preview-*` 后解压，得到需要自行签名的测试 IPA。正式发布仍使用原有的 **Build Unsigned iOS IPA**。

预览工作流在单独的模拟器工程副本中使用演示数据，运行手势和歌词时间轴测试，生成启动页、推荐、发现、音乐库、设置和播放页截图。默认覆盖空库、大字号、横屏推荐、深浅外观和播放页重新打开。截图入口不会进入 IPA。在装有 Xcode 26 和 iPhone 模拟器的 Mac 上可以运行 `bash scripts/simulator-gallery.sh`，输出在 `build/gallery/screens/`。

运行收藏查询基准测试需要 Swift 6。

```bash
mkdir -p build
swiftc -swift-version 6 -O EnjoyMusic/Core/Models.swift scripts/FavoriteBenchmark.swift -o build/favorites
build/favorites
```

测试在 50、500 和 1,500 首收藏中各查询 1,000 次，对照原先的线性查找，包含一次索引构建，逐项核对结果。此项耗时不代表启动、首播或界面帧率。

真机回归时，在相同机型和系统上对比 Release 包。分别记录冷启动、点击播放到出声、快速切歌及滚动长列表时的卡顿和内存峰值。区分缓存命中和未命中。检查切换歌词、拖动进度、横屏、切歌、收起再展开、滚动位置恢复、后台播放和锁屏封面。关闭缓存后重新启动，确认设置仍显示关闭。

## 播放设备与音效

播放页右上角的设备按钮可以选择音频输出、遥控同账号的在线设备，或点设备旁的箭头接续播放。接续前的队列在本次运行期间可用回转箭头恢复，恢复后暂停。设置页只管理登录会话。

播放队列按本机和账号隔离。列表变化时更新本机文件，切歌更新下标，进度单独保存。接续时只发送歌曲 ID、模式、顺序、下标和进度，本机重新获取播放授权。后台挂起或断网会影响响应。

十段均衡器默认关闭，参数保存在本机。支持单声道和立体声浮点 PCM，提升频段时会留出音量余量。不支持的音频格式走原播放路径。

## 可选平台

默认工程支持 Mac Catalyst。小组件和车载界面使用单独生成的工程，保留标准包的单应用签名流程。安装 XcodeGen 后在仓库根目录执行以下命令，可单独保留其中一个选项。

```sh
python3 scripts/platforms.py --widget --carplay
open build/platforms/Listening.xcodeproj
```

小组件只提供播放入口，账号和播放数据由应用处理。上机前需要为扩展配置签名，车载应用需获得 Apple 的 CarPlay 音频授权。

### Mac Catalyst

推送 main 时，发布工作流会将通用版 `EnjoyMusic-Mac.dmg` 与 iOS 安装包放到同一 Release。支持 Apple 芯片和 Intel。将应用拖入「应用程序」，在登录页的服务器设置中填写自己的服务地址。当前使用临时签名，未通过 Apple 公证，适合自行测试。在本机可用 `bash scripts/build-mac.sh 1.1.68 1` 构建。

只发布 Mac 版时，手动运行 Build Unsigned iOS IPA 工作流，填写新版本号并勾选 `mac_only`。独立版本使用 `mac-v<版本号>` 标签，不改动已有 IPA 和 iOS 更新源。

Mac 版采用独立的桌面布局。推荐页的精选专辑打开详情，私人漫游直接开始播放。音乐库提供封面和列表两种密度，歌曲可用右键安排下一首。侧栏和播放条在系统支持时使用原生液态玻璃，降低透明度时使用实色背景。

- 侧栏可手动折叠，偏好保存在本机。扣除右侧队列后的可用宽度不足 900 点时自动收窄，放大窗口后恢复。窗口不足 1020 点时队列以浮层打开。
- 播放条单独占用底部空间。点歌曲直接起播，点封面进入播放页，按 Esc 收起。拖动进度只预览时间，松开后定位。音量独立于系统，保留在本机。
- 右侧队列与全屏播放页共享同一份本地播放顺序。可以拖动排序、切换播放模式、移除歌曲。展开队列时浏览页保持挂载。

| 快捷键 | 操作 |
| --- | --- |
| ⌘1、⌘2、⌘3 | 推荐、发现、音乐库 |
| ⌘F | 进入发现并聚焦搜索框 |
| ⌘, | 设置 |
| ⌘J | 在浏览页打开或收起队列 |
| ⇧⌘P | 播放或暂停 |
| ⌥⌘←、⌥⌘→ | 上一首、下一首 |

可手动运行 Mac window audit 工作流。它在临时工程中加载演示数据，生成宽窄窗口、深色外观、播放页和独立面板的内容截图。截图不包含系统窗口边框，玻璃材质以实际设备为准。
