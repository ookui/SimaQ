import Foundation

/// The child process is this test executable, never a live model.
@main struct WritingAssistantTests {
    typealias Reply = Result<Any,Error>

    static func child() throws {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String { args[args.firstIndex(of:flag)! + 1] }
        precondition(!args.joined().contains("secret-note"))
        let folder = FileManager.default.currentDirectoryPath
        precondition(URL(fileURLWithPath:folder).lastPathComponent.hasPrefix("simaq-writing-"))
        var data = FileHandle.standardInput.readDataToEndOfFile()
        let client: WritingAssistant.Client
        if args.contains("exec") {
            client = .codex
            precondition(args.last == "-" && args.contains("--json"))
            precondition(args.contains("--ephemeral") && args.contains("--ignore-user-config"))
            precondition(args.contains("read-only") && args.contains("web_search=\"disabled\""))
            precondition(args.contains("shell_tool") && args.contains("approval_policy=\"never\""))
        } else if args.contains("--policy") {
            client = .gemini
            precondition(value("--output-format") == "json" && value("--extensions") == "none")
            precondition(value("--prompt").contains("Never use tools"))
            let policy = try String(contentsOfFile:value("--policy"), encoding:.utf8)
            precondition(policy.contains("toolName = \"*\"") && policy.contains("decision = \"deny\""))
            let settings = try String(contentsOfFile:".gemini/settings.json", encoding:.utf8)
            precondition(settings.contains(#""hooksConfig":{"enabled":false}"#))
        } else if args.contains("--tools") {
            client = .claude
            precondition(args.contains("--print") && value("--output-format") == "json")
            precondition(value("--tools") == "" && args.contains("--strict-mcp-config"))
            precondition(args.contains("--no-session-persistence") && args.contains("--safe-mode"))
            precondition(args.contains("--disable-slash-commands") && value("--max-turns") == "1")
            precondition(value("--system-prompt").contains("Never use tools"))
        } else {
            client = .agy
            precondition(value("--model").hasPrefix("gemini-"))
            precondition(value("--input-format") == "stream-json" && value("--output-format") == "stream-json")
            precondition(args.contains("--disable-slash-commands") && value("--log-file") == "/dev/null")
            let settings = try JSONSerialization.jsonObject(with:Data(value("--settings").utf8)) as! [String:Any]
            let permissions = settings["permissions"] as! [String:[String]]
            precondition(settings["toolPermission"] as? String == "strict")
            precondition(settings["allowNonWorkspaceAccess"] as? Bool == false)
            precondition(Set(permissions["deny"]!) == ["command(*)","read_file(*)","write_file(*)","read_url(*)","execute_url(*)","mcp(*)"])
            precondition(data.last == 10 && data.split(separator:10).count == 1)
            let event = try JSONSerialization.jsonObject(with:data) as! [String:Any]
            precondition(event["event"] as? String == "user")
            let prompt = (event["message"] as! [String:String])["content"]!
            precondition(prompt.hasPrefix("You write Markdown"))
            data = Data(prompt.split(separator:"\n").last!.utf8)
        }
        if client != .codex { precondition(!data.contains(64)) } // no raw @file expansion
        let request = try JSONSerialization.jsonObject(with:data) as! [String:String]
        var result = String(decoding:data, as:UTF8.self)
        switch request["instruction"] {
        case "sleep": sleep(5)
        case "client": result = client.rawValue
        case "malformed": print("secret-note"); return
        case "directory": result = folder
        case "blank": result = " \n "
        case "size": result = String(repeating:"x", count:120_001)
        case "indent": result = "  - 子项\n\n**说明**"
        case "failure":
            FileHandle.standardError.write(Data("secret-note".utf8))
            exit(2)
        case "incomplete": print(#"{"type":"item.completed","item":{"type":"agent_message","text":"partial"}}"#); return
        default: break
        }
        let failed = request["instruction"] == "error"
        func emit(_ event: [String:Any]) throws {
            print(String(decoding:try JSONSerialization.data(withJSONObject:event), as:UTF8.self))
        }
        switch client {
        case .codex:
            print(#"{"type":"item.completed","item":{"type":"agent_message","text":"Progress"}}"#)
            try emit(["type":"item.completed","item":["type":"agent_message","text":result]])
            try emit(["type":failed ? "turn.failed" : "turn.completed"])
        case .gemini:
            var reply: [String:Any] = ["response":result]
            if failed { reply["error"] = ["message":"secret-note"] }
            try emit(reply)
        case .claude:
            try emit(["type":"result","subtype":"success","is_error":failed,"result":result])
        case .agy:
            if request["instruction"] == "login" {
                try emit(["event":"result", "result":["status":"ERROR", "response":"", "error":"authentication failed or timed out"]])
                exit(1)
            }
            try emit(["event":"step_update", "response":"partial"])
            try emit(["event":"result", "result":["status":failed ? "ERROR" : "SUCCESS", "response":result]])
        }
    }

    static func main() throws {
        if CommandLine.arguments.count > 1 { try child(); return }
        let executable = URL(fileURLWithPath:CommandLine.arguments[0])
        var clients: Set<WritingAssistant.Client> = [.codex]
        var lookups = [WritingAssistant.Client]()
        let service = WritingAssistant(lookup:{ client in
            lookups.append(client)
            return clients.contains(client) ? executable : nil
        })
        precondition(service.availability() == ["codex":true,"gemini":false,"claude":false])
        precondition(service.loginCommand("gemini") == nil && service.loginCommand("agy") == nil)
        precondition(service.loginCommand("codex") == "'\(executable.path)' login")
        let special = WritingAssistant(lookup:{_ in URL(fileURLWithPath:"/tmp/Name's Folder/claude")})
        precondition(special.loginCommand("claude") == "'/tmp/Name'\\''s Folder/claude' auth login")
        let request = ["id":UUID().uuidString, "mode":"insert", "scope":"none",
                       "selection":"secret-note", "context":"secret-note", "instruction":"写一段 😀"]
        func call(_ changes: [String:String] = [:], using assistant: WritingAssistant? = nil, language: String = "en") -> Reply {
            var outcome: Reply?
            (assistant ?? service).generate(request.merging(changes, uniquingKeysWith:{ $1 }), language:language) {
                precondition(outcome == nil)
                outcome = $0
            }
            let deadline = Date().addingTimeInterval(3)
            while outcome == nil && Date() < deadline {
                RunLoop.main.run(until:Date().addingTimeInterval(0.01))
            }
            return outcome!
        }
        func body(_ args: [String:String]) throws -> [String:String] {
            let result = try call(args).get() as! String
            return try JSONSerialization.jsonObject(with:Data(result.utf8)) as! [String:String]
        }
        func rejects(_ result: Reply, _ part: String) {
            guard case let .failure(error) = result, error.localizedDescription.contains(part),
                  !error.localizedDescription.contains("secret-note") else { fatalError("Expected failure containing \(part)") }
        }
        let insert = try body([:])
        precondition(insert == ["mode":"insert", "scope":"none", "instruction":"写一段 😀"])
        let rewrite = try body(["mode":"rewrite"])
        precondition(rewrite["selection"] == "secret-note" && rewrite["context"] == nil)
        for scope in ["article", "nearby"] {
            let context = "前文 ⟦SimaQ⟧ 后文"
            let sent = try body(["mode":"rewrite", "scope":scope, "context":context])
            precondition(sent["context"] == context && sent["selection"] == "secret-note")
        }
        let long = String(repeating:"稿", count:100_000)
        let full = try body(["scope":"article", "context":long])
        precondition(full["context"] == long)
        rejects(call(["scope":"article","context":long + "!"]), "too long")
        rejects(call(["instruction":String(repeating:"😀", count:4001)]), "too long")
        rejects(call(["mode":"rewrite","selection":long]), "too long")
        rejects(call(["mode":"rewrite","selection":" \n "]), "selection")
        rejects(call(["mode":"invalid"]), "selection")
        rejects(call(["id":"no-id"], language:"zh-Hans"), "选区")
        rejects(call(["scope":"bad"], language:"zh-Hant"), "選取")
        rejects(call(using:WritingAssistant(executable:nil)), "Install")
        rejects(call(["provider":"gemini"]), "Gemini CLI")
        rejects(call(["provider":"claude"], language:"zh-Hant"), "Claude Code CLI")
        rejects(call(["provider":"agy"]), "Unknown")
        rejects(call(["provider":"unknown"], language:"zh-Hans"), "不支持")
        clients.formUnion([.claude,.agy])
        precondition(service.loginCommand("gemini") == "'\(executable.path)'")
        rejects(call(["provider":"gemini", "instruction":"login"], language:"zh-Hans"), "复制登录命令")
        precondition(service.availability() == ["codex":true,"gemini":true,"claude":true])
        for client: WritingAssistant.Client in [.codex, .claude, .agy, .gemini] {
            clients.insert(client)
            let provider = client == .agy ? "gemini" : client.rawValue
            let expected: [WritingAssistant.Client] = client == .agy ? [.gemini,.agy] : [client]
            lookups = []
            let actual = try call(["provider":provider, "instruction":"client"]).get() as! String
            precondition(actual == client.rawValue && lookups == expected)
            let minimal = try body(["provider":provider])
            precondition(minimal == insert)
            let context = "@file ⟦SimaQ⟧\n后文 @ 测试"
            let sent = try body(["provider":provider, "mode":"rewrite", "scope":"nearby", "context":context])
            precondition(sent["context"] == context && sent["selection"] == "secret-note")
            for (instruction, expectedError) in [("blank","no text"), ("failure","failed"),
                                                ("incomplete","failed"), ("error","failed"),
                                                ("malformed","failed"), ("size","too long")] {
                lookups = []
                rejects(call(["provider":provider, "instruction":instruction]), expectedError)
                precondition(lookups == expected)
            }
            let folder = try call(["provider":provider, "instruction":"directory"]).get() as! String
            precondition(!FileManager.default.fileExists(atPath:folder))
        }
        let timeout = WritingAssistant(executable:executable, timeout:0.15)
        rejects(call(["instruction":"sleep"], using:timeout), "timed out")
        var first = request, stopped = [Reply]()
        first["instruction"] = "sleep"
        first["scope"] = "article"
        first["context"] = long
        service.generate(first, language:"en") { stopped.append($0) }
        rejects(call(), "previous")
        precondition(!service.cancel(UUID().uuidString))
        precondition(service.cancel(first["id"]))
        precondition(!service.cancel(first["id"]))
        rejects(stopped[0], "stopped")
        let retry = try call(["instruction":"indent"]).get() as! String
        precondition(retry == "  - 子项\n\n**说明**" && stopped.count == 1)
        print("Writing assistant passed: Codex, Claude Code, Gemini CLI, Gemini app, routing, context boundaries, Unicode, output, failures, cleanup, timeout, cancellation and retry")
    }
}
