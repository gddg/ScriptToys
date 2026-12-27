import Foundation
import Combine

final class Session: Identifiable {
    let job: Job
    var id: Job.ID { job.id }
    private let process = Process()
    private var reader: FileHandle?
    private var buffer = Data()
    private var target: pid_t = 0
    private var deadline: TimeInterval?
    private(set) var running = false
    private(set) var status = ""
    private(set) var output = ""
    var stopping: Bool { deadline != nil && running }

    init(_ job: Job, root: URL) {
        self.job = job
        process.currentDirectoryURL = root
        process.executableURL = URL(fileURLWithPath: job.command[0])
        process.arguments = Array(job.command.dropFirst())
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (environment["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        do {
            if job.capture {
                let pipe = Pipe()
                let fd = pipe.fileHandleForReading.fileDescriptor
                guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw RunnerError("无法读取输出") }
                reader = pipe.fileHandleForReading
                process.standardOutput = pipe
                process.standardError = pipe
            }
            try process.run()
            let pid = process.processIdentifier
            target = getpgid(pid) == pid ? -pid : pid
            running = true
            status = "运行中"
        } catch {
            status = "启动失败"
            output = error.localizedDescription
        }
    }

    func stop(force: Bool = false) {
        guard running else { return }
        if force || !stopping {
            if target < 0 || process.isRunning { kill(target, force ? SIGKILL : SIGTERM) }
            deadline = ProcessInfo.processInfo.systemUptime + 1.5
            status = "正在停止"
        }
    }

    // Drain a bounded amount per UI tick, retaining incomplete multibyte characters.
    func refresh() -> Bool {
        guard running else { return false }
        if let deadline, ProcessInfo.processInfo.systemUptime >= deadline {
            stop(force: true)
        }
        let exited = !process.isRunning
        var changed = false
        if let reader {
            var bytes = [UInt8](repeating: 0, count: 65536)
            let size = read(reader.fileDescriptor, &bytes, bytes.count)
            if size > 0 {
                buffer.append(contentsOf: bytes.prefix(size))
                flush(final: false)
                changed = true
            }
            if size > 0 || (size < 0 && errno == EINTR) { return changed }
        }
        guard exited else { return changed }
        if stopping && target < 0 && kill(target, 0) == 0 { return changed }
        flush(final: true)
        reader = nil
        let code = process.terminationStatus
        status = stopping ? "已停止" : (code == 0 ? "已完成" : "退出码 \(code)")
        running = false
        return true
    }

    private func flush(final: Bool) {
        guard !buffer.isEmpty else { return }
        for tail in 0...(final ? 0 : min(3, buffer.count)) {
            if let text = String(data: buffer.dropLast(tail), encoding: job.encoding) {
                output += text
                buffer = Data(buffer.suffix(tail))
                break
            }
        }
        if final || buffer.count > 3 {
            output += String(decoding: buffer, as: UTF8.self)
            buffer.removeAll()
        }
        if output.utf8.count > 256_000 { output = String(output.suffix(100_000)) }
    }
}

final class Runner: ObservableObject {
    let root: URL
    var configURL: URL { root.appendingPathComponent("config.json") }
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var sessions: [Session] = []
    @Published var selected: Job.ID?
    @Published private(set) var warning: String?
    private var lastData: Data?
    private var loaded = false

    init(root: URL) {
        self.root = root
        reload()
    }

    func reload() {
        do {
            let data = try Data(contentsOf: configURL)
            guard data != lastData else { return }
            lastData = data
            jobs = try Job.load(data, root: root)
            warning = nil
            if !loaded {
                loaded = true
                jobs.filter(\.autoStart).forEach(toggle)
            }
        } catch {
            if !(error is DecodingError || error is RunnerError) { lastData = nil }
            let message = error is DecodingError ? "请检查 JSON 语法和字段类型" : error.localizedDescription
            if warning != message { warning = message }
        }
    }

    func session(_ job: Job) -> Session? { sessions.first { $0.id == job.id } }

    func disabled(_ job: Job) -> Bool {
        if let current = session(job), current.running { return current.stopping }
        return !job.continuous && sessions.contains { $0.running && !$0.job.continuous }
    }

    func toggle(_ job: Job) {
        guard !disabled(job) else { return }
        selected = job.id
        if let current = session(job), current.running {
            current.stop()
            objectWillChange.send()
        } else {
            sessions.removeAll { $0.id == job.id }
            sessions.append(Session(job, root: root))
        }
    }

    func close(_ session: Session) {
        guard !session.running else { return }
        sessions.removeAll { $0 === session }
        if selected == session.id { selected = sessions.last?.id }
    }

    func refresh() {
        var changed = false
        for session in sessions where session.refresh() { changed = true }
        if changed { objectWillChange.send() }
    }

    func shutdown() {
        sessions.forEach { $0.stop(force: true) }
    }
}
