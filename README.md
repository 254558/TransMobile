# 随译（TransMobile）

iPhone / Mac 上的极简翻译 + 查词工具：纯黑底、点阵字体、老电视 CRT 质感。
句子翻译在设备端本地完成（MLX 跑小型开源模型），离线可用、零 API 费；查词走 DeepSeek。

> 历史版本：语法标注（手绘荧光笔/圈/框/下划线）保存在 [`grammar-demo`](https://github.com/254558/TransMobile/tree/grammar-demo) 分支，仅供演示，日常使用请用 main。

![翻译](docs/screenshots/translation.png)

*中译英：打字即搜，译文以乱码解码动画落定*

![查词](docs/screenshots/word-card.png)

*查词：音标、大白话释义、口语例句*

## 功能

- **打字即搜**：打开就是打字画布（绿色星形光标），停止输入约 0.6 秒自动出结果
- **词 / 句自动分流**：一个词 → 词典结果（音标 / 释义 / 例句）；一句话 → 本地模型翻译
- **设备端翻译**：MLX 跑量化小模型，离线可用、不花 API 费；模型首次使用时自动下载
- **发音**：点词卡里的单词或音标即可朗读
- **点词无限查词**：译文/例句里点任意英文词，下方追加该词解释，还能继续嵌套（走 DeepSeek）
- **下拉复制**：从顶部下拉，复制当前英文结果，译文跑一遍字符波纹
- **长按退格**：按住约半秒清空全部输入
- **自动清空**：退出 App 后输入内容自动清除，下次打开是干净页面
- **失败可重试**：网络/接口失败显示错误卡，点一下重试；超时、断网、5xx 会自动重试一次

## 好看是怎么做出来的

### 1. 两套点阵字体，按真实字体度量排版

- 中文/混排：缝合像素 [Fusion Pixel 12px Mono](https://github.com/TakWolf/fusion-pixel-font)（OFL）
- 纯英文：IBM VGA 8x16 的 PxPlus 版（作者 VileR，CC BY-SA 4.0，见 `Fonts/LICENSE-PxPlus_IBM_VGA_8x16.txt`）
- 两套字体在 16/22/32pt 下的 advance 都是 0.5em，切换字体不会改变断行位置
- 波纹的字符坐标也用 TextKit 按同一字体排版，和 `Text` 的实际显示一致

### 2. CRT 玻璃层（SwiftUI Canvas + 模糊）

- **扫描线**：300 线、厚度 0.68、强度 0.6，以每秒 0.8 的速度向上滚动；叠加一层用哈希随机漫步产生的慢速明暗抖动（`Views/Components.swift` 的 `TVScanlines`）
- **暗角**：8pt 像素块做径向暗化，内圈 0.62、边缘强度 0.38，不做平滑渐变，保持像素感（`CRTVignette`）
- **文字辉光**：文字下方叠一层 1.2pt 模糊、25% 不透明的拷贝，只保留磷光辉光，不做彩色描边（`CRTTextEffect`）
- 图层顺序固定为：背景 → 输入/结果 → 扫描线 → 暗角，保证文字始终在玻璃后面

### 3. 乱码解码与复制波纹

- **新增文字**：逐字解码——从第一个变化的字符开始，每个字符乱码 2 帧后落定（33ms/帧）
- **修改文字**：徽章式洗牌——所有变化字符同时乱码 12 步 × 35ms，然后一起落定
- **字符位置**：用 TextKit 把每个字符排到 `(x, y)`，和 `Text` 的实际排版一致；未变化的字符原地不动
- **下拉复制**：随机选一个非空格字符作为"石子落水点"，波纹以 380pt/s 做 360° 扩散，波前 34pt 宽的环带里字符乱码（点阵波形字符池）；` Copied!` 后缀跟着波前逐字长出来，最后撒 6 颗像素星屑
- **语义**：已经复制过的译文保持紫色，直到出现新译文才恢复白色

## 本地翻译模型

| 设备 | 默认模型 | 体积 |
| --- | --- | --- |
| iPhone 16（16GB 内存机型） | `mlx-community/Qwen3-4B-Instruct-2507-4bit` | ~2.4GB |

- iPhone 端启用了 Increased Memory Limit entitlement 才能装载 2.4GB 权重
- 依赖 [mlx-swift-examples](https://github.com/ml-explore/mlx-swift-examples)（SPM，revision 2.29.1），推理在设备 GPU 上完成
- 模型在第一次翻译时自动下载（`Services/LocalTranslationService.swift`），优先走 `hf-mirror.com` 镜像、失败回退官方 HF；下载后存系统缓存目录，之后离线可用
- 可用 defaults 覆盖模型：`defaults write com.zh.hi.trans.mac localModelRepo "mlx-community/<模型名>"`

## 离线查词词库

App 内置 [ECDICT](https://github.com/skywind3000/ECDICT) 精简词库（3.7 万常用词，3.2MB SQLite，含音标/释义）。
查词优先走 DeepSeek（大白话释义 + 口语例句）；请求失败（断网/接口错误）时自动落到内置词库，iPhone / Mac 都可用，Mac 还会再补一层系统自带词典。
- 生成参数：temperature 0.2、repetitionPenalty 1.05、maxTokens 320；输出会剥掉 `<think>` 块和包裹引号
- 查词仍走 DeepSeek API（大白话释义 + 口语例句需要大模型；本地 1.5B 撑不起这个质量）

## 网络状态与缓存

- 请求失败不会一直转圈：进入 `.failed` 状态，显示错误卡和 `[ 点按重试 ]`
- 超时、断网、5xx、429 自动重试一次；有旧译文时保持旧结果
- 查词有 64 条 LRU 缓存，本地翻译有 16 条 LRU 缓存，改一个字再改回来不用重新推理
- 模型偶尔把 JSON 包在 ``` 或说明文字里：`Models/JSONPayload.swift` 会剥出最外层 `{...}`；解析失败再重试一次

## 工程结构

```
TransMobile/
  TransMobileApp.swift       App 入口 / RootView / CRT 图层
  Theme.swift                配色、两套点阵字体注册
  Views/
    SearchView.swift         编辑器、搜索状态、乱码解码、词卡
    Components.swift         扫描线、暗角、文字辉光、加载动画
    TerminalInput.swift      星形光标输入框（Mac 用 NSTextView）
  Models/
    JSONPayload.swift        从模型输出里剥 JSON
    TranslationResult.swift / DictionaryResult.swift
  Services/
    LocalTranslationService.swift  设备端翻译（MLX）
    OfflineDictionary.swift  查词离线兜底（ECDICT + 系统词典）
    ECDICTStore.swift        内置词库查询（SQLite）
    DeepSeekService.swift    查词提示词、API、LRU 缓存
    LanguageDetect.swift     词/句分流、中英日判断
    AppConfig.swift          内置 Key / Keychain 覆盖
    SpeechService.swift      发音
TransMobile/Resources/       ecdict-mini.sqlite 离线词库
TransMobileTests/            JSON 解析等离线单测
scripts/                     像素图、词库构建、演示视频
```

## 构建

需要 Xcode 15+、iOS 17 / macOS 14 部署目标，Apple Silicon 设备。

```bash
brew install xcodegen
xcodegen generate                # 增删文件后必须重新生成
open TransMobile.xcodeproj       # 或命令行 xcodebuild
```

两个 App target：`TransMobile`（iOS）、`TransMac`（macOS，产品名「随译」）。

## 测试

```bash
xcodegen generate
xcodebuild test -project TransMobile.xcodeproj \
  -scheme TransMobileTests -destination 'platform=macOS'
```

## 配置 API Key

查词用 DeepSeek API。`Services/AppConfig.swift` 中 `defaultAPIKey` 为内置默认 Key；也可在 Keychain 中存 `deepseek_api_key`（service `com.zh.hi.trans.ios`）覆盖。

> ⚠️ 请勿将真实 API Key 提交到公开仓库。

## 脚本

- `scripts/gen_pixels.py` — 像素图标生成
- `scripts/svg_to_png.py` — pixelarticons SVG → PNG 转换
- `scripts/demo_video.swift` — 演示视频程序化生成
- `scripts/build_ecdict_mini.py` — 从 ECDICT 完整 CSV 构建内置精简词库

## 致谢与许可

- [Fusion Pixel](https://github.com/TakWolf/fusion-pixel-font)（OFL）
- [The Oldschool PC Font Pack](https://int10h.org/oldschool-pc-fonts/) 的 PxPlus IBM VGA 8x16（作者 VileR，CC BY-SA 4.0）
- [mlx-swift-examples](https://github.com/ml-explore/mlx-swift-examples)（MIT）
- 乱码解码效果参考 vercel-ship / ascii-glitch 的前端实现
