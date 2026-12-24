import Foundation
import NoteCore

@main
struct NativeScanBenchmark {
    static let runs = 20

    static func measure<Output>(_ name: String, _ text: String, operations: Int = 1,
                                run: (String) -> Output, check: (Output) -> Void) {
        var timings = [Double]()
        for cycle in -2..<runs {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = run(text)
            let end = DispatchTime.now().uptimeNanoseconds
            // Consume the output after stopping the clock and before freeing the array.
            check(result)
            if cycle >= 0 { timings.append(Double(end - start) / 1e6) }
        }
        timings.sort()
        let median = (timings[runs/2-1] + timings[runs/2]) / 2
        let p95 = timings[Int(ceil(Double(runs)*0.95))-1]
        if operations > 1 {
            let scale = 1000.0 / Double(operations)
            print(String(format:"%@  %d pairs per batch  %.2f µs median  %.2f µs p95 per pair (batch means)",
                         name, operations, median * scale, p95 * scale))
            return
        }
        let bytes = text.utf8.count
        let rate = Double(bytes) / 1_048_576 / (median / 1000)
        print(String(format:"%@  %d UTF8 bytes  %.2f ms median  %.2f ms p95  %.1f MiB/s", name,bytes,median,p95,rate))
    }

    static func imageRows() {
        let a = "![图一](a.png)" + ImageMetadata(caption:"收入 📈").suffix
        let b = "![图二](b.png)" + ImageMetadata(caption:"利润 2026").suffix
        let pair = a + "\n\n" + b
        let batch = 500
        let left = NSRange(location:0,length:a.utf16.count)
        let right = NSRange(location:left.length+2,length:b.utf16.count)
        measure("Image row",pair,operations:batch,run:{ source -> [String] in
            let raw = source as NSString
            return (0..<batch).map { _ in
                let first = ImageRowEdit.Item(range:left,source:NativeMediaSource(raw.substring(with:left)))
                let second = ImageRowEdit.Item(range:right,source:NativeMediaSource(raw.substring(with:right)))
                guard let edit = ImageRowEdit.move(in:raw,from:[second],index:0,to:[first],target:0,placement:.right)
                    else { fatalError("Could not join the two pictures") }
                return raw.replacingCharacters(in:edit.range,with:edit.value)
            }
        }) { images in
            precondition(images.count == batch)
            for text in [images[0],images[batch-1]] {
                let parts = text.components(separatedBy:"\n").map(NativeMediaSource.init)
                precondition(parts.count == 2 && parts[0].src == "a.png" && parts[1].src == "b.png")
                precondition(parts[0].metadata.row != nil && parts[0].metadata.row == parts[1].metadata.row)
                precondition(parts.map(\.metadata.caption) == ["收入 📈","利润 2026"])
            }
        }
    }

    static func main() {
        print("2 warm-ups + \(runs) measured calls per sample")
        let csvRows = 100_000
        let csv = String(repeating:"100045,\"中文,English\",\"rowA\r\n\"\"rowB\"\"\",13.40,2026-12-24,📈\r\n",count:csvRows)
        let csvLength = csv.utf16.count
        measure("CSV", csv, run:{TextScan.tokens($0,json:false)}) { spans in
            guard let spans, let end = spans.last else { fatalError("Invalid CSV") }
            precondition(spans.count == csvRows * 6 && end.row == csvRows-1 && end.column == 5)
            precondition(end.length == 2 && end.start+end.length == csvLength-2)
        }

        let jsonRows = 50_000
        let item = #"{"id":9007199254740993123,"标签":"Q2\"📈","value":-1.5e+3,"active":true,"empty":null}"#
        let json = "[" + String(repeating:item+",",count:jsonRows-1) + item + "]"
        let jsonLength = json.utf16.count
        measure("JSON",json,run:{TextScan.tokens($0,json:true)}) { spans in
            guard let spans, let end = spans.last else { fatalError("Invalid JSON") }
            precondition(spans.count == jsonRows*22+1 && end.row == 4 && end.column == 0)
            precondition(end.start+end.length == jsonLength && spans[4].length == 19)
        }

        let repeats = 150_000
        let samples = [("English","Net sales Q2 2026\n",14,4,1),
                       ("Chinese","本期销售收入同比增长。\n",11,10,1),
                       ("Mixed","AI 中文 📝\r\nx Q2\n",8,5,2)]
        for (name, line, chars, words, breaks) in samples {
            let value = String(repeating:line,count:repeats)
            measure(name,value,run:TextScan.counts) { counts in
                precondition(counts.characters == repeats*chars && counts.words == repeats*words)
                precondition(counts.lines == repeats*breaks+1)
            }
        }
        imageRows()
    }
}
