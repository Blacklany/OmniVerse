# OmniVerse · 星幕全能影音 (iOS / Flutter)

集 **影视（Netflix 风格 + Stremio 插件 + 中文字幕库）**、**音乐（Eclipse / SpotiFLAC / 8SPINE 插件生态 + Spotify / Apple Music / Tidal 三套 UI + 10 平台歌单导入）**、**小说（Legado 阅读 3.0 书源 + 内置 TTS 听书）** 与 **IPTV（M3U/Xtream/EPG）** 于一体的跨媒体影音中心。

## 功能概览

1. **影视中心 (`lib/features/movies/`)**
   - Netflix 风格全屏 Hero 海报、Top 10 榜单、继续观看进度轨、分类标签筛选
   - **Stremio Addon Protocol v3** 完整客户端：支持 `manifest.json` 安装、`catalog`、`stream`、`subtitles`
   - **在线中文字幕库聚合**：内置 OpenSubtitles v3 (Stremio)、Assrt 射手网(伪)、SubDL、Zimuku、SubHD；支持简繁/双语优先、SRT/WebVTT 解析、字号与 ±5s 时间轴微调
   - 自定义播放器：弹幕开关、倍速、线路切换、锁屏保护

2. **音乐中心 (`lib/features/music/`)**
   - 一键切换三套真实差异化 UI 风格：**Spotify** / **Apple Music** / **Tidal**
   - 兼容 **Eclipse Addon HTTP 协议**（`manifest.json` / `search` / `stream` / `settings` UI 动态渲染）、**SpotiFLAC 扩展仓库**（`.spotiflac-ext` / `registry.json` 与健康测速）及 **8SPINE 风格** 自建媒体库（Subsonic / Navidrome / Jellyfin / Plex）
   - **跨平台歌单导入**：支持 QQ音乐、网易云音乐、Tidal、Spotify、酷我、酷狗、Apple Music、YouTube Music、波点音乐、汽水音乐，以及 M3U8 / CSV / JSON / 纯文本批量解析与置信度匹配
   - 全屏播放器：同步双语歌词、Hi-Res/FLAC 规格徽章、**10 段均衡器**、睡眠定时

3. **小说与听书 (`lib/features/novels/`)**
   - 兼容 **Legado (阅读 3.0)** JSON 书源（支持 URL 订阅、粘贴 JSON、CSS 选择器规则提取、`replaceRegex` 正文净化）
   - 沉浸式阅读器：5 套护眼主题、字号/行距、自动平滑滚屏、目录抽屉
   - **内置 TTS 听书**：基于 `flutter_tts`（iOS 调用原生 `AVSpeechSynthesizer`），支持段落高亮、语速切换、自动下一章、长按任意段落起播与定时关闭

4. **IPTV 电视墙 (`lib/features/iptv/`)**
   - 黑曜石直播风格：正在播出 Hero 卡片、分组筛选、频道收藏、延迟测速、EPG 节目单与实时进度条
   - 支持 **M3U / M3U8** 链接或文本粘贴、**Xtream Codes** 服务器登录与 **XMLTV EPG** 地址

5. **中枢与创意附加功能 (`lib/features/hub/`)**
   - 8SPINE Rewind 风格「跨媒体时光机」统计卡片
   - 全局跨媒体统一搜索 & 跨页面悬浮迷你播放器（音乐 / 听书双模切换）
   - 离线缓存队列 & **WebDAV / JSON 一键备份恢复中心**

## 编译为 iOS IPA

由于 `.ipa` 必须在 **macOS + Xcode** 环境下构建：

### 方式一：GitHub Actions 自动云编译（推荐，无需 Mac）
1. 将本工程推送到你的 GitHub 仓库。
2. 打开仓库 → **Actions** → 选择 **Build Unsigned iOS IPA** → 点击 **Run workflow**。
3. 等待构建完成后，下载 artifact **`OmniVerse-unsigned-ipa`** 解压得到 `OmniVerse-unsigned.ipa`。
4. 使用 **AltStore / SideStore / Sideloadly / TrollStore / Feather** 侧载安装到 iPhone。

### 方式二：在 macOS 本地编译
```bash
flutter pub get
flutter build ios --release --no-codesign
mkdir -p build/ipa/Payload
cp -r build/ios/iphoneos/Runner.app build/ipa/Payload/
(cd build/ipa && zip -qr OmniVerse-unsigned.ipa Payload)
```
