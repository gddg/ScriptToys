// Evaluated on every layout change. Save this file to replace the live window content.
const rect = $.NSMakeRect
const root = $.NSView.alloc.initWithFrame(rect(0, 21, width, height - 21))
const top = height - 21
const padded = width - 32
const hasOutput = model.tabs.length > 0

function label(parent, title, frame, heading = false) {
    const field = $.NSTextField.labelWithString(title)
    field.frame = frame
    field.lineBreakMode = $.NSLineBreakByTruncatingTail
    if (heading) field.font = $.NSFont.boldSystemFontOfSize(15)
    else field.textColor = $.NSColor.secondaryLabelColor
    parent.addSubview(field)
    return field
}

function button(parent, title, frame, click) {
    const control = $.NSButton.buttonWithTitleTargetAction(title, target, 'clicked:')
    control.frame = frame
    control.tag = actions.push(click) - 1
    control.bezelStyle = $.NSBezelStyleRounded
    control.lineBreakMode = $.NSLineBreakByTruncatingTail
    control.toolTip = title
    parent.addSubview(control)
    return control
}

function action(parent, job, x, y, w) {
    const control = button(parent, job.label, rect(x, y, w, 32), job.click)
    control.enabled = !job.disabled
    control.toolTip = job.path
    if (job.running) control.contentTintColor = $.NSColor.systemRedColor
}

function scroll(frame, horizontal = false) {
    const area = $.NSScrollView.alloc.initWithFrame(frame)
    area.hasHorizontalScroller = horizontal
    area.hasVerticalScroller = !horizontal
    area.autohidesScrollers = true
    area.drawsBackground = false
    root.addSubview(area)
    return area
}

button(root, (model.expanded ? '▾  ' : '▸  ') + '任务操作', rect(10, top - 40, 116, 32), model.collapse)
button(root, '显示配置', rect(width - 116, top - 40, 106, 32), model.reveal)

let tasks, log
const split = hasOutput ? Math.round(top * 0.46) : 0
if (model.expanded) {
    tasks = scroll(rect(16, split + 6, padded, top - split - 52))
    const groups = []
    const manual = new Map()
    for (const job of model.jobs) {
        if (job.continuous) groups.push([job])
        else {
            if (!manual.has(job.title)) manual.set(job.title, [])
            manual.get(job.title).push(job)
        }
    }
    groups.push(...manual.values())
    const total = groups.length * 37 + model.jobs.length * 34
    let y = Math.max(total, tasks.contentSize.height)
    const list = $.NSView.alloc.initWithFrame(rect(0, 0, padded - 18, y))
    tasks.documentView = list
    for (const group of groups) {
        y -= 28
        label(list, group[0].title, rect(2, y, padded - 28, 22), true)
        for (const job of group) {
            y -= 34
            const w = Math.min(240, padded * 0.46)
            action(list, job, 0, y, w)
            const status = label(list, job.status, rect(w + 10, y + 7, padded - w - 32, 19))
            if (job.running) status.textColor = $.NSColor.systemGreenColor
        }
        y -= 9
    }
    tasks.contentView.scrollToPoint($.NSMakePoint(0, Math.max(0, total - tasks.contentSize.height)))
}

if (hasOutput) {
    const bar = model.expanded ? split : top - 44
    const tabs = scroll(rect(14, bar - 42, padded, 42), true)
    const tabWidth = 160
    const strip = $.NSView.alloc.initWithFrame(rect(0, 0, tabWidth * model.tabs.length, 30))
    tabs.documentView = strip
    model.tabs.forEach((tab, index) => {
        const x = index * tabWidth
        const title = (tab.running ? '●  ' : '') + tab.title
        const control = button(strip, title, rect(x, 0, tab.running ? 158 : 126, 30), tab.select)
        if (tab.active) {
            control.bezelColor = $.NSColor.controlAccentColor
            control.scrollRectToVisible(control.bounds)
        }
        if (!tab.running) button(strip, '×', rect(x + 122, 0, 36, 30), tab.close)
    })
    if (model.current) action(root, model.current, 10, bar - 76, 180)
    label(root, model.status, rect(198, bar - 69, width - 340, 20))
    const follow = button(root, '自动滚动', rect(width - 114, bar - 74, 104, 26), model.toggleFollow)
    follow.setButtonType($.NSButtonTypeSwitch)
    follow.state = model.follow ? 1 : 0

    const output = scroll(rect(16, 0, padded, bar - 82))
    output.drawsBackground = true
    output.borderType = $.NSBezelBorder
    log = $.NSTextView.alloc.initWithFrame(rect(0, 0, output.contentSize.width, output.contentSize.height))
    log.editable = false
    log.richText = false
    log.verticallyResizable = true
    log.autoresizingMask = $.NSViewWidthSizable
    log.textContainer.widthTracksTextView = true
    log.textContainerInset = $.NSMakeSize(6, 7)
    log.font = $.NSFont.monospacedSystemFontOfSizeWeight(13, 0)
    output.documentView = log
}
return { root, tasks, log }
