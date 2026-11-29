# 随译（TransMobile）

iPhone / Mac 上的极简翻译 + 查词工具：纯黑底、点阵字体、老电视 CRT 质感。
**翻译完全在设备端运行，日常查词也走内置词库——不联网、不花 API 费。**

![翻译](docs/screenshots/translation.png)

*中译英：打字即搜，等待时乱码闪烁，结果到达后逐字解码*

![查词](docs/screenshots/word-card.png)

*查词：音标、释义、口语例句*

## 功能

- **打字即搜**：打开就是打字画布（绿色星形光标），停止输入约 0.35 秒自动出结果
- **打字即响应**：每敲一个字，结果区立刻显示等长的乱码占位（徽章洗牌进场），绝无“没反应”的空窗
- **完全本地翻译**：MLX 跑 4B 量化模型，离线可用、零费用；模型首次使用时自动下载
- **本地查词**：内置 3.7 万常用词离线词库；词库未收录的生僻词才联网查 DeepSeek（可选）
- **发音**：点词卡里的单词或音标即可朗读
- **点词无限查词**：译文/例句里点任意英文词，下方追加该词解释，还能继续嵌套
- **下拉复制**：从顶部下拉，复制当前英文结果，译文跑一遍字符波纹
- **长按退格**：按住约半秒清空全部输入
- **自动清空**：退出 App 后输入内容自动清除，下次打开是干净页面

## 完全离线是怎么做到的

### 翻译：设备端 MLX

| 设备 | 默认模型 | 体积 |
| --- | --- | --- |
| iPhone 16（16GB 内存机型） | `mlx-community/Qwen3-4B-Instruct-2507-4bit` | ~2.4GB |
| Mac | 同款 | ~2.4GB |

- 依赖 [mlx-swift-examples](https://github.com/ml-explore/mlx-swift-examples)（SPM，revision 2.29.1），推理跑在设备 GPU 上
- **首次使用自动下载**：优先 `hf-mirror.com` 镜像，失败回退官方 HF；用 background session 下载，锁屏/切后台不会中断
- **持久化缓存**：iOS 存 `Application Support/models/`（系统不会像 Caches 那样清理），并标记不进 iCloud 备份；Mac 存 `Caches/models/`
- **纯离线加载**：下次启动直接读本地权重，不发任何网络请求，2–3 秒就绪
- **预热**：启动 1 秒后、每次回前台，后台静默加载模型，第一句翻译不用等读盘
- **退后台卸载**：释放 ~1GB 权重内存并清 GPU 缓存，避免被系统杀；生成进行中则等生成结束后再卸
- **生成串行化**：同一时间只跑一个生成，且绝不在 token 中途取消（iOS 上中途取消会触发 Metal 断言闪退）；被新输入取代的旧任务自然跑完即丢弃
- 启用 Increased Memory Limit entitlement 以装载 2.4GB 权重
- 实测速度：iPhone 约 36 tok/s，Mac 约 28 tok/s（每次翻译的输入/输出 token 数与耗时都记在日志里）
- 生成参数：temperature 0.2、repetitionPenalty 1.05、maxTokens 320；Qwen3 用 `/no_think` 关闭思考模式，输出会剥掉 `<think>` 块和包裹引号
- 可用 defaults 覆盖模型：`defaults write com.zh.hi.trans.mac localModelRepo "mlx-community/<模型名>"`

### 查词：内置 ECDICT 词库

- [ECDICT](https://github.com/skywind3000/ECDICT) 精简版：3.7 万常用词，SQLite 仅 3.2MB，含音标与中文释义
- 查词顺序：**内置词库 → DeepSeek（仅未收录的生僻词）→ Mac 系统词典 → 错误卡**
- 词库可直接用 `scripts/build_ecdict_mini.py` 从完整 CSV 重建（改词频阈值即可扩充）

## 好看是怎么做出来的

### 1. 两套点阵字体，按真实字体度量排版

- 中文/混排：缝合像素 [Fusion Pixel 12px Mono](https://github.com/TakWolf/fusion-pixel-font)（OFL）
- 纯英文：IBM VGA 8x16 的 PxPlus 版（作者 VileR，CC BY-SA 4.0，见 `Fonts/LICENSE-PxPlus_IBM_VGA_8x16.txt`）
- 两套字体在 16/22/32pt 下的 advance 都是 0.5em，切换字体不会改变断行位置
- 乱码波纹的字符坐标用 TextKit 按同一字体排版，和 `Text` 的实际显示一致

### 2. CRT 玻璃层（SwiftUI Canvas + 模糊）

- **扫描线**：300 线、厚度 0.68、强度 0.6，以每秒 0.8 的速度向上滚动；叠加哈希随机漫步的慢速明暗抖动（15fps，滚动很慢、视觉无差但省一半重绘）
- **暗角**：8pt 像素块做径向暗化，内圈 0.62、边缘强度 0.38，不做平滑渐变，保持像素感
- **文字辉光**：文字下方叠一层 1.2pt 模糊、25% 不透明的拷贝，只保留磷光辉光，不做彩色描边
- 图层顺序固定为：背景 → 输入/结果 → 扫描线 → 暗角
- 开启系统「减弱动态效果」时：扫描线静帧、所有字符动画直接落定

### 3. 打字即乱码 → 等待 → 解码

这是整个 App 的核心动效，分成四个阶段：

1. **输入即响应**：每次输入立刻生成一段与汉字数几乎等长的伪英文乱码（一眼假，不会误导成真译文）
2. **徽章洗牌进场**：乱码不是突然出现，而是全部变化位同时翻滚 13 步 × 55ms（约 715ms）后落定；长度变化时先补齐/截齐再洗牌
3. **等待态：soulwire 噪声闪烁**：洗牌落定后，随机点燃 3–6 个噪声字符（`!<>-_\/[]{}—=+*^?#`），每个存续 2–4 帧、期间 50% 概率换字、到期落回字母，110ms/帧持续翻滚——一眼就能看出「还在解密中」
4. **逐字解码**：真译文到达后，占位乱码按**真译文的排版**逐字符生成（字母随机、空格和标点保持原位），再从第一个差异位开始，每个字符乱码 2 帧后落定（33ms/帧），从左到右扫过

第 4 步的排版保真是关键：解码期间每一行的断行位置和最终译文完全一致，逐字落定时版式纹丝不动，不会出现「单词后面空一大片、乱码被挤到下一行」的跳动。

### 4. 下拉复制波纹

- 随机选一个非空格字符作为「石子落水点」，波纹以 380pt/s 做 360° 扩散，波前 34pt 宽的环带里字符乱码（点阵/制表符字符池，25fps）
- ` Copied!` 后缀跟着波前逐字长出来，最后撒 6 颗像素星屑
- 已经复制过的译文保持紫色，直到出现新译文才恢复白色

## 词 / 句分流

- 一个词 → 词卡（音标 / 词性 / 释义 / 例句）
- 一句话 → 本地模型翻译；中文/日文输入译成英文，其余译成中文
- 中文 ≤4 字且无标点视为词，其余视为句子

## 网络状态与缓存

- 翻译不联网，只受本地模型状态影响；模型下载有实时进度，失败可重试
- 查词：内置词库命中则完全离线；生僻词联网失败时显示错误卡，可点按重试
- 查词有 64 条 LRU 缓存，本地翻译有 16 条 LRU 缓存，改一个字再改回来不用重新推理
- 模型偶尔把 JSON 包在 ``` 或说明文字里：`Models/JSONPayload.swift` 会剥出最外层 `{...}`；解析失败再重试一次

## 工程结构

```
TransMobile/
  TransMobileApp.swift       App 入口 / RootView / CRT 图层
  Theme.swift                配色、两套点阵字体注册
  Views/
    SearchView.swift         编辑器、搜索状态、乱码占位/洗牌/解码、词卡
    Components.swift         扫描线、暗角、文字辉光、点阵加载动画
    TerminalInput.swift      星形光标输入框（Mac 用 NSTextView）
  Models/
    JSONPayload.swift        从模型输出里剥 JSON
    TranslationResult.swift / DictionaryResult.swift
  Services/
    LocalTranslationService.swift  设备端翻译（MLX）
    ECDICTStore.swift              内置词库查询（SQLite）
    OfflineDictionary.swift        查词离线兜底（ECDICT + 系统词典）
    DeepSeekService.swift          生僻词联网查词（可选）
    LanguageDetect.swift           词/句分流、中英日判断
    AppConfig.swift                内置 Key / Keychain 覆盖
    SpeechService.swift            发音
  Resources/                 ecdict-mini.sqlite 离线词库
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

## 可选：生僻词联网查词

日常使用不需要任何 API Key。只有内置词库未收录的生僻词，才会调用 DeepSeek 查词；不配置 Key 时这类词会显示未找到。

`Services/AppConfig.swift` 中 `defaultAPIKey` 为内置默认 Key；也可在 Keychain 中存 `deepseek_api_key`（service `com.zh.hi.trans.ios`）覆盖。

> ⚠️ 请勿将真实 API Key 提交到公开仓库。

## 脚本

- `scripts/gen_pixels.py` — 像素图标生成
- `scripts/svg_to_png.py` — pixelarticons SVG → PNG 转换
- `scripts/demo_video.swift` — 演示视频程序化生成
- `scripts/build_ecdict_mini.py` — 从 ECDICT 完整 CSV 构建内置精简词库

## 分支

- `main`：本地翻译 + 离线查词，日常使用
- `grammar-demo`：带手绘语法标注的展示版（荧光笔/圈/框/下划线），仅供演示

## 致谢与许可

- [Fusion Pixel](https://github.com/TakWolf/fusion-pixel-font)（OFL）
- [The Oldschool PC Font Pack](https://int10h.org/oldschool-pc-fonts/) 的 PxPlus IBM VGA 8x16（作者 VileR，CC BY-SA 4.0）
- [mlx-swift-examples](https://github.com/ml-explore/mlx-swift-examples)（MIT）
- [ECDICT](https://github.com/skywind3000/ECDICT)（MIT）
- 乱码解码与等待闪烁参考 soulwire Text Scramble / vercel-ship / ascii-glitch 的前端实现
