# OmniVerse (iOS / Flutter)

跨媒体影音中心：影视（Stremio 插件）、音乐（内置酷我/网易云 + Eclipse 插件）、小说（Legado 书源 + 系统语音听书）、IPTV（M3U/Xtream/EPG）。App 显示名与包名为纯英文 **OmniVerse**，Bundle ID `com.omniverse.omniverse`，最低 iOS 15。

## v1.0.1 说明

- 无任何示例/演示内容、无弹幕：书架、书源、IPTV、歌单初始为空，按各页引导添加；从 v1.0.0 升级会自动清理旧示例数据，保留用户自己添加的内容。
- 默认影视插件：Cinemeta（片库/详情）、OpenSubtitles v3（字幕）、Torrentio（种子流）。Torrentio 未配 debrid 时返回 infoHash 种子流（可复制 magnet）；在 torrentio.strem.fun/configure 配 RealDebrid/TorBox 等后，把生成的 manifest 链接添加到插件中心，带直链的流可直接播放。MKV/x265 等格式受 iOS AVPlayer 限制，可能无法播放。
- 音乐内置酷我与网易云音源（搜索、播放、歌词，酷我失败自动严格匹配网易云兜底）；可另加 Eclipse 插件，SpotiFLAC registry 可识别但其脚本扩展不在 App 内执行。
- 所有插件/音源/书源/IPTV 订阅都可删除（确认弹窗，重启不恢复）；默认插件与内置音源可一键恢复。
- 歌单导入：网易云公开歌单链接、文本/M3U/CSV/JSON，导入后匹配酷我/网易云播放；其他平台链接不造假结果，请粘贴歌单文本。
- 小说：Legado JSON/订阅 URL 导入、跨源搜索、目录/正文、系统 TTS 听书；含 JS 规则的书源可能无法解析。
- 中枢统计从 0 按真实使用累计；JSON 备份导出/导入与 WebDAV 上传/下载（密码不保存）。

## 构建

GitHub Actions：`validate.yml`（Ubuntu，analyze + test）与 `build-ipa-intel.yml`（macos-26-intel，未签名 IPA）。下载 artifact 后用自己的证书签名安装。

```bash
flutter pub get
flutter analyze
flutter test
flutter build ios --release --no-codesign
```
