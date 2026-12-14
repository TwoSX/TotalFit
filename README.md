# TotalFit

用 Knuth–Plass 整段最优断行（total-fit line breaking）做两端对齐的 Swift package，支持中日文与西文混排。
算法与代价模型移植自 [fast-justify](https://github.com/aidenybai/fast-justify)（MIT），
在它的基础上加入了 CJK 字间断行、禁则和字间对齐。

大多数文字引擎一次只排一行（first-fit），所以两端对齐的段落常常疏密不均。
TotalFit 把整段的所有断点放在一起比较，选出总代价（demerits）最低的组合，
然后给每一行算出词间距、字距和字间距。

## 效果

<p align="center">
  <img src="docs/media/demo.gif" width="360" alt="在示例 App 里拖动栏宽，TotalFit 每一帧重新整段断行，再切换到系统对齐和左对齐对比">
</p>

示例 App 里拖动栏宽时，段落每一帧都重新整段断行；随后切换到 UIKit 的系统两端对齐和左对齐做对比，再换成中文和中英混排。也可以看 [MP4 版本](docs/media/demo.mp4)。

### 对比

栏宽 300pt，红线是栏的左右边界，字号 17pt。

| | 左对齐（SwiftUI `Text`） | 系统两端对齐（UIKit `.justified`） | TotalFit |
|---|---|---|---|
| 英文 | <img src="docs/media/en-ragged.png" width="260"> | <img src="docs/media/en-system.png" width="260"> | <img src="docs/media/en-totalfit.png" width="260"> |
| 中文 | <img src="docs/media/zh-ragged.png" width="260"> | <img src="docs/media/zh-system.png" width="260"> | <img src="docs/media/zh-totalfit.png" width="260"> |
| 中英混排 | <img src="docs/media/mixed-ragged.png" width="260"> | <img src="docs/media/mixed-system.png" width="260"> | <img src="docs/media/mixed-totalfit.png" width="260"> |

- **英文**：系统对齐逐行填满，像 “the paragraph together, the way TeX” 和 “or shrink, and the search keeps the” 这两行，词距被撑得很宽。TotalFit 把整段的宽度一起分配，需要时断词（oth-ers、cheap-est），行尾标点挂到边线外，左右边缘看起来更齐。
- **中文**：两边都遵守标点禁则。TotalFit 让行尾的逗号、句号悬挂在边线外，剩下的宽度均匀分到字与字之间。
- **中英混排**：汉字之间和中英文之间都可以断行，多出来的宽度同时分给词间和字间。

示例 App 也会算出同一段文字用整段最优（TotalFit）和逐行填满（`.firstFit`）的差别：

| 段落 | 最宽词距（逐行填满 → 整段最优） | 总代价（逐行填满 → 整段最优） |
|---|---|---|
| 英文 | 9.4 → 7.1 pt | 665 → 402 |
| 中文 | 5.3 → 4.5 pt | 59 → 33 |
| 中英混排 | 5.1 → 5.7 pt | 10,012 → 42 |

混排段落里，逐行填满有一行只能靠把汉字间隙拉得很开才能对齐，所以总代价很高；整段最优把这些宽度分散到各行，最宽词距反而略大一些。

## 模块

```mermaid
flowchart TD
    UI["TotalFitUI<br/>Core Text 量宽与绘制、SwiftUI JustifiedText"] --> Core["TotalFit<br/>纯算法，只依赖 Foundation"]
```

| 模块 | 负责 |
|---|---|
| `TotalFit` | 分词、禁则、连字符断点、整段/逐行断行、每行的间距与悬挂 |
| `TotalFitUI` | `JustifiedTextFont`（量宽）、`JustifiedTextRenderer`（Core Text 绘制）、`JustifiedText`（SwiftUI 视图） |

平台：iOS 18+ / macOS 15+，Swift 6 语言模式，无第三方依赖。

## 用法

### SwiftUI

```swift
import TotalFitUI

JustifiedText(
    text,
    font: .system(size: 17, language: "zh-Hans"),
    hyphenationLocale: Locale(identifier: "en_US"),
    policy: BreakPolicy(hangIdeographicPunctuation: 1)
)
```

视图按字体和断词语言只测量一次文字，改变宽度时只重新断行。它画在 `Canvas` 里：文字不可选中，VoiceOver 朗读整段。

相等的字体共用一份字形缓存（每个字体最多 4096 段文字，最多 16 个字体），量宽和绘制都从这里取字形，所以每次更新视图时新建 `JustifiedTextFont` 也没关系。系统断词词典的结果按语言和单词缓存（每种语言最多 16384 个单词）。

### 只用算法

```swift
import TotalFit

let paragraph = try Paragraph(text, hyphenation: .system(locale: Locale(identifier: "en_US"))) { piece in
    myFont.width(of: piece)        // 用你实际绘制的字体量宽
}
let layout = try paragraph.layout(width: 320)
for line in layout.lines {
    for fragment in line.fragments {
        // 在 x = fragment.x 处画 fragment.text，字素之间再加 fragment.letterSpacing
    }
}
```

- `layout(widths:)` 每行可以用不同宽度，最后一个宽度重复使用（适合首字下沉）。
- `strategy: .firstFit` 得到逐行填满的结果，可以用来对比。
- `layout.pass` 说明结果来自哪一轮：`.fit`（都在限制内）、`.emergency`（有行超出拉伸上限）、`.overflow`（有片段比行宽还宽）。

### BreakPolicy

| 参数 | 默认 | 含义 |
|---|---|---|
| `mode` | `.balanced` | `.strict` 绝不超出 `stretch` / `shrink`，剩余宽度留在 `residual` |
| `stretch` / `shrink` | 0.6 / 0.25 | 词间空格可拉伸 / 压缩的比例（相对空格宽度） |
| `letterSpacing` | 0.3 | 单词内字素间最大字距（绝对值，单位同 `measure`） |
| `ideographicStretch` / `ideographicShrink` | 0.25 / 0 | 汉字间隙可拉伸 / 压缩的比例（相对一个汉字宽度） |
| `hangPunctuation` | 1 | 西文行尾标点悬挂的比例 |
| `hangQuotes` | 0.3 | 西文行首开引号悬挂的比例 |
| `hangIdeographicPunctuation` | 0 | 行尾 ，。、． 悬挂的比例（标点悬挂） |
| `lastLineFill` | 0.33 | 末行希望填满的比例 |

## 多语言规则

| 书写系统 | 断点 | 对齐方式 |
|---|---|---|
| 西文（空格分词） | 空格；已有连字符；软连字符；系统词典连字符（`CFStringGetHyphenationLocationBeforeIndex`，按 locale） | 词间距 + 字距 |
| 中文、日文 | 每个汉字/假名之间，遵守行首/行尾禁则（CLREQ、JLREQ），不拆开 —— 和 …… | 字间距 |
| 中西混排 | 汉字与西文单词之间可断，间隙按汉字间隙拉伸 | 两者同时 |
| 阿拉伯文等连写文字 | 空格 | 只调词间距，不加字距 |

不支持：双向文本（Bidi）、竖排、韩文按音节断行（韩文按空格分词）。一次只传一个段落，段内换行按空格处理。

## 与 fast-justify 的差异

- 断行图重写：节点包括空格、汉字间隙和词内连字符点，状态是“节点 × 行槽 × fitness”。
- 代价模型（fitness 分级、demerits、连字符惩罚、末行填充、emergency/overflow 三轮）沿用 fast-justify 的 `fitLine`，并把汉字间隙当作和空格一样可伸缩的间隙。
- 输出的是每个片段的位置，而不是 CSS 的 word-spacing。渲染器按片段逐个绘制，所以绘制宽度与预测一致，不依赖跨词的字偶距。
- 量宽和绘制都关掉可选连字（ligature），因为字距会把一个连字字形和它代表的字母拆开。
- Core Text 会把行首、行尾的中文标点压成半宽。TotalFit 逐个量标点，每个标点都等于在行边上，所以改为把它放在两个汉字中间来排，取行内的全宽。
- 没有移植 `renderStatic`、`addKerning`、`addOpticalMargins`、`lineCount`。

## 示例 App

`Examples/TotalFitDemo` 可以切换英文、中文、中英混排、西班牙文示例，对比左对齐、系统对齐（UIKit）和 TotalFit 三种效果，还能调栏宽、开关连字符和标点悬挂，并列出整段最优和逐行填满的行数、最宽词距、总代价。界面有中英两种语言。

```sh
cd Examples/TotalFitDemo
xcodegen generate   # 修改 project.yml 或增删文件后
open TotalFitDemo.xcodeproj
```

## 测试

```sh
# 两个模块的测试都在 iOS 模拟器上跑
xcodebuild test -scheme TotalFit-Package \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' \
  -derivedDataPath /tmp/totalfit-dd

# 也可以在 macOS 上快速跑
swift test
```

| 测试 | 验证 |
|---|---|
| `TotalFitVersusFirstFitTests` | 整段最优的求解轮次不差于逐行填满；同一轮时总代价不高于逐行填满 |
| `JustificationTests` | 非末行恰好到达右边线；文字不丢不乱；字距按字素计算；strict 模式不超限；超长单词溢出 |
| `KinsokuTests` | 禁则标点不在行首/行尾；省略号不拆；行尾标点悬挂 |
| `HyphenationTests` | 生成连字符、已有连字符、软连字符、系统词典（en/es/de） |
| `SearchShortcutTests` | 按节点差值算出的行宽与逐片累加一致；剪枝后的搜索与不剪枝的总代价、轮次相同 |
| `ConformanceTests` | Core Text 实际绘制的字形终点与预测位置一致（误差 < 0.01pt）；位图中的笔画不越出栏宽；绕过回退链和连字属性后的宽度与 Core Text 原生结果一致；中文标点取行内宽度 |

## 性能

`Benchmarks` 是一个独立的 package，在 macOS 上用 release 构建跑每个阶段，取中位数：

```sh
cd Benchmarks
swift run -c release TotalFitBenchmarks
```

下表是优化前后的对比（Apple M1 Pro，macOS 27.2；机器负荷较高，所以新旧版本交替跑 4 轮，每格取最好的一次）。字号 17pt，栏宽 300pt。“冷”指字形缓存里还没有这些文字，“首帧”是冷准备 + 断行 + 绘制。

| 段落 | 冷准备 | 热准备 | 断行（300pt） | 拖动栏宽，每个宽度 | 绘制 | 首帧 |
|---|---|---|---|---|---|---|
| 英文 76 词 | 6.88 → 1.24 ms | 6.74 ms → 143 µs | 27 → 22 µs | 41 → 35 µs | 4.76 ms → 44 µs | 11.9 → 1.27 ms（9×） |
| 中文 150 字 | 9.98 ms → 899 µs | 9.91 ms → 107 µs | 53 → 29 µs | 51 → 30 µs | 15.0 ms → 35 µs | 24.7 → 1.01 ms（25×） |
| 中英混排 | 7.50 ms → 859 µs | 7.37 ms → 82 µs | 24 → 15 µs | 28 → 19 µs | 8.38 ms → 31 µs | 15.8 ms → 912 µs（17×） |
| 英文 ×20 | 15.5 → 1.87 ms | 15.8 ms → 849 µs | 787 → 496 µs | 819 → 635 µs | 93.1 ms → 742 µs | 111 → 3.62 ms（31×） |
| 中文 ×20 | 17.9 → 1.99 ms | 11.3 → 1.00 ms | 1.40 ms → 661 µs | 1.24 ms → 647 µs | 293 ms → 689 µs | 312 → 3.64 ms（86×） |

时间主要省在这几处：

- **连字**：改用字体特性关掉 `liga`、`clig`，不再用 `kCTLigatureAttributeName`。后者让每次 Core Text 排版慢约 7 倍。
- **中日文回退字体**：系统字体没有汉字，Core Text 每次都要查回退链（约 45µs）。现在每种文字查一次，之后直接用回退字体；回退字体缺字时才交回 Core Text。
- **字形缓存**：量宽时得到的字形留着给绘制用，绘制只剩查表；每行按字体合并成尽量少的 `CTFontDrawGlyphs` 调用。
- **准备**：断词结果按单词缓存；段内重复的单词只建一次；字符分类按 Unicode 标量查表，不再对 `Character` 做规范化哈希。
- **断行搜索**：每个断点预存行首、行尾两侧的累计量，一行的宽度用一次减法得到；确定过松的起点用倍增加二分跳过；某一轮注定失败时提前结束。

剩下的大头是冷准备时 Core Text 对每段不同文字的排版（系统字体约 8µs 一段）。英文样例里约 120 段文字，占首帧的八成以上。

## License

MIT。代价模型移植自 fast-justify（MIT, Aiden Bai），见 `LICENSE`。
