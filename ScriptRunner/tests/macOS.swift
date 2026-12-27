import Foundation

@main
struct MacTests {
    static func main() throws {
        let files = FileManager.default
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }

        let config = root.appendingPathComponent("config.json")
        try files.copyItem(at: source.appendingPathComponent("config.json"), to: config)
        try files.copyItem(at: source.appendingPathComponent("scripts"), to: root.appendingPathComponent("scripts"))
        let runner = Runner(root: root)
        defer { runner.shutdown() }

        func wait(_ condition: () -> Bool) throws {
            let deadline = Date().addingTimeInterval(5)
            while !condition() {
                guard Date() < deadline else { throw RunnerError("超时 \(runner.sessions.map(\.status))") }
                RunLoop.current.run(until: Date().addingTimeInterval(0.02))
                runner.refresh()
            }
        }

        assert(runner.jobs.count == 5 && Set(runner.jobs.map(\.id)).count == 5)
        let first = runner.sessions[0]
        try wait { first.output.contains("18:00") }
        runner.toggle(runner.jobs[1])
        runner.toggle(runner.jobs[2])
        assert(runner.disabled(runner.jobs[3]))
        let manual = runner.sessions[2]
        try wait { !manual.running }
        assert(manual.output.contains("任务执行完成！") && !runner.disabled(runner.jobs[3]))
        runner.close(manual)
        runner.toggle(runner.jobs[1])
        try wait { !runner.sessions[1].running }
        assert(first.running)

        for bad in ["{", #"{"oneTime":[{"id":"x","scriptPath":"a"},{"id":"x","scriptPath":"b"}]}"#] {
            try Data(bad.utf8).write(to: config)
            runner.reload()
            assert(runner.warning != nil && runner.jobs.count == 5 && first.running)
        }
        let script = root.appendingPathComponent("test script.sh")
        try Data(#"printf '%s' "$1"; printf '\344' >&2; sleep 0.2; printf '\270\255'; exit 7"#.utf8).write(to: script)
        let updated = #"{"ui":{"outputEncoding":936,"macOSOutputEncoding":"UTF-8"},"oneTime":[{"scriptPath":"test.ps1 'a b'","macOSScriptPath":"test script.sh"}]}"#
        try Data(updated.utf8).write(to: config)
        runner.reload()
        assert(runner.warning == nil && runner.jobs.count == 1 && first.running)
        runner.toggle(first.job)
        runner.toggle(runner.jobs[0])
        let last = runner.sessions.last!
        try wait { !last.running && !first.running }
        assert(last.output == "a b中" && last.status == "退出码 7")
        let shared = #"{"oneTime":[{"scriptPath":"'test script.sh' 'a b'","outputEncoding":65001}]}"#
        let sharedJobs = try Job.load(Data(shared.utf8), root: root)
        assert(sharedJobs.first?.command == last.job.command && sharedJobs.first?.encoding == .utf8)
        print("macOS 任务测试通过")
    }
}
