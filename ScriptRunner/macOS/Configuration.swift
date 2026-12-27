import Foundation

struct RunnerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

private struct Configuration: Decodable {
    struct Options: Decodable {
        let useBuiltInOutput: Bool?
        let outputEncoding, macOSOutputEncoding: EncodingName?
    }

    struct Item: Decodable {
        let id, title, displayName, stopDisplayName: String?
        let scriptPath: String
        let macOSScriptPath: String?
        let autoStart, useBuiltInOutput: Bool?
        let outputEncoding, macOSOutputEncoding: EncodingName?
    }

    let ui: Options?
    let longRunning, oneTime: [Item]?
}

private struct EncodingName: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        if let page = try? field.decode(Int.self) {
            value = String(page)
        } else {
            value = try field.decode(String.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

struct Job: Identifiable {
    let id: [String]
    let continuous: Bool
    let title, name, stopName: String
    let command: [String]
    let autoStart, capture: Bool
    let encoding: String.Encoding

    static func load(_ data: Data, root: URL) throws -> [Job] {
        let config = try JSONDecoder().decode(Configuration.self, from: data)
        let global = config.ui?.macOSOutputEncoding ?? config.ui?.outputEncoding
        let defaultEncoding = try encoding(named: global?.value ?? "UTF-8")
        var counts: [[String]: Int] = [:]
        var jobs: [Job] = []
        for (continuous, items) in [(true, config.longRunning), (false, config.oneTime)] {
            for item in items ?? [] {
                let (file, command) = try parse(item.scriptPath, override: item.macOSScriptPath, root: root)
                let outputEncoding = item.macOSOutputEncoding ?? item.outputEncoding
                let explicit = item.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                var key = [continuous ? "longRunning" : "oneTime"]
                if explicit.isEmpty {
                    key += [item.title ?? "", item.displayName ?? "", item.stopDisplayName ?? ""] + command
                    let occurrence = counts[key, default: 0]
                    counts[key] = occurrence + 1
                    key.append(String(occurrence))
                } else {
                    key.append(explicit.lowercased())
                    guard counts[key] == nil else { throw RunnerError("任务 id 重复 \(explicit)") }
                    counts[key] = 1
                }
                let name = item.displayName ?? file.lastPathComponent
                jobs.append(Job(id: key, continuous: continuous, title: item.title ?? name,
                                name: name, stopName: item.stopDisplayName ?? "停止",
                                command: command, autoStart: continuous && item.autoStart == true,
                                capture: item.useBuiltInOutput ?? config.ui?.useBuiltInOutput ?? true,
                                encoding: try outputEncoding.map { try encoding(named: $0.value) } ?? defaultEncoding))
            }
        }
        return jobs
    }

    private static func encoding(named name: String) throws -> String.Encoding {
        let cf: CFStringEncoding
        if let page = UInt32(name) {
            cf = CFStringConvertWindowsCodepageToEncoding(page)
        } else {
            cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        }
        guard cf != kCFStringEncodingInvalidId else { throw RunnerError("未知编码 \(name)") }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    // Split quoted arguments without evaluating shell expressions.
    private static func parse(_ input: String, override: String?, root: URL) throws -> (URL, [String]) {
        var parts: [String] = []
        var word: String?
        var quote: Character?
        var escaped = false
        for char in input {
            if escaped {
                escaped = false
            } else if char == "\\" && quote != "'" {
                escaped = true
                continue
            } else if char == quote {
                quote = nil
                continue
            } else if quote == nil {
                if char == "\"" || char == "'" {
                    quote = char
                    word = word ?? ""
                    continue
                }
                if char.isWhitespace {
                    if let word { parts.append(word) }
                    word = nil
                    continue
                }
            }
            if word == nil { word = "" }
            word?.append(char)
        }
        if let word { parts.append(word) }
        guard !escaped, quote == nil, let first = parts.first, !first.isEmpty, !input.contains("\0")
        else { throw RunnerError("scriptPath 格式错误 \(input)") }
        let path = override ?? first
        guard !path.isEmpty, !path.contains("\0") else { throw RunnerError("macOSScriptPath 格式错误") }
        let file = URL(fileURLWithPath: (path as NSString).expandingTildeInPath,
                       relativeTo: root).standardizedFileURL
        parts[0] = file.path
        let interpreter: [String]
        switch file.pathExtension.lowercased() {
        case "sh": interpreter = ["/bin/sh"]
        case "bash": interpreter = ["/bin/bash"]
        case "zsh": interpreter = ["/bin/zsh"]
        case "ps1": interpreter = ["/usr/bin/env", "pwsh", "-NoProfile", "-File"]
        case "py": interpreter = ["/usr/bin/env", "python3", "-u"]
        default: interpreter = []
        }
        return (file, interpreter + parts)
    }
}
