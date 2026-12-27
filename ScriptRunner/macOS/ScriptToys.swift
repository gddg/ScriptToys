import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var runner = Runner(root: Bundle.main.bundleURL.deletingLastPathComponent())

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        runner.shutdown()
    }
}

@main
struct ScriptToys: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Window("脚本执行器", id: "runner") {
            RunnerView(runner: delegate.runner)
                .preferredColorScheme(theme)
        }
        .defaultSize(width: 660, height: 620)
        .windowResizability(.contentMinSize)
    }

    private var theme: ColorScheme? {
        switch ProcessInfo.processInfo.environment["SCRIPTRUNNER_THEME"]?.lowercased() {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

struct RunnerView: View {
    @ObservedObject var runner: Runner
    @State private var expanded = true
    @State private var follow = true
    private let clock = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private let reloadClock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let warning = runner.warning {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Button {
                expanded.toggle()
            } label: {
                Label("任务操作", systemImage: expanded ? "chevron.down" : "chevron.right")
                    .font(.headline)
            }.buttonStyle(.plain)
            if expanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(runner.jobs.filter(\.continuous)) { job in
                            group(job.title, jobs: [job])
                        }
                        ForEach(manualTitles, id: \.self) { title in
                            group(title, jobs: runner.jobs.filter { !$0.continuous && $0.title == title })
                        }
                    }.padding(.vertical, 6)
                }.frame(minHeight: 100, maxHeight: .infinity)
            }
            if !runner.sessions.isEmpty {
                Divider()
                tabs
                if let current = runner.sessions.first(where: { $0.id == runner.selected }) {
                    HStack {
                        if let job = runner.jobs.first(where: { $0.id == current.id }) {
                            action(job)
                        } else if current.running {
                            action(current.job)
                        }
                        Text(current.status).foregroundStyle(.secondary)
                        Spacer()
                        Toggle("自动滚动", isOn: $follow).toggleStyle(.checkbox)
                    }
                    LogView(text: current.output, follow: follow)
                        .id(current.id)
                        .frame(minHeight: 120, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            if !expanded && runner.sessions.isEmpty { Spacer() }
        }
        .padding()
        .frame(minWidth: 460, minHeight: 420)
        .toolbar {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([runner.configURL])
            } label: {
                Label("在访达中显示配置", systemImage: "folder")
            }.help("在访达中显示 config.json")
        }
        .onReceive(clock) { _ in runner.refresh() }
        .onReceive(reloadClock) { _ in runner.reload() }
    }

    private var manualTitles: [String] {
        var seen = Set<String>()
        return runner.jobs.filter { !$0.continuous && seen.insert($0.title).inserted }.map(\.title)
    }

    private func group(_ title: String, jobs: [Job]) -> some View {
        GroupBox {
            VStack(alignment: .leading) {
                ForEach(jobs) { job in
                    HStack {
                        action(job)
                        Text(runner.session(job)?.status ?? (job.continuous ? "已停止" : ""))
                            .foregroundStyle(.secondary)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
        } label: { Text(title).font(.headline) }
    }

    private func action(_ job: Job) -> some View {
        let running = runner.session(job)?.running == true
        return Button {
            runner.toggle(job)
        } label: {
            Label(running ? job.stopName : job.name, systemImage: running ? "stop.fill" : "play.fill")
        }
        .foregroundStyle(running ? Color.red : Color.accentColor)
        .disabled(runner.disabled(job))
        .help(job.command.joined(separator: " "))
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(runner.sessions) { session in
                        HStack(spacing: 6) {
                            Button {
                                runner.selected = session.id
                            } label: {
                                HStack {
                                    Circle().fill(session.running ? Color.green : .secondary)
                                        .frame(width: 8, height: 8)
                                    Text(session.job.title)
                                }
                            }
                            if !session.running {
                                Button { runner.close(session) } label: { Image(systemName: "xmark") }
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(7)
                        .background(runner.selected == session.id ? Color.accentColor.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .id(session.id)
                    }
                }
            }.onChange(of: runner.selected) { id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }
}

struct LogView: NSViewRepresentable {
    let text: String
    let follow: Bool

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 360, height: 120))
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.isRichText = false
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.textContainerInset = NSSize(width: 6, height: 6)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        let offset = scroll.contentView.bounds.origin
        view.string = text
        if follow {
            view.scrollToEndOfDocument(nil)
        } else {
            scroll.contentView.scroll(to: offset)
        }
    }
}
