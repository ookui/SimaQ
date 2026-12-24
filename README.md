# SimaQ

SimaQ 是一款 macOS 本地 Markdown 编辑器与资料阅读器。它沿用 Typora 的单栏编辑体验，并将多标签页、跨文件搜索、双向链接和 PDF、HTML 阅读放进同一个工作区。直接打开已有文件夹即可使用，修改保存在原 Markdown 文件中。

## 0.3.1 原生编辑器

主窗口、标签页、文件树、搜索、关系图、设置和编辑界面使用 Swift 与 macOS 原生控件。Markdown 编辑基于 AppKit 与 TextKit，与 Feynman 共用 NoteCore 的 Swift 编辑器及 Rust 计算库。Rust 负责文本统计、CSV 和 JSON 解析、Markdown 预检与 SVG 插值。普通笔记编辑不启动网页编辑器。HTML 阅读、完整排版预览、导出及微信公众号功能按需使用 WebKit。原生视图支持常用公式和部分 Mermaid 图形，复杂内容可在「视图 → 完整排版预览…」打开。主题通过 SimaQ 变量控制，网页选择器无法逐条映射到原生控件。

### 图片并排与标注

用 `⌘O` 打开 `Samples/`，选择[图文排版](Samples/图文排版.md)试用。四角可独立调整宽高，左右边缘可等比缩放，拖动时实时显示新尺寸。单击图片后，输入光标会出现在图片下方。旧版标题与说明合并成一行。拖动图中部到另一张图的左侧或右侧，出现竖线后松手即可并排或调整顺序。拖动列间分界线调宽，拖到另一张图上沿或下沿的中部可拆行。`⌘Z` 可撤销。

图片保留各自的 Markdown 引用，行分组、相对宽度和标注写入与 Feynman 兼容的 HTML 注释。其他编辑器可能只显示图片。跨页粘贴、回收条件及原生排版范围见 [Markdown 支持范围](docs/Markdown-coverage.md)。

## 能用它做什么

- **写笔记与改表格**　在排版后的正文中点击段落即可编辑，也可切换全文源码模式。表格支持单元格编辑、增删行列，以及从电子表格粘贴矩形区域。公式和 Mermaid 图表在本地渲染。
- **斜杠命令与 AI 写作**　在空行或空格后输入 `/`。用 `/temp` 插入模板，用 `/ai` 在光标处生成文字，或选中文字后右键选择「AI 修改」。发送前可查看附带的笔记内容，写入后可用 `⌘Z` 撤销。在顶部「AI」菜单或写作框选择 Codex、Gemini 或 Claude。选择会保留到下次启动，调用失败不会自动切换服务。
- **AI 服务设置**　在「设置 → AI 写作」检查本机工具并查看安装说明。Codex 支持 ChatGPT、Codex 自带的命令行工具或独立 Codex CLI，Gemini 支持 Gemini CLI 或 Mac 版 Gemini 自带的 agy，Claude 需要 Claude Code CLI。使用前请登录所选服务。其余编辑功能可离线使用。
- **搜索整个资料库**　按 `⌘⇧F` 跨文件搜索，按 `⌘F` 搜当前文档。输入“国产”或“國產”都能找到两种写法，点击结果会跳到原文。输入 `physical ai` 可找到 `physical-ai`，精确短语搜索保留分隔符。
- **在笔记与原始资料间跳转**　按 `⌘K` 查找并插入工作区文件链接。Markdown、HTML 报告和 PDF 可在不同标签页打开，PDF 链接可定位到页。文尾「引用此页」按来源分组列出引用段落，点击卡片可回到原文对应行。
- **整理日记与阅读界面**　用日历浏览日记，从模板创建笔记。主题可分别调整正文、表格和 YAML 的样式，也可修改主题 CSS 变量。

首次体验可用 `⌘O` 打开仓库里的 `Samples/`，从“公司/富瀚微.md”出发，试一次表格编辑、全库搜索与跨文档跳转。更多操作见[使用说明](docs/Guide.html)和 [Markdown 支持范围](docs/Markdown-coverage.md)。

## 从源码编译成 Mac App

NoteCore 与 SimaQ、Feynman 平级，独立维护 Editor 下的原生 Swift 编辑器、公共测试、Rust 源码及 C 接口。SimaQ 保留标签页、YAML、主题、导航、写作服务与文件管理。请把 NoteCore（ABI 1）放在 SimaQ 的同级目录，或将 NOTECORE_DIR 设为库的绝对路径。构建脚本会编译并静态链接该库。其他 Mac 编译源码时也要同步 NoteCore，运行安装包时无需单独安装库。

当前构建脚本生成 **Apple Silicon（arm64）、macOS 13.0 及以上**的应用。编译需要 Apple 的 Swift 编译器、macOS SDK，以及系统自带的 SQLite、rsync 和 codesign。另需安装稳定版 Rust 编译器和 `aarch64-apple-darwin` 标准库，可从 [Rust 官网](https://www.rust-lang.org/tools/install) 安装。脚本依次查找 `RUSTC` 指定的可执行文件、系统路径中的 `rustc`、本项目及 NoteCore 中未纳入版本控制的本地工具链。编译工具就绪后可离线构建，无需 Cargo 第三方依赖或 npm 安装。使用编译好的应用无需安装开发工具。

1. 首次配置开发环境，在终端运行以下命令，按系统提示完成安装。已有开发工具可直接检查 Swift 和 SDK。

   ```sh
   xcode-select --install
   ```

   ```sh
   rustc --version
   xcrun swiftc --version
   xcrun --sdk macosx --show-sdk-path
   ```

2. 在本地项目根目录或解压后的 `Source/` 目录构建。

   ```sh
   chmod +x scripts/*.sh
   ./scripts/build.sh
   ```

3. 构建完成后运行以下命令，或在 Finder 中将 `build/SimaQ.app` 拖到“应用程序”。

   ```sh
   open build/SimaQ.app
   ```

## 打包与测试

`./scripts/package.sh` 会重新编译并在 `release/` 下生成两项：

- `SimaQ.app` 可直接在 Finder 中双击打开。
- `SimaQ-0.3.1-macOS-arm64.zip` 包含同一份 App、使用说明、Source 应用源码和配套 NoteCore 源码。

脚本会验证应用签名和 ZIP 完整性。应用采用本地临时签名，通过网络分发时，macOS 可能提示应用未经 Apple 公证。

运行自动化测试另需支持 `node --test` 的 Node.js（例如 Node.js 22）。在仓库根目录运行：

```sh
./scripts/rust-core.sh --test
./scripts/check-native.sh
./scripts/test-core.sh --reader
./scripts/test-history.sh
./scripts/test-app.sh --all
```

窗口和网页阅读器测试需要已登录的 Mac 桌面会话。`test-app.sh --all` 构建独立测试应用，并运行编辑、导航、设置、窗口与导出测试。可单独执行 `./tests/Editor/run.sh`、`./tests/Navigation/run.sh` 和 `./tests/Settings/run.sh`。测试采用临时资料库和模拟 AI 回复。性能脚本与测量范围见[本机基准](benchmarks/native-scan-results.md)。

## 项目结构

| 目录 | 内容 |
| --- | --- |
| `Native/` | Swift 主程序、原生编辑器、设置、导航、文件读写、SQLite 搜索索引、阅读器及 NoteCore 调用代码 |
| `Web/` | 排版与导出、微信适配、主题及本地渲染库。旧网页界面源码仅留作回归对照 |
| `Samples/`、`Templates/` | 示例资料库与笔记模板 |
| `scripts/`、`tests/`、`benchmarks/` | 编译、打包、功能测试与性能测试 |
| `docs/` | 使用说明与编辑器实现说明 |
