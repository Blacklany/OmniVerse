# ios/Frameworks

`NodeMobile.xcframework`（nodejs-mobile v18.20.4，CatPawOpen 内嵌 Node.js）
不进 git，由 CI 在构建前下载解压到本目录
（见 `.github/workflows/build-ipa-intel.yml` 的
"Fetch NodeMobile.xcframework" 步骤）。

本地用 Xcode 构建前需手动放一份：从
https://github.com/nodejs-mobile/nodejs-mobile/releases/tag/v18.20.4
下载 iOS zip，解出 `NodeMobile.xcframework` 放到本目录下
（即 `ios/Frameworks/NodeMobile.xcframework`），
Runner target 已配置链接 + Embed。
