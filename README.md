# 随译（TransMobile）

iPhone / Mac 上的极简翻译 + 查词工具：纯黑底、点阵字体、老电视 CRT 质感，译文带手绘语法标注。

![翻译与手绘语法标注](docs/screenshots/translation.png)

*中译英 + 四色手绘标注：琥珀=引导词，绿圈=谓语动词，紫框=非谓语，浅蓝下划线=介词短语*

![查词](docs/screenshots/word-card.png)

*查词：音标、大白话释义、口语例句，例句里同样带语法标注*

## 功能

- **打字即搜**：打开就是打字画布（绿色星形光标），停止输入约 0.6 秒自动出结果
- **词 / 句自动分流**：一个词 → 词典结果（音标 / 释义 / 例句）；一句话 → 地道口语翻译
- **发音**：点词卡里的单词或音标即可朗读（`Services/SpeechService.swift`）
- **语法标注**：译文里的引导词、谓语动词、非谓语、介词短语用四种手绘笔触标出来
- **点词无限查词**：译文/例句里点任意英文词，下方追加该词解释，还能继续嵌套
- **下拉复制**：从顶部下拉，复制当前英文结果，译文跑一遍字符波纹
- **长按退格**：按住约半秒清空全部输入
- **自动清空**：退出 App 后输入内容自动清除，下次打开是干净页面
- **失败可重试**：网络/接口失败显示错误卡，点一下重试；超时、断网、5xx 会自动重试一次

## 好看是怎么做出来的

### 1. 两套点阵字体，按真实字体度量排版

- 中文/混排：缝合像素 [Fusion Pixel 12px Mono](https://github.com/TakWolf/fusion-pixel-font)（OFL）
- 纯英文：IBM VGA 8x16 的 PxPlus 版（作者 VileR，CC BY-SA 4.0，见 `Fonts/LICENSE-PxPlus_IBM_VGA_8x16.txt`）
- 两套字体在 16/22/32pt 下的 advance 都是 0.5em，切换字体不会改变断行位置
- 标注几何不用 `fontSize` 猜：从 `UIFont` / `NSFont` 取真实的 `ascender` / `descender`，基线从 TextKit 的 `location(forGlyphAt:)` 拿（`Models/GrammarSegments.swift`）

### 2. CRT 玻璃层（SwiftUI Canvas + 模糊）

- **扫描线**：300 线、厚度 0.68、强度 0.6，以每秒 0.8 的速度向上滚动；叠加一层用哈希随机漫步产生的慢速明暗抖动（`Views/Components.swift` 的 `TVScanlines`）
- **暗角**：8pt 像素块做径向暗化，内圈 0.62、边缘强度 0.38，不做平滑渐变，保持像素感（`CRTVignette`）
- **文字辉光**：文字下方叠一层 1.2pt 模糊、25% 不透明的拷贝，只保留磷光辉光，不做彩色描边（`CRTTextEffect`）
- 图层顺序固定为：背景 → 输入/结果 → 扫描线 → 暗角，保证文字始终在玻璃后面

### 3. 手绘语法标注（rough.js / rough-notation 原版算法）

四种笔触，全部在 `Canvas` 里用路径画，不是贴图：

| 语法成分 | 视觉 | 颜色 |
| --- | --- | --- |
| 引导词 / 关系词 | 荧光笔色块 | 琥珀 `#FFC107` |
| 谓语动词 | 手绘双圈椭圆 | 鱿鱼绿 `#66FF88` |
| 非谓语 | 手绘方框 | 亮紫 `#D8B4FE` |
| 介词短语 | 手绘下划线 | 浅蓝 `#9CDCFE` |

关键实现（`Views/Components.swift`）：

- **稳定随机**：`RoughRNG` 是带种子的 LCG（`seed = order * 131 + 17`），同一条标注每次重绘笔触一致，不会闪
- **直线**：移植 rough.js 的 `_line`（中点位移 + bowing + `maxRandomnessOffset = 2`），默认画两笔（`_doubleLine`），形成手绘双线
- **椭圆**：移植 `generateEllipseParams` / `_computeEllipsePoints` / `_curve`（curveTightness = 0、5% 半径随机），两条曲线叠加；路径末尾 `closeSubpath()` 显式收口，避免右侧出现竖缝
- **荧光笔**：rough-notation 的做法——roughness 3 的粗线穿过字中线，线宽约等于整个字高（ascent + descent），两笔一来一回，琥珀色 30% 透明度
- **下划线**：两笔、浅蓝，落在降部之下，`g/y/p` 的尾巴不会被穿过
- **笔触粗细**随字号缩放（1.5–2.0pt），22pt 例句和 32pt 译文看起来一样重

**排版细节，决定“像不像手写”**：

- 每条标注按行拆成 `GrammarSegment`，横向用 TextKit 的 `boundingRect`，纵向用基线和字体度量
- 画布上下留 8–10pt、左右留 12pt；左右空间用背景的负 padding 借出来，文字排版宽度不变
- 跨行的方框会“开口”：第一段不画右边、最后一段不画左边、中间段只画上下边（`fragmentIndex` / `fragmentCount`），看起来是一条框被换行打断，而不是两个独立的框
- 揭示动画按模型返回顺序一条条画：每条标注有自己的时间槽，从自己的左端向右揭开；裁剪右侧多留 22pt，因为椭圆的半径随机 + 笔触抖动最多能比字框多出近 20pt

### 4. 乱码解码与复制波纹

- **新增文字**：逐字解码——从第一个变化的字符开始，每个字符乱码 2 帧后落定（33ms/帧）
- **修改文字**：徽章式洗牌——所有变化字符同时乱码 12 步 × 35ms，然后一起落定
- **字符位置**：用 TextKit 把每个字符排到 `(x, y)`，和 `Text` 的实际排版一致；未变化的字符原地不动
- **下拉复制**：随机选一个非空格字符作为“石子落水点”，波纹以 380pt/s 做 360° 扩散，波前 34pt 宽的环带里字符乱码；` Copied!` 后缀跟着波前逐字长出来，最后撒 6 颗像素星屑
- **语义**：已经复制过的译文保持紫色，直到出现新译文才恢复白色

## 标注准确性

模型负责“标什么”，代码负责“标得对不对”。提示词规则在 `Services/DeepSeekService.swift`，代码兜底在 `Models/GrammarSegments.swift`：

- 同一个词出现两次时，按模型返回顺序用游标定位，第二处不会被漏掉
- 引导词整段误标时裁成开头那个词（`who you met` → `who`）
- 介词短语必须以介词开头，`me`、`last year` 这类误标直接丢弃
- `want / have / try … + to + 动词` 判为不定式，不当介词短语；`walk to work` 仍是介词短语
- 嵌套只留最外层：介词套介词、非谓语套非谓语；介词里的 `after` 不再当引导词；非谓语里的介词短语不再画线
- 谓语动词误带主语时剥掉（`I am sitting` → `am sitting`）；`I'm / he's` 缩写整体保留；模型只给 `'s` 时扩到前一个词（`it's`）
- 弯引号统一、大小写回退、同位置重复标注去重

验证方式：

- 23 个离线单测（`TransMobileTests/`），覆盖重复词、嵌套、缩写、`to` 不定式、换行分段、JSON 解析
- `scripts/grammar_eval.py`：26 句中文语料跑真实 API，检查每条标注是否都能在译文里找到。最近一次 26 句全部成功、0 条找不到原文

## 网络状态与缓存

- 请求失败不会一直转圈：进入 `.failed` 状态，显示错误卡和 `[ 点按重试 ]`
- 超时、断网、5xx、429 自动重试一次；有旧译文时保持旧结果
- 翻译 / 查词各有 64 条 LRU 缓存，改一个字再改回来不用重新请求
- 模型偶尔把 JSON 包在 ``` 或说明文字里：`Models/JSONPayload.swift` 会剥出最外层 `{...}`；解析失败再重试一次，避免把整段 JSON 当译文

## 工程结构

```
TransMobile/
  TransMobileApp.swift       App 入口 / RootView / CRT 图层
  Theme.swift                配色、两套点阵字体注册
  Views/
    SearchView.swift         编辑器、搜索状态、乱码解码、词卡、例句
    Components.swift         扫描线、暗角、文字辉光、手绘标注、加载动画
    TerminalInput.swift      星形光标输入框（Mac 用 NSTextView）
  Models/
    GrammarSegments.swift    标注解析（字符范围）+ TextKit 行几何
    JSONPayload.swift        从模型输出里剥 JSON
    TranslationResult.swift / DictionaryResult.swift
  Services/
    DeepSeekService.swift    翻译/查词提示词、API、LRU 缓存
    LanguageDetect.swift     词/句分流、中英日判断
    AppConfig.swift          内置 Key / Keychain 覆盖
    SpeechService.swift      发音
TransMobileTests/            标注解析 + JSON 解析单测
scripts/                     像素图、语法语料评测、演示视频
```

## 构建

需要 Xcode 15+、iOS 17 / macOS 14 部署目标。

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

`Services/AppConfig.swift` 中 `defaultAPIKey` 为内置默认 Key；也可在 Keychain 中存 `deepseek_api_key`（service `com.zh.hi.trans.ios`）覆盖。

> ⚠️ 请勿将真实 API Key 提交到公开仓库。

## 脚本

- `scripts/gen_pixels.py` — 像素图标生成
- `scripts/svg_to_png.py` — pixelarticons SVG → PNG 转换
- `scripts/demo_video.swift` — 演示视频程序化生成
- `scripts/grammar_eval.py` — 语法标注语料评测（读 `scripts/grammar_corpus.txt`，调真实 API，检查标注是否都能在译文里找到）

## 致谢与许可

- [Fusion Pixel](https://github.com/TakWolf/fusion-pixel-font)（OFL）
- [The Oldschool PC Font Pack](https://int10h.org/oldschool-pc-fonts/) 的 PxPlus IBM VGA 8x16（作者 VileR，CC BY-SA 4.0）
- 手绘笔触算法移植自 [rough.js](https://roughjs.com/) 与 [rough-notation](https://rough-notation.org/)（均为 MIT）
