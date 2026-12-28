import AppKit
import PadCore
import ScreenCaptureKit

/// Where the page is in the window of a browser, to take a picture of it.
struct PageView: @unchecked Sendable {
    let window: CGWindowID?
    /// Where the page is in its window, 0...1.
    let page: CGRect
    /// No pictures are taken of private windows.
    let isPrivate: Bool

    init?(_ app: AppList.App) {
        let element = app.element
        guard let window: AXUIElement = element.read(kAXFocusedWindowAttribute) ?? element.read(kAXMainWindowAttribute), let frame = window.frame else { return nil }
        let page = Self.page(of: window, frame)
        self.window = Self.windowID(app.pid, at: frame)
        self.page = CGRect(
            x: (page.minX - frame.minX) / frame.width, y: (page.minY - frame.minY) / frame.height,
            width: page.width / frame.width, height: page.height / frame.height
        )
        isPrivate = Self.isPrivate(window.read(kAXTitleAttribute) ?? "")
    }

    private static func page(of window: AXUIElement, _ frame: CGRect) -> CGRect {
        var page = CGRect.null, bars = frame.minY
        var row: [AXUIElement] = window.read(kAXChildrenAttribute) ?? []
        // Level by level, without going into the pages, which can be huge.
        for _ in 0..<12 where !row.isEmpty {
            var next: [AXUIElement] = []
            for element in row {
                switch element.read(kAXRoleAttribute) as String? {
                // In Safari it holds the page; in the others, only the tabs.
                case kAXTabGroupRole where (element.frame?.height ?? 0) > frame.height / 2: next += element.read(kAXChildrenAttribute) ?? []
                case kAXToolbarRole, kAXTabGroupRole: bars = max(bars, element.frame?.maxY ?? 0)
                case kAXScrollAreaRole:
                    if let area = element.frame, page.isNull || area.width * area.height > page.width * page.height { page = area }
                case kAXGroupRole, kAXSplitGroupRole: next += element.read(kAXChildrenAttribute) ?? []
                default: break
                }
            }
            row = next
        }
        // Some do not say where the page is: then it is what the bars leave, unless they are at a side.
        if page.isNull, bars < frame.minY + frame.height / 4 { page = CGRect(x: frame.minX, y: bars, width: frame.width, height: frame.maxY - bars) }
        page = page.intersection(frame)
        return page.isEmpty ? frame : page
    }

    /// "Page - Browser (Incognito)", in any language close to it.
    static func isPrivate(_ title: String) -> Bool {
        let title = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return ["(incogni", "(inprivate", "(private", "(privad", "private browsing", "navegacion privada"].contains { title.contains($0) }
    }

    private static func windowID(_ pid: pid_t, at frame: CGRect) -> CGWindowID? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.first {
            guard $0[kCGWindowOwnerPID] as? pid_t == pid, let bounds = $0[kCGWindowBounds] else { return false }
            return CGRect(dictionaryRepresentation: bounds as! CFDictionary) == frame
        }?[kCGWindowNumber] as? CGWindowID
    }

    /// The page on screen, small. Only that window is looked at, so nothing over it comes out.
    func photograph() async -> NSImage? {
        guard let window, let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let target = content.windows.first(where: { $0.windowID == window }) else { return nil }
        let scale = Self.width / (target.frame.width * page.width)
        let settings = SCStreamConfiguration()
        settings.width = Int(target.frame.width * scale)
        settings.height = Int(target.frame.height * scale)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: settings)
        else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let part = CGRect(x: page.minX * size.width, y: page.minY * size.height, width: page.width * size.width, height: page.height * size.height)
        guard let picture = image.cropping(to: part.integral), !Self.isBlank(picture) else { return nil }
        return NSImage(cgImage: picture, size: .zero)
    }

    /// A page that has not been drawn yet, which is one flat colour.
    static func isBlank(_ image: CGImage) -> Bool {
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let first = bitmap.colorAt(x: 0, y: 0) else { return true }
        for y in stride(from: 0, to: image.height, by: 5) {
            for x in stride(from: 0, to: image.width, by: 5) where bitmap.colorAt(x: x, y: y) != first { return false }
        }
        return true
    }

    /// In pixels: twice what it takes on the panel.
    private static let width = 360.0
}

/// What the app in front has open, with a picture of each page in the browsers. Most of them have none
/// of the tabs that are not on screen, so it is taken while they are. The pictures stay in memory and
/// go with Padbar.
@MainActor
final class AppLists {
    private var app: AppList.App?
    /// The last one of each app, to have something to show while it is read again.
    private var known: [String: AppList] = [:]
    private var pictures: [AnyHashable: NSImage] = [:]
    private let queue = DispatchQueue(label: "padbar.lists", qos: .userInteractive)
    /// Each reading, to forget the ones that come late.
    private var turn = 0
    private var look: Timer?
    /// The last page seen, to not look again at one that has not changed.
    private var seen: (title: String, time: Double) = ("", -.infinity)
    private static let most = 80

    private static var front: AppList.App? { AppList.App(NSWorkspace.shared.frontmostApplication) }

    func chooser(_ choice: Choice) -> Chooser {
        guard let list = app.flatMap({ known[$0.bundle] }) else { return Chooser(choice, items: []) }
        return Chooser(choice, items: list.items.map {
            .init(id: $0.id.hashValue, name: $0.name, detail: $0.detail, picture: .page(pictures[$0.id]))
        }, index: list.selected)
    }

    /// Answers when it is known, and again with the pictures if it is going to show them.
    func read(pictured: Bool, _ changed: @escaping @MainActor () -> Void) {
        app = Self.front
        guard let app else { return }
        turn += 1
        if known[app.bundle] != nil { changed() }
        AppList.wake(app)
        // One that was asleep takes two seconds.
        read(app, turn: turn, tries: 12, pictured: pictured, changed)
    }

    private func read(_ app: AppList.App, turn: Int, tries: Int, pictured: Bool, _ changed: @escaping @MainActor () -> Void) {
        queue.async { [weak self] in
            let list = AppList.read(app)
            DispatchQueue.main.async {
                guard let self, turn == self.turn else { return }
                guard let list else {
                    guard tries > 0 else { self.known[app.bundle] = nil; return changed() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        guard let self, turn == self.turn else { return }
                        read(app, turn: turn, tries: tries - 1, pictured: pictured, changed)
                    }
                    return
                }
                self.known[app.bundle] = list
                changed()
                if pictured { self.photograph(list, app, changed) }
            }
        }
    }

    /// Whatever is still being read is not wanted any more.
    func stop() { turn += 1 }

    func open(_ item: Chooser.Item) {
        guard let app, let item = known[app.bundle]?.items.first(where: { $0.id.hashValue == item.id }) else { return }
        let open = UncheckedSendable(item.open)
        queue.async { open.value() }
    }

    /// Asked as soon as an app comes to the front, so that its list is ready when the panel opens.
    func wake() { if let app = Self.front { AppList.wake(app) } }

    /// Tabs change after a click or a key, so that is when to look, once the page has had time to appear.
    func lookSoon() {
        guard look == nil else { return }
        look = .scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.look = nil
                self?.lookNow()
            }
        }
    }

    private func lookNow() {
        guard Permission.seesScreen, let app = Self.front, app.bundle != Ardia.bundle else { return }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        // In full screen the bar that comes down is a window too, without a title.
        let title = windows.lazy.filter { $0[kCGWindowOwnerPID] as? pid_t == app.pid }.compactMap { $0[kCGWindowName] as? String }.first { !$0.isEmpty } ?? ""
        guard title != seen.title || Trackpad.now - seen.time > 15 else { return }
        seen = (title, Trackpad.now)
        queue.async { [weak self] in
            guard let list = AppList.read(app) else { return }
            DispatchQueue.main.async { self?.photograph(list, app) {} }
        }
    }

    private func photograph(_ list: AppList, _ app: AppList.App, _ changed: @escaping @MainActor () -> Void) {
        if list.items.contains(where: { $0.picture != nil }) { return askForPictures(list, changed) }
        guard Permission.seesScreen, let selected = list.selected else { return }
        let tab = list.items[selected].id
        Task { [weak self, queue] in
            func now<T>(_ read: @escaping () -> T) async -> T {
                let read = UncheckedSendable(read)
                return await withCheckedContinuation { answer in queue.async { answer.resume(returning: UncheckedSendable(read.value())) } }.value
            }
            guard let view = await now({ PageView(app) }), !view.isPrivate, let picture = await view.photograph() else { return }
            // The tab may have changed while the picture was taken.
            let after = await now { AppList.read(app) }
            guard let self, let after, let selected = after.selected, after.items[selected].id == tab else { return }
            keep(picture, of: tab, among: after)
            changed()
        }
    }

    /// The app has them, also of the pages that are not on screen.
    private func askForPictures(_ list: AppList, _ changed: @escaping @MainActor () -> Void) {
        let near = list.items.enumerated().sorted { abs($0.offset - (list.selected ?? 0)) < abs($1.offset - (list.selected ?? 0)) }
        for item in near.lazy.map(\.element).filter({ $0.picture != nil }).prefix(12) {
            let id = UncheckedSendable(item.id), take = UncheckedSendable(item.picture!)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let picture = take.value().map(UncheckedSendable.init) else { return }
                DispatchQueue.main.async {
                    self?.keep(picture.value, of: id.value, among: list)
                    changed()
                }
            }
        }
    }

    private func keep(_ picture: NSImage, of id: AnyHashable, among list: AppList) {
        if pictures.count >= Self.most { pictures = pictures.filter { old in list.items.contains { $0.id == old.key } } }
        pictures[id] = picture
    }
}

/// For what crosses queues without being shared.
private struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}
