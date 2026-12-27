ObjC.import('AppKit')

function readSource(path) {
    const text = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null).js
    if (text == null) throw Error('无法读取 ' + path)
    return text
}

const { parseConfig, Session } = new Function(readSource('macOS/tasks.js'))()
const configPath = 'Windows/config.json'
const app = $.NSApplication.sharedApplication
const sessions = new Map()
let window, observer, timer, warning, view, render
let jobs = []
let selected = null
let expanded = true
let follow = true
let lastSource, lastConfig, nextCheck = 0
let dirty = false

function toggle(job) {
    const current = sessions.get(job.id)
    if (current && current.running) {
        current.stop()
    } else {
        if (!job.continuous && manualBusy()) return
        sessions.set(job.id, new Session(job, observer, current?.output))
    }
    selected = job.id
    dirty = true
}

function manualBusy() {
    return Array.from(sessions.values()).some(s => s.running && !s.job.continuous)
}

function showOutput() {
    const active = sessions.get(selected)
    if (!view || !active || !view.log) return
    view.log.string = active.output
    if (follow) view.log.scrollRangeToVisible($.NSMakeRange(active.output.length, 0))
}

function modelFor(items) {
    const busy = manualBusy()
    const configured = new Set(items.map(job => job.id))
    const retired = []
    for (const [id, session] of sessions) {
        if (!session.running || configured.has(id)) continue
        retired.push({
            title: session.job.title, pid: session.task.processIdentifier,
            status: session.status, stopping: !!session.deadline,
            stop() { session.stop() }
        })
    }
    function action(job) {
        const session = sessions.get(job.id)
        const running = session && session.running
        return {
            title: job.title, continuous: job.continuous, path: job.argv.join(' '),
            label: running ? job.stop : job.name,
            status: session ? session.status : (job.continuous ? '已停止' : ''),
            running: !!running, disabled: running ? !!session.deadline : (!job.continuous && busy),
            click: () => toggle(job)
        }
    }
    const tabs = Array.from(sessions, ([id, session]) => ({
        title: session.job.title, active: id === selected, running: session.running, status: session.status,
        select() { selected = id },
        close() {
            if (session.running) return
            sessions.delete(id)
            if (id === selected) selected = Array.from(sessions.keys()).pop() || null
        }
    }))
    const active = sessions.get(selected)
    const current = items.find(job => job.id === selected)
    return {
        jobs: items.map(action), retired, tabs, expanded, follow, dark: isDark(),
        current: current ? action(current) : (active && active.running ? action(active.job) : null),
        status: active ? active.status : '',
        collapse() { expanded = !expanded },
        toggleFollow() { follow = !follow },
        reveal() {
            const path = $.NSFileManager.defaultManager.currentDirectoryPath.stringByAppendingPathComponent(configPath)
            $.NSWorkspace.sharedWorkspace.selectFileInFileViewerRootedAtPath(path, '')
        }
    }
}

function isDark() {
    return /Dark/.test(window.effectiveAppearance.name.js)
}

// Prepare the entire replacement offscreen. Retain the previous tree and callbacks on error.
function install(factory, items) {
    const size = window.contentView.bounds.size
    const actions = []
    const candidate = factory(modelFor(items), size.width, size.height, observer, actions)
    if (!candidate || !candidate.root || !candidate.root.isKindOfClass($.NSView) ||
        (selected && (!candidate.log || !candidate.log.isKindOfClass($.NSTextView)))) {
        throw Error('ui.js 必须返回 root 视图和活动任务的 log 文本框')
    }
    candidate.actions = actions
    candidate.size = size
    candidate.dark = isDark()
    let offset = 0
    if (view && view.tasks) {
        const visible = view.tasks.documentVisibleRect
        offset = view.tasks.documentView.frame.size.height - visible.origin.y - visible.size.height
    }
    if (view) window.contentView.replaceSubviewWith(view.root, candidate.root)
    else window.contentView.addSubviewPositionedRelativeTo(candidate.root, $.NSWindowBelow, warning)
    const previous = view
    view = candidate
    if (view.tasks) {
        const area = view.tasks
        const limit = Math.max(0, area.documentView.frame.size.height - area.contentSize.height)
        area.contentView.scrollToPoint($.NSMakePoint(0, Math.max(0, limit - offset)))
        area.reflectScrolledClipView(area.contentView)
    }
    showOutput()
    if (!follow && previous && previous.log && view.log && previous.selected === selected) {
        view.log.scrollPoint(previous.log.visibleRect.origin)
    }
    view.selected = selected
    dirty = false
}

function report(error) {
    warning.stringValue = '更新失败 · ' + error.message
    warning.toolTip = String(error)
    warning.hidden = false
    console.log(String(error))
}

function reload() {
    let source, config
    try {
        source = readSource('macOS/ui.js')
        config = readSource(configPath)
    } catch (error) {
        lastConfig = null
        throw error
    }
    if (source === lastSource && config === lastConfig) return
    lastSource = source
    lastConfig = config
    const items = parseConfig(config, $(configPath).stringByDeletingLastPathComponent)
    const factory = new Function('model', 'width', 'height', 'target', 'actions', source)
    const first = !render
    install(factory, items)
    render = factory
    jobs = items
    warning.hidden = true
    if (first) jobs.filter(job => job.autoStart).forEach(toggle)
}

function tick() {
    for (const session of sessions.values()) {
        if (session.refresh()) dirty = true
    }
    if (Date.now() >= nextCheck) {
        nextCheck = Date.now() + 700
        try { reload() } catch (error) { report(error) }
    }
    const size = window.contentView.bounds.size
    if (render && (dirty || isDark() !== view.dark || size.width !== view.size.width || size.height !== view.size.height)) {
        install(render, jobs)
    }
}

function shutdown() {
    if (timer) timer.invalidate
    for (const session of sessions.values()) session.stop(true)
}

function callback(fn) {
    return { types: ['void', ['id']], implementation(sender) {
        try { fn(sender) } catch (error) { report(error) }
    } }
}

ObjC.registerSubclass({
    name: 'ScriptToysController',
    methods: {
        'tick:': callback(tick),
        'clicked:': callback(sender => {
            view.actions[Number(sender.tag)]()
            dirty = true
        }),
        'dataReady:': callback(notification => {
            for (const [id, session] of sessions) {
                if (session.reader && session.reader.isEqual(notification.object)) {
                    session.read()
                    if (selected === id) showOutput()
                    break
                }
            }
        }),
        'quit:': callback(() => app.terminate(null)),
        'shutdown:': callback(shutdown)
    }
})

function setupWindow() {
    $.NSProcessInfo.processInfo.processName = 'ScriptToys'
    app.setActivationPolicy($.NSApplicationActivationPolicyRegular)
    observer = $.ScriptToysController.new
    const menu = $.NSMenu.new
    const appItem = $.NSMenuItem.new
    menu.addItem(appItem)
    appItem.submenu = $.NSMenu.new
    appItem.submenu.addItemWithTitleActionKeyEquivalent('退出 ScriptToys', 'terminate:', 'q')
    const edit = $.NSMenuItem.new
    menu.addItem(edit)
    edit.submenu = $.NSMenu.alloc.initWithTitle('编辑')
    edit.submenu.addItemWithTitleActionKeyEquivalent('复制', 'copy:', 'c')
    edit.submenu.addItemWithTitleActionKeyEquivalent('全选', 'selectAll:', 'a')
    app.mainMenu = menu

    const style = $.NSWindowStyleMaskTitled | $.NSWindowStyleMaskClosable |
        $.NSWindowStyleMaskResizable | $.NSWindowStyleMaskMiniaturizable
    window = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer(
        $.NSMakeRect(0, 0, 748, 530), style, $.NSBackingStoreBuffered, false)
    window.title = '脚本执行器'
    window.contentMinSize = $.NSMakeSize(500, 420)
    window.releasedWhenClosed = false
    window.center
    const theme = ($.NSProcessInfo.processInfo.environment.objectForKey('SCRIPTRUNNER_THEME').js || '').toLowerCase()
    if (theme === 'dark' || theme === 'light') {
        window.appearance = $.NSAppearance.appearanceNamed(theme === 'dark' ? $.NSAppearanceNameDarkAqua : $.NSAppearanceNameAqua)
    }
    warning = $.NSTextField.labelWithString('')
    warning.frame = $.NSMakeRect(16, 2, 648, 19)
    warning.autoresizingMask = $.NSViewWidthSizable
    warning.textColor = $.NSColor.systemOrangeColor
    warning.hidden = true
    window.contentView.addSubview(warning)
    const center = $.NSNotificationCenter.defaultCenter
    center.addObserverSelectorNameObject(observer, 'quit:', $.NSWindowWillCloseNotification, window)
    center.addObserverSelectorNameObject(observer, 'shutdown:', $.NSApplicationWillTerminateNotification, app)
}

function run() {
    setupWindow()
    tick()
    timer = $.NSTimer.scheduledTimerWithTimeIntervalTargetSelectorUserInfoRepeats(0.15, observer, 'tick:', null, true)
    window.makeKeyAndOrderFront(null)
    app.activateIgnoringOtherApps(true)
    app.run
}
