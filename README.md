# OmniVerse

影视、音乐、小说、IPTV、中枢五合一的 Flutter iOS App。一个 App 里看片、听歌、看书、看直播，插件和书源都自己加、自己管。

- 显示名：OmniVerse
- Bundle ID：`com.omniverse.omniverse`
- 最低系统：iOS 15.0（iPhone / iPad 通用）
- 交付形式：未签名 IPA，需要用自己的证书签名后安装（LCSign、AltStore、SideStore 等均可）
- 当前版本：v1.2.0（见 [Releases](https://github.com/Blacklany/OmniVerse/releases)）

> 书架、书源、IPTV、歌单初始为空，按各页引导添加自己的内容即可。

## 功能

### 🎬 影视

- **Stremio 插件**：默认内置 Cinemeta（片库/详情）、OpenSubtitles v3（字幕）、Torrentio（种子流），可在统一插件中心添加、启用/切换、删除、恢复默认。
- **P2P 边下边播**：Torrentio 未配 debrid 时返回种子流，App 内置 libtorrent 引擎边下边播（mpv 解码，MKV/x265 可播），也可复制 magnet 到外部工具。
- **debrid 直链**：在 torrentio.strem.fun/configure 配好 RealDebrid/TorBox 等后，把生成的 manifest 链接加进插件中心，带直链的流直接播放。
- **字幕中英双搜**：中文片名、英文原名都能搜到字幕，结果按简体/繁体/双语/English 分组带条数切换；默认自动选简体中文，没中文时明说并默认英文；也可手动输入英文原名或 IMDb 编号重试。播放页字幕面板可选轨、关闭、粘贴 SRT/VTT 链接导入，支持字号、偏移与双语。
- **搜索渐进显示**：影视页输入即搜不用回车，结果到一批显一批不被最慢的插件拖住，重复搜走缓存秒显。
- **TVBox 配置兼容**：采集站 type0（XML）/ type1、type4（JSON，含 T4 ext 传递）、drpy JS 站点 type3（系统 JavaScriptCore 沙箱运行规则，分类/推荐/搜索/详情/播放 lazy 解析全链路，引擎与规则按配置 api/ext 拉取并缓存 12 小时，可手动更新规则）、JSON 解析、lives 直播导入 IPTV、多仓（urls）选择；加密配置自动识别解码（Base64、标记格式、hex、Base64+gzip）；配置里的注释（JSONC）、尾随逗号、中文域名（自动转 Punycode）都能容忍导入。
- 继续观看、收藏、倍速、横屏播放。

### 🎵 音乐

- **内置音源**：酷我 + 网易云，搜歌、播放、同步歌词；一源失败自动严格匹配（歌名+歌手）切另一源兜底。
- **四源排行榜**：Apple Music 热门 / 网易云热歌 / QQ音乐热歌 / 酷狗 TOP500，点歌匹配酷我/网易云播放。
- **音质自动选择**：自动（默认，无损 FLAC→320k→192k→128k 降档）/ 无损 / 320k / 192k / 128k，实际音质如实标注，播放中切换保进度。
- **下载与已下载列表**：下载保存到 App 文档目录（「文件」App → 我的 iPhone → OmniVerse → OmniVerseMusic 可见），音乐页「已下载」列表可离线播放、分享、单删、清空；旧版本下载的文件也会自动扫出来。
- **Eclipse 插件**：添加 Eclipse Addon（manifest 链接），在 App 内搜索播放；链接大小写、周围文字容错。
- **8SPINE 模块**：可识别导入单个 `.8spine`、单个 `.js` 与模块源 index.json（见「已知限制」）。
- 歌单导入（网易云公开歌单链接、文本/M3U/CSV/JSON）、自动下一曲、循环/随机、后台播放、迷你播放条（只在音乐页显示，可隐藏）。

### 📚 小说

- **Legado 书源**：JSON/订阅 URL 导入，导入即启用；跨源并发搜索、结果先到先显示、精确书名排前、同书多源去重、逐源失败原因可见。
- **排行榜**：起点月票榜/畅销榜、纵横月票榜，点书走已导入书源跨源搜索打开。
- 目录正序/倒序切换（记住选择）、书架可删除、阅读进度、换源（保留章节位置）、系统 TTS 听书。

### 📺 IPTV

- M3U / TXT 直播源、Xtream、EPG 节目单导入，TVBox 配置的 lives 也可导入。
- 频道竖直列表 / 双列网格一键切换并记住选择，频道搜索、分组、收藏、测速。
- 竖屏完整画面不裁切，可切填充/适应。

### 🧭 中枢

- 使用统计按真实使用累计（听歌分钟、观影小时、已读章节）。
- 跨媒体最近继续（同歌多源去重）。
- JSON 备份导出/导入、WebDAV 上传/下载（密码不保存）、全局搜索。

所有插件、音源、书源、IPTV 订阅、TVBox 配置都可删除，默认项可一键恢复。

## 已知限制

诚实标注，不装能用：

- **TVBox Python / JAR 爬虫站在 iOS 上没有运行时，不支持**，不会下载执行 jar/py，界面会明确标注。JS 站点在沙箱中运行（无文件访问、网络走宿主桥、超时熔断）；parse=1 需嗅探的播放地址仍需配置里的 type1 JSON 解析，iOS 无 WebView 嗅探。
- **8SPINE 加密模块（8SM1 编码）解码待支持**：能识别导入并管理，但暂时不能用它们搜歌，播放请用内置酷我/网易云或 Eclipse 插件。
- **Spotify 官方排行榜未接**（需要 OAuth 授权），音乐排行榜为 Apple / 网易云 / QQ / 酷狗四源。
- 小说排行榜只提供榜单，阅读走你自己导入的书源，不提供付费正文。
- P2P 下片速度取决于种子做种情况；无做种的源播不了，可复制 magnet 或配 debrid。

## 构建

GitHub Actions 自动构建：

- `validate.yml`：Ubuntu 上 `flutter analyze` + 全部测试。
- `build-ipa-intel.yml`：macos-26-intel 上构建未签名 IPA（artifact 下载后自签安装），构建时自动验证 libtorrent 原生符号已打进包。

本地构建（需要 Mac + Xcode）：

```bash
flutter pub get
cd ios && pod install && cd ..
flutter analyze
flutter test
flutter build ios --release --no-codesign
```

## 截图

<!-- TODO: 影视 / 音乐 / 小说 / IPTV / 中枢截图 -->

## 说明

本项目为个人自用工具，App 本身不提供任何影视、音乐、小说、直播内容，所有内容来自用户自行添加的插件、书源与订阅。请遵守当地法律法规与各内容源的服务条款。
