import AppKit

enum NativeCommands {
    struct Command {
        let id: String
        let label: String
        let group: String
        let key: String
    }
    static let all: [Command] = [
        .init(id: "app.settings", label: "设置…", group: "应用", key: "Cmd+,"),
        .init(id: "app.palette", label: "命令面板…", group: "应用", key: "Cmd+Shift+P"),
        .init(id: "file.openFolder", label: "打开资料库…", group: "文件", key: "Cmd+O"),
        .init(id: "file.sample", label: "打开示例资料库", group: "文件", key: ""),
        .init(id: "file.today", label: "今日日记", group: "文件", key: ""),
        .init(id: "file.exclusions", label: "工作区排除目录…", group: "文件", key: ""),
        .init(id: "file.journalFolder", label: "日记目录…", group: "文件", key: ""),
        .init(id: "file.images", label: "Markdown 图片目录…", group: "文件", key: ""),
        .init(id: "file.new", label: "新建笔记", group: "文件", key: "Cmd+N"),
        .init(id: "template.create", label: "从模板新建…", group: "文件", key: "Cmd+Shift+N"),
        .init(id: "template.insert", label: "插入模板…", group: "文件", key: ""),
        .init(id: "file.save", label: "保存", group: "文件", key: "Cmd+S"),
        .init(id: "file.saveAs", label: "另存为…", group: "文件", key: "Cmd+Shift+S"),
        .init(id: "file.closeTab", label: "关闭标签", group: "文件", key: "Cmd+W"),
        .init(id: "file.reopenTab", label: "重新打开关闭的标签", group: "文件", key: "Cmd+Shift+T"),
        .init(id: "file.wechatDraft", label: "发布到微信公众号…", group: "文件", key: ""),
        .init(id: "file.print", label: "打印…", group: "文件", key: "Cmd+P"),
        .init(id: "file.exportHTML", label: "导出 HTML…", group: "文件", key: ""),
        .init(id: "file.exportPDF", label: "导出 PDF…", group: "文件", key: ""),
        .init(id: "edit.undo", label: "撤销", group: "编辑", key: "Cmd+Z"),
        .init(id: "edit.redo", label: "重做", group: "编辑", key: "Cmd+Shift+Z"),
        .init(id: "edit.cut", label: "剪切", group: "编辑", key: "Cmd+X"),
        .init(id: "edit.copy", label: "复制", group: "编辑", key: "Cmd+C"),
        .init(id: "edit.paste", label: "粘贴", group: "编辑", key: "Cmd+V"),
        .init(id: "edit.selectAll", label: "全选", group: "编辑", key: "Cmd+A"),
        .init(id: "edit.find", label: "查找当前文档", group: "编辑", key: "Cmd+F"),
        .init(id: "search.workspace", label: "搜索资料库", group: "编辑", key: "Cmd+Shift+F"),
        .init(id: "find.next", label: "查找下一个", group: "编辑", key: "Cmd+Alt+G"),
        .init(id: "find.prev", label: "查找上一个", group: "编辑", key: "Cmd+Shift+G"),
        .init(id: "search.document", label: "在侧栏搜索当前文件", group: "编辑", key: ""),
        .init(id: "edit.link", label: "插入链接…", group: "编辑", key: "Cmd+K"),
        .init(id: "ai.write", label: "AI 写作…", group: "AI", key: ""),
        .init(id: "ai.rewrite", label: "AI 修改…", group: "AI", key: ""),
        .init(id: "ai.provider.codex", label: "Codex", group: "AI", key: ""),
        .init(id: "ai.provider.gemini", label: "Gemini", group: "AI", key: ""),
        .init(id: "ai.provider.claude", label: "Claude", group: "AI", key: ""),
        .init(id: "ai.settings", label: "AI 服务设置…", group: "AI", key: ""),
        .init(id: "paragraph.h1", label: "标题 1", group: "段落", key: "Cmd+1"),
        .init(id: "paragraph.h2", label: "标题 2", group: "段落", key: "Cmd+2"),
        .init(id: "paragraph.h3", label: "标题 3", group: "段落", key: "Cmd+3"),
        .init(id: "paragraph.h4", label: "标题 4", group: "段落", key: "Cmd+4"),
        .init(id: "paragraph.h5", label: "标题 5", group: "段落", key: "Cmd+5"),
        .init(id: "paragraph.h6", label: "标题 6", group: "段落", key: "Cmd+6"),
        .init(id: "paragraph.paragraph", label: "正文", group: "段落", key: "Cmd+0"),
        .init(id: "paragraph.quote", label: "引用", group: "段落", key: ""),
        .init(id: "paragraph.bullet", label: "无序列表", group: "段落", key: ""),
        .init(id: "paragraph.ordered", label: "有序列表", group: "段落", key: ""),
        .init(id: "paragraph.task", label: "任务列表", group: "段落", key: ""),
        .init(id: "paragraph.code", label: "代码块", group: "段落", key: "Cmd+Alt+C"),
        .init(id: "paragraph.math", label: "LaTeX 独立公式", group: "段落", key: ""),
        .init(id: "paragraph.mermaid", label: "Mermaid 图表", group: "段落", key: ""),
        .init(id: "paragraph.toc", label: "目录", group: "段落", key: ""),
        .init(id: "format.math", label: "LaTeX 行内公式", group: "格式", key: ""),
        .init(id: "format.bold", label: "加粗", group: "格式", key: "Cmd+B"),
        .init(id: "format.italic", label: "斜体", group: "格式", key: "Cmd+I"),
        .init(id: "format.strike", label: "删除线", group: "格式", key: ""),
        .init(id: "format.highlight", label: "高亮", group: "格式", key: "Cmd+Shift+H"),
        .init(id: "highlight.yellow", label: "黄色", group: "格式", key: ""),
        .init(id: "highlight.green", label: "绿色", group: "格式", key: ""),
        .init(id: "highlight.blue", label: "蓝色", group: "格式", key: ""),
        .init(id: "highlight.pink", label: "粉色", group: "格式", key: ""),
        .init(id: "highlight.orange", label: "橙色", group: "格式", key: ""),
        .init(id: "highlight.purple", label: "紫色", group: "格式", key: ""),
        .init(id: "format.unhighlight", label: "取消高亮", group: "格式", key: ""),
        .init(id: "format.code", label: "行内代码", group: "格式", key: "Cmd+E"),
        .init(id: "table.insert", label: "插入表格…", group: "表格", key: "Cmd+Alt+T"),
        .init(id: "table.rowAbove", label: "在上方插入行", group: "表格", key: ""),
        .init(id: "table.rowBelow", label: "在下方插入行", group: "表格", key: ""),
        .init(id: "table.columnLeft", label: "在左侧插入列", group: "表格", key: ""),
        .init(id: "table.columnRight", label: "在右侧插入列", group: "表格", key: ""),
        .init(id: "table.deleteRow", label: "删除行", group: "表格", key: ""),
        .init(id: "table.deleteColumn", label: "删除列", group: "表格", key: ""),
        .init(id: "table.moveRowUp", label: "上移一行", group: "表格", key: ""),
        .init(id: "table.moveRowDown", label: "下移一行", group: "表格", key: ""),
        .init(id: "table.moveColumnLeft", label: "左移一列", group: "表格", key: ""),
        .init(id: "table.moveColumnRight", label: "右移一列", group: "表格", key: ""),
        .init(id: "table.alignLeft", label: "列左对齐", group: "表格", key: ""),
        .init(id: "table.alignCenter", label: "列居中", group: "表格", key: ""),
        .init(id: "table.alignRight", label: "列右对齐", group: "表格", key: ""),
        .init(id: "view.article", label: "完整排版预览…", group: "视图", key: ""),
        .init(id: "view.source", label: "切换源码模式", group: "视图", key: "Cmd+/"),
        .init(id: "view.outline", label: "显示大纲", group: "视图", key: "Cmd+Shift+O"),
        .init(id: "view.sidebar", label: "显示侧栏", group: "视图", key: "Cmd+\\"),
        .init(id: "view.graph", label: "知识库关系图", group: "视图", key: "Cmd+G"),
        .init(id: "view.graphJournals", label: "在关系图中显示日记", group: "视图", key: ""),
        .init(id: "view.scrollSpeed", label: "滚动速度…", group: "视图", key: ""),
        .init(id: "view.focus", label: "专注模式", group: "视图", key: ""),
        .init(id: "view.typewriter", label: "打字机模式", group: "视图", key: ""),
        .init(id: "view.yaml", label: "折叠／展开元数据", group: "视图", key: "Cmd+Alt+Y"),
        .init(id: "navigate.backlinks", label: "查看反向链接", group: "导航", key: ""),
        .init(id: "navigate.repair", label: "修复失效链接…", group: "导航", key: ""),
        .init(id: "navigate.back", label: "后退", group: "导航", key: "Cmd+["),
        .init(id: "navigate.forward", label: "前进", group: "导航", key: "Cmd+]"),
        .init(id: "theme.tana", label: "Tana 浅色主题", group: "主题", key: ""),
        .init(id: "theme.settings", label: "主题设置…", group: "主题", key: ""),
        .init(id: "theme.light", label: "浅色外观", group: "主题", key: ""),
        .init(id: "theme.dark", label: "深色外观", group: "主题", key: ""),
        .init(id: "theme.system", label: "跟随系统", group: "主题", key: ""),
        .init(id: "window.minimize", label: "最小化", group: "窗口", key: "Cmd+M"),
        .init(id: "window.zoom", label: "缩放窗口", group: "窗口", key: ""),
        .init(id: "help.guide", label: "使用说明", group: "帮助", key: ""),
        .init(id: "app.quit", label: "退出 SimaQ", group: "应用", key: "Cmd+Q"),
    ]
    private static let labels: [String: (String, String)] = [
        "知识库关系图": ("Knowledge Graph", "知識庫關係圖"),
        "关系图": ("Graph", "關係圖"),
        "在关系图中显示日记": ("Show Journals in Graph", "在關係圖中顯示日記"),
        "节点": ("nodes", "節點"),
        "关系": ("links", "關係"),
        "没有可显示的节点": ("No nodes to display", "沒有可顯示的節點"),
        "正在读取链接…": ("Loading links…", "正在讀取連結…"),
        "拖动节点调整布局 · 拖动空白处平移 · 滚轮缩放": ("Drag nodes to rearrange · Drag background to pan · Scroll to zoom", "拖曳節點調整佈局 · 拖曳空白處平移 · 滾輪縮放"),
        "展开搜索结果": ("Expand matches", "展開搜尋結果"),
        "折叠搜索结果": ("Collapse matches", "摺疊搜尋結果"),
        "放大图谱": ("Zoom in", "放大圖譜"),
        "缩小图谱": ("Zoom out", "縮小圖譜"),
        "今天": ("Today", "今天"),
        "日记目录…": ("Journal Folder…", "日記資料夾…"),
        "当前日记目录": ("Current journal folder", "目前日記資料夾"),
        "未设置": ("Not set", "未設定"),
        "工作区根目录": ("Workspace root", "工作區根目錄"),
        "搜索目录": ("Search folders", "搜尋資料夾"),
        "使用此目录": ("Use This Folder", "使用此資料夾"),
        "日记草稿": ("Journal draft", "日記草稿"),
        "上个月": ("Previous month", "上個月"),
        "下个月": ("Next month", "下個月"),
        "全部日记": ("All journals", "全部日記"),
        "日期未记": ("Undated", "日期未記"),
        "打开日记": ("Open journal", "開啟日記"),
        "新建日记": ("Create journal", "新增日記"),
        "目标目录元数据": ("Destination metadata", "目標資料夾中繼資料"),
        "应用": ("Application", "應用程式"),
        "SVG 预览": ("SVG Preview", "SVG 預覽"),
        "预览": ("Preview", "預覽"),
        "编辑源文件": ("Edit Source", "編輯原始檔"),
        "格式化 JSON": ("Format JSON", "格式化 JSON"),
        "适合窗口": ("Fit to Window", "符合視窗大小"),
        "滚动速度…": ("Scrolling Speed…", "捲動速度…"),
        "滚动速度": ("Scrolling Speed", "捲動速度"),
        "鼠标滚轮": ("Mouse Wheel", "滑鼠滾輪"),
        "触控板": ("Trackpad", "觸控板"),
        "立即生效并保存。1× 为系统速度；适用于侧栏、正文与预览。": ("Applied and saved immediately. 1× uses system speed; applies to the sidebar, documents and previews.", "立即生效並儲存。1× 為系統速度；適用於側欄、正文與預覽。"),
        "双击放大预览": ("Double-click to expand preview", "按兩下放大預覽"),
        "滚轮滚动 · ⌘ + 滚轮缩放 · 拖动平移 · Esc 返回": ("Scroll to pan · ⌘ + scroll to zoom · Drag to pan · Esc to return", "滾輪捲動 · ⌘ + 滾輪縮放 · 拖曳平移 · Esc 返回"),
        "显示更多": ("Show More", "顯示更多"),
        "行": ("rows", "列"),
        "预览失败，请检查源文件。": ("Preview failed. Check the source file.", "預覽失敗，請檢查原始檔。"),
        "发布到微信公众号…": ("Publish to WeChat Official Account…", "發佈到微信公眾號…"),
        "文件": ("File", "檔案"),
        "编辑": ("Edit", "編輯"),
        "段落": ("Paragraph", "段落"),
        "格式": ("Format", "格式"),
        "表格": ("Table", "表格"),
        "视图": ("View", "顯示方式"),
        "导航": ("Navigate", "導覽"),
        "主题": ("Theme", "主題"),
        "窗口": ("Window", "視窗"),
        "帮助": ("Help", "輔助說明"),
        "设置…": ("Settings…", "設定…"),
        "命令面板…": ("Command Palette…", "命令面板…"),
        "打开资料库…": ("Open Workspace…", "開啟資料庫…"),
        "工作区排除目录…": ("Excluded Folders…", "排除的資料夾…"),
        "Markdown 图片目录…": ("Markdown Image Folder…", "Markdown 圖片資料夾…"),
        "新建笔记": ("New Note", "新增筆記"),
        "从模板新建…": ("New from Template…", "從範本新增…"),
        "插入模板…": ("Insert Template…", "插入範本…"),
        "保存": ("Save", "儲存"),
        "另存为…": ("Save As…", "另存新檔…"),
        "关闭标签": ("Close Tab", "關閉標籤頁"),
        "关闭所有标签": ("Close All Tabs", "關閉所有標籤頁"),
        "重新打开关闭的标签": ("Reopen Closed Tab", "重新開啟已關閉的標籤頁"),
        "打印…": ("Print…", "列印…"),
        "导出 HTML…": ("Export HTML…", "匯出 HTML…"),
        "导出 PDF…": ("Export PDF…", "匯出 PDF…"),
        "撤销": ("Undo", "還原"),
        "重做": ("Redo", "重做"),
        "剪切": ("Cut", "剪下"),
        "复制": ("Copy", "拷貝"),
        "粘贴": ("Paste", "貼上"),
        "全选": ("Select All", "全選"),
        "查找当前文档": ("Find in Document", "在目前文件中尋找"),
        "搜索资料库": ("Search Workspace", "搜尋資料庫"),
        "插入链接…": ("Insert Link…", "插入連結…"),
        "正文": ("Body Text", "內文"),
        "引用": ("Block Quote", "引文"),
        "无序列表": ("Bulleted List", "項目符號列表"),
        "有序列表": ("Numbered List", "編號列表"),
        "任务列表": ("Task List", "待辦事項列表"),
        "代码块": ("Code Block", "程式碼區塊"),
        "LaTeX 独立公式": ("LaTeX Display Equation", "LaTeX 獨立公式"),
        "Mermaid 图表": ("Mermaid Diagram", "Mermaid 圖表"),
        "目录": ("Table of Contents", "目錄"),
        "LaTeX 行内公式": ("LaTeX Inline Equation", "LaTeX 行內公式"),
        "加粗": ("Bold", "粗體"),
        "斜体": ("Italic", "斜體"),
        "删除线": ("Strikethrough", "刪除線"),
        "AI 写作": ("AI Writing", "AI 寫作"),
        "AI 修改": ("Rewrite with AI", "AI 修改"),
        "AI 写作…": ("Write with AI…", "AI 寫作…"),
        "AI 修改…": ("Rewrite with AI…", "AI 修改…"),
        "AI 服务设置…": ("AI Settings…", "AI 服務設定…"),
        "请先选择要修改的文字。": ("Select the text to rewrite first.", "請先選取要修改的文字。"),
        "请先在正文中放置光标。": ("Place the cursor in the note first.", "請先在正文中放置游標。"),
        "写作服务": ("Writing provider", "寫作服務"),
        "命令行工具": ("Command-line tools", "命令列工具"),
        "已检测到": ("Detected", "已偵測到"),
        "未检测到": ("Not detected", "未偵測到"),
        "重新检测": ("Check Again", "重新偵測"),
        "安装说明": ("Setup guide", "安裝說明"),
        "复制登录命令": ("Copy Login Command", "複製登入指令"),
        "已复制。请在终端粘贴并运行，按提示登录。": ("Copied. Paste and run in Terminal, then follow the sign-in instructions.", "已複製。請在終端機貼上並執行，依提示登入。"),
        "菜单和写作框共用此选择。调用失败时不会切换服务。": ("The menu and writing dialog share this choice. If a request fails, the app will not switch providers.", "選單和寫作視窗共用此選擇。呼叫失敗時不會切換服務。"),
        "检测只检查工具是否存在。首次使用前，请登录相应服务。": ("Detection checks for installed tools only. Sign in to each service before using it.", "偵測只檢查工具是否存在。首次使用前，請登入對應服務。"),
        "笔记已变化，请重新选择写作位置。": ("The note has changed. Select where to write again.", "筆記已變更，請重新選擇寫作位置。"),
        "高亮": ("Highlight", "螢光標示"),
        "高亮颜色": ("Highlight Color", "螢光標示顏色"),
        "取消高亮": ("Remove Highlight", "移除螢光標示"),
        "黄色": ("Yellow", "黃色"),
        "绿色": ("Green", "綠色"),
        "蓝色": ("Blue", "藍色"),
        "粉色": ("Pink", "粉色"),
        "橙色": ("Orange", "橙色"),
        "紫色": ("Purple", "紫色"),
        "行内代码": ("Inline Code", "行內程式碼"),
        "插入表格…": ("Insert Table…", "插入表格…"),
        "在上方插入行": ("Insert Row Above", "在上方插入橫列"),
        "在下方插入行": ("Insert Row Below", "在下方插入橫列"),
        "在左侧插入列": ("Insert Column Left", "在左側插入直欄"),
        "在右侧插入列": ("Insert Column Right", "在右側插入直欄"),
        "删除行": ("Delete Row", "刪除橫列"),
        "删除列": ("Delete Column", "刪除直欄"),
        "上移一行": ("Move Row Up", "橫列上移"),
        "下移一行": ("Move Row Down", "橫列下移"),
        "左移一列": ("Move Column Left", "直欄左移"),
        "右移一列": ("Move Column Right", "直欄右移"),
        "列左对齐": ("Align Column Left", "直欄靠左對齊"),
        "列居中": ("Center Column", "直欄置中"),
        "复制图片": ("Copy Image", "拷貝圖片"),
        "导出图片…": ("Export Image…", "匯出圖片…"),
        "图片居左": ("Align Image Left", "圖片靠左"),
        "图片居中": ("Center Image", "圖片置中"),
        "图片居右": ("Align Image Right", "圖片靠右"),
        "列右对齐": ("Align Column Right", "直欄靠右對齊"),
        "切换源码模式": ("Toggle Source Mode", "切換原始碼模式"),
        "显示大纲": ("Show Outline", "顯示大綱"),
        "显示侧栏": ("Toggle Sidebar", "切換側邊欄"),
        "专注模式": ("Focus Mode", "專注模式"),
        "打字机模式": ("Typewriter Mode", "打字機模式"),
        "折叠／展开元数据": ("Toggle Metadata", "收合／展開中繼資料"),
        "查看反向链接": ("Show Backlinks", "顯示反向連結"),
        "修复失效链接…": ("Repair Broken Links…", "修復失效連結…"),
        "后退": ("Go Back", "返回"),
        "前进": ("Go Forward", "向前"),
        "Tana 浅色主题": ("Tana Light Theme", "Tana 淺色主題"),
        "主题设置…": ("Theme Setting…", "主題設定…"),
        "浅色外观": ("Light Appearance", "淺色外觀"),
        "深色外观": ("Dark Appearance", "深色外觀"),
        "跟随系统": ("Follow System", "跟隨系統"),
        "最小化": ("Minimize", "縮到最小"),
        "缩放窗口": ("Zoom", "縮放視窗"),
        "使用说明": ("SimaQ User Guide", "SimaQ 使用手冊"),
        "退出 SimaQ": ("Quit SimaQ", "結束 SimaQ"),
        "取消固定": ("Unpin Tab", "取消固定"),
        "固定标签": ("Pin Tab", "固定標籤頁"),
        "取消固定标签": ("Unpin Tab", "取消固定標籤頁"),
        "复制相对路径": ("Copy Relative Path", "拷貝相對路徑"),
        "在 Finder 中显示": ("Show in Finder", "在 Finder 中顯示"),
        "关闭其他未固定标签": ("Close Other Unpinned Tabs", "關閉其他未固定的標籤頁"),
        "新建笔记…": ("New Note…", "新增筆記…"),
        "新建文件夹…": ("New Folder…", "新增資料夾…"),
        "打开文档": ("Open Document", "開啟文件"),
        "在新标签页中打开": ("Open in New Tab", "在新標籤頁中開啟"),
        "重命名…": ("Rename…", "重新命名…"),
        "移动到…": ("Move To…", "移至…"),
        "移入废纸篓？": ("Move to Trash?", "移到垃圾桶？"),
        "移入废纸篓": ("Move to Trash", "移到垃圾桶"),
        "取消": ("Cancel", "取消"),
        "移入废纸篓…": ("Move to Trash…", "移到垃圾桶…"),
        "检查失效链接…": ("Check for Broken Links…", "檢查失效連結…"),
        "重建搜索索引": ("Rebuild Search Index", "重建搜尋索引"),
        "查看反向链接…": ("Show Backlinks…", "顯示反向連結…"),
        "管理本地脚本信任…": ("Manage Local Script Trust…", "管理本機指令碼信任設定…"),
        "复制当前位置引用": ("Copy Reference to This Location", "拷貝目前位置的引用"),
        "打开文件夹…": ("Open Folder…", "開啟資料夾…"),
        "打开示例资料库": ("Open Sample Workspace", "開啟範例資料庫"),
        "文档大纲": ("Document Outline", "文件大綱"),
        "折叠或展开元数据": ("Toggle Metadata", "收合或展開中繼資料"),
        "外观设置…": ("Appearance Settings…", "外觀設定…"),
        "表格操作": ("Table Actions", "表格操作"),
        "表格操作 ⋯": ("Table Actions ⋯", "表格操作 ⋯"),
        "＋行": ("＋ Row", "＋橫列"),
        "＋列": ("＋ Column", "＋直欄"),
        "设置": ("Settings", "設定"),
        "偏好设置": ("Settings", "偏好設定"),
        "浏览目录": ("Files", "檔案"),
        "搜索": ("Search", "搜尋"),
        "大纲": ("Outline", "大綱"),
        "文件目录": ("Files", "檔案目錄"),
        "显示或隐藏侧栏": ("Toggle Sidebar", "顯示或隱藏側邊欄"),
        "新建或打开": ("New or Open", "新增或開啟"),
        "文档视图": ("Document View", "文件顯示方式"),
        "文档操作": ("Document Actions", "文件操作"),
        "折叠全部": ("Collapse All", "全部收合"),
        "目录操作": ("Folder Actions", "資料夾操作"),
        "清空搜索": ("Clear Search", "清除搜尋"),
        "引用此页": ("Referring pages", "引用此頁"),
        "当前文档": ("Current Document", "目前文件"),
        "工作区搜索": ("Workspace Search", "工作區搜尋"),
        "常规": ("General", "一般"),
        "菜单语言": ("Menu Language", "選單語言"),
        "外观": ("Appearance", "外觀"),
        "编辑与阅读": ("Editing & Reading", "編輯與閱讀"),
        "图片目录": ("Image Folder", "圖片資料夾"),
        "工作区": ("Workspace", "工作區"),
        "快捷键": ("Keyboard Shortcuts", "鍵盤快速鍵"),
        "模板": ("Templates", "範本"),
        "主题说明": ("Theme Guide", "主題說明"),
        "设置分类": ("Settings Categories", "設定類別"),
        "关闭": ("Close", "關閉"),
        "命令面板": ("Command Palette", "命令面板"),
        "输入命令名称…": ("Type a command…", "輸入命令名稱…"),
        "搜索命令": ("Search Commands", "搜尋命令"),
        "命令": ("Commands", "命令"),
        "没有匹配的命令。": ("No matching commands.", "沒有符合的命令。"),
        "完整排版预览…": ("Full Layout Preview…", "完整排版預覽…"),
        "查找下一个": ("Find Next", "尋找下一個"),
        "查找上一个": ("Find Previous", "尋找上一個"),
        "在侧栏搜索当前文件": ("Search Current File in Sidebar", "在側欄搜尋目前檔案"),
        "今日日记": ("Today’s Journal", "今日日記"),
        "标题 1": ("Heading 1", "標題 1"),
        "标题 2": ("Heading 2", "標題 2"),
        "标题 3": ("Heading 3", "標題 3"),
        "标题 4": ("Heading 4", "標題 4"),
        "标题 5": ("Heading 5", "標題 5"),
        "标题 6": ("Heading 6", "標題 6"),
    ]

    static func translate(_ label: String, _ language: String) -> String {
        guard let pair = labels[label] else { return label }
        return language == "zh-Hans" ? label : language == "zh-Hant" ? pair.1 : pair.0
    }

    static func normalize(_ binding: String) -> String {
        var value = binding
        for (symbol, name) in [("⌘","Cmd"), ("⌥","Alt"), ("⇧","Shift"), ("⌃","Ctrl")] {
            value = value.replacingOccurrences(of: symbol, with: name + "+")
        }
        var keys = value.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let key = keys.popLast(), !key.isEmpty else { return "" }
        let modifiers: [String: String] = ["cmd":"Cmd","command":"Cmd","meta":"Cmd","mod":"Cmd",
            "control":"Ctrl","ctrl":"Ctrl","alt":"Alt","option":"Alt","opt":"Alt","shift":"Shift"]
        let names = Set(keys.compactMap { modifiers[$0.lowercased()] })
        let normalized = ["Cmd","Ctrl","Alt","Shift"].filter { names.contains($0) }
        let special = ["backspace":"Backspace","delete":"Delete","tab":"Tab","space":"Space","escape":"Escape",
                       "left":"Left","right":"Right","up":"Up","down":"Down","return":"Enter","enter":"Enter"]
        return (normalized + [special[key.lowercased()] ?? key.uppercased()]).joined(separator: "+")
    }

    static func validate(_ input: [String: Any]) throws -> [String: String] {
        var seen = [String: String](), result = [String: String]()
        for c in all {
            var key = c.key
            if let value = input[c.id] {
                guard let text = value as? String else { throw SQError.message("快捷键应为字符串。") }
                key = normalize(text)
                guard text.isEmpty || isValid(key) else { throw SQError.message("无效的快捷键 \(text)，请使用 ⌘、⌃、⌥ 组合或功能键。") }
                result[c.id] = key
            }
            if key.isEmpty { continue }
            if let other = seen[key] {
                throw SQError.message("「\(other)」与「\(c.label)」均使用 \(key)，请先清除旧绑定。")
            }
            seen[key] = c.label
        }
        return result
    }

    private static func isValid(_ key: String) -> Bool {
        let parts = key.components(separatedBy: "+")
        guard let last = parts.last else { return false }
        if last.hasPrefix("F"), let number = Int(last.dropFirst()), (1...35).contains(number) { return true }
        let validEnd = last.count == 1 || ["Enter","Tab","Escape","Space","Backspace","Delete","Left","Right","Up","Down"].contains(last)
        return validEnd && !Set(parts.dropLast()).isDisjoint(with: ["Cmd", "Ctrl", "Alt"])
    }

    static func recorded(_ event: NSEvent) -> String? {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags
        var parts: [String] = []
        if flags.contains(.command) { parts.append("Cmd") }
        if flags.contains(.control) { parts.append("Ctrl") }
        if flags.contains(.option) { parts.append("Alt") }
        if flags.contains(.shift) { parts.append("Shift") }
        let special: [UInt16: String] = [36:"Enter", 48:"Tab", 49:"Space", 51:"Backspace",
                                         117:"Delete",123:"Left",124:"Right",125:"Down",126:"Up"]
        var name = special[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
        if let value = name.unicodeScalars.first?.value, (0xf704...0xf726).contains(value) {
            name = "F\(value - 0xf704 + 1)"
        }
        guard !name.isEmpty else { return nil }
        return (parts + [name]).joined(separator: "+")
    }

    /// ShellMenu accepts native single-character equivalents for function keys.
    static func menuKey(_ binding: String) -> String {
        var parts = binding.components(separatedBy: "+")
        if let last = parts.last, last.hasPrefix("F"), let number = Int(last.dropFirst()),
           (1...35).contains(number), let scalar = UnicodeScalar(0xf703 + number) {
            parts[parts.count - 1] = String(scalar)
        }
        return parts.joined(separator: "+")
    }
}

enum NativeTemplate {
    private static let token = try! NSRegularExpression(pattern: #"\{\{\s*([^{}]+?)\s*\}\}"#)

    static func variables(_ text: String) -> [String] {
        let ns = text as NSString
        var result = [String](), seen = Set<String>()
        for m in token.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let key = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !["title","date","cursor",""].contains(key), !key.hasPrefix("date:"), seen.insert(key).inserted {
                result.append(key)
            }
        }
        return result
    }

    static func expand(_ text: String, values: [String: String] = [:], now: Date = Date()) -> (text: String, cursor: Int) {
        let ns = text as NSString
        let calendar = Calendar(identifier: .gregorian)
        let codes: [(String, Calendar.Component)] = [("YYYY",.year),("MM",.month),("DD",.day),("HH",.hour),("mm",.minute)]
        var output = "", last = 0, cursor: Int?
        for m in token.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            output += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let key = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "cursor" {
                if cursor == nil { cursor = output.utf16.count }
            } else if key == "date" || key.hasPrefix("date:") {
                var format = String(key.dropFirst(5))
                if format.isEmpty { format = "YYYY-MM-DD" }
                for (code, component) in codes {
                    format = format.replacingOccurrences(of: code, with: String(format: "%02d", calendar.component(component, from: now)))
                }
                output += format
            } else { output += values[key] ?? ns.substring(with: m.range) }
            last = NSMaxRange(m.range)
        }
        output += ns.substring(from: last)
        return (output, cursor ?? output.utf16.count)
    }
}
