/// Keep the SimaQ palette first and retain the named Feynman colors for
/// cross-application documents. Both text and table cells use these codes.
enum EditorMenu {
    static let colors = [
        ("yellow","黄色"),("green","绿色"),("blue","蓝色"),("pink","粉色"),("orange","橙色"),("purple","紫色"),
        ("person","浅黄绿"),("mom","杏橙"),("investlog","薄荷绿"),("org","浅蓝"),
        ("books","灰蓝"),("event","淡紫"),("insight","丁香紫"),("project","浅粉")
    ]
    static func title(_ key: String, in language: String) -> String {
        guard let labels = translations[key] else { return key }
        return language.hasPrefix("zh-Hant") ? labels.1 : language.hasPrefix("zh") ? key : labels.0
    }
    private static let translations = [
        "高亮": ("Highlight","螢光標示"), "高亮颜色…": ("Highlight Color…","螢光標示顏色…"),
        "取消高亮": ("Remove Highlight","移除螢光標示"),
        "黄色": ("Yellow","黃色"), "绿色": ("Green","綠色"), "蓝色": ("Blue","藍色"),
        "粉色": ("Pink","粉色"), "橙色": ("Orange","橙色"), "紫色": ("Purple","紫色"),
        "浅黄绿": ("Light Yellow Green","淺黃綠"), "杏橙": ("Apricot","杏橙"),
        "薄荷绿": ("Mint","薄荷綠"), "浅蓝": ("Light Blue","淺藍"),
        "灰蓝": ("Grey Blue","灰藍"), "淡紫": ("Lavender","淡紫"),
        "丁香紫": ("Lilac","丁香紫"), "浅粉": ("Light Pink","淺粉"),
        "打开图片链接": ("Open Image Link","開啟圖片連結"),
        "添加标注": ("Add Caption","加入標註"), "编辑标注": ("Edit Caption","編輯標註"),
        "平均分配列宽": ("Distribute Columns Evenly","平均分配欄寬"),
        "移到下一行": ("Move to Next Row","移到下一列"), "编辑源码": ("Edit Source","編輯原始碼"),
        "在 Finder 中显示": ("Show in Finder","在 Finder 中顯示"), "打开图片位置": ("Open Image Location","開啟圖片位置"),
        "复制图片文件到…": ("Copy Image File To…","複製圖片檔案到…"),
        "重命名或移动图片…": ("Rename or Move Image…","重新命名或移動圖片…"),
        "上传图片…": ("Upload Image…","上傳圖片…"), "图片对齐": ("Image Alignment","圖片對齊"),
        "居左": ("Left","靠左"), "居中": ("Center","置中"), "居右": ("Right","靠右"),
        "恢复原始比例": ("Restore Original Aspect Ratio","還原原始比例"),
        "恢复原始宽度": ("Restore Original Width","還原原始寬度"),
        "缩放预览": ("Preview Zoom","縮放預覽"), "适应窗口": ("Fit Window","符合視窗大小"),
        "切换图片语法": ("Image Syntax","切換圖片語法"), "删除图片": ("Delete Image","刪除圖片"),
        "剪切": ("Cut","剪下"), "复制图片源码": ("Copy Image Source","複製圖片原始碼"),
        "复制图片内容": ("Copy Image","複製圖片"), "复制图片地址": ("Copy Image Address","複製圖片位址"),
        "粘贴": ("Paste","貼上"), "图片另存为…": ("Save Image As…","另存圖片…")
    ]
}
