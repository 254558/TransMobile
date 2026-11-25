# 随译（TransMobile）

iPhone 上的极简翻译 + 查词工具：黑底白字、点阵字体、老电视 CRT 质感。

## 功能

- **打字即搜**：打开就是打字画布（绿色光标），停止输入 0.6 秒自动出结果
- **词 / 句自动分流**：一个词 → 词典结果（音标 / 释义 / 例句，点红色音标可发音）；一句话 → 口语翻译
- **点词无限查词**：翻译结果里点任意单词，下方缩进追加该词解释；解释里的例句还能继续点词嵌套
- **翻译风格**：面向词汇量少的初学者——只用最基础的常用词、最短的句子，能被听懂、能照着说
- **长按退格**：按住约半秒清空全部输入
- **自动清空**：退出 App 后输入内容自动清除

## 技术

- SwiftUI + AppKit 无关，iOS 17+
- 点阵中文字体：[缝合像素 Fusion Pixel](https://github.com/TakWolf/fusion-pixel-font)（OFL 协议）
- 英文显示字体：[The Oldschool PC Font Pack](https://int10h.org/oldschool-pc-fonts/) 的 `PxPlus IBM VGA 8x16`（作者 VileR，**CC BY-SA 4.0**，许可证见 `Fonts/LICENSE-PxPlus_IBM_VGA_8x16.txt`）
- API：DeepSeek `deepseek-chat`（翻译 / 查词两个提示词见 `Services/DeepSeekService.swift`）
- 老电视效果：Canvas 扫描线 + 像素暗角 + 红绿色差（纯 SwiftUI 实现）
- 工程由 [xcodegen](https://github.com/yonaskolb/XcodeGen) 生成（`project.yml`）

## 构建

```bash
brew install xcodegen
xcodegen generate
open TransMobile.xcodeproj   # 或命令行 xcodebuild
```

## 配置 API Key

`Services/AppConfig.swift` 中 `defaultAPIKey` 为内置默认 Key；也可在 Keychain 中存 `deepseek_api_key`（service `com.zh.hi.trans.ios`）覆盖。

> ⚠️ 请勿将真实 API Key 提交到公开仓库。

## 脚本

- `scripts/gen_pixels.py` — 像素图标生成
- `scripts/svg_to_png.py` — pixelarticons SVG → PNG 转换
- `scripts/demo_video.swift` — 演示视频程序化生成
