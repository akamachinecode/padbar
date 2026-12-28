import PadCore
import SwiftUI

/// Pages on the left, the trackpad in the middle and what is selected on the right.
struct EditorView: View {
    @ObservedObject var model: EditorModel
    @State private var isAdding = false

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 260)
        } detail: {
            VStack(spacing: 0) {
                banner
                if model.showsSettings { SettingsForm(model: model) } else { page }
            }
            .navigationTitle(model.showsSettings ? tr("Settings") : model.page.title)
        }
        .toolbar { toolbar }
        .frame(minWidth: 960, minHeight: 600)
    }

    // MARK: - Pages

    private enum Place: Hashable { case page(String), settings }

    private var place: Binding<Place?> {
        Binding(
            get: { model.showsSettings ? .settings : .page(model.page.name) },
            set: { new in
                switch new {
                case .page(let name): model.showsSettings = false; model.pageName = name
                case .settings: model.showsSettings = true
                case nil: break
                }
            }
        )
    }

    private var sidebar: some View {
        List(selection: place) {
            Section(tr("Pages")) {
                ForEach(model.config.pages) { page in
                    Label {
                        Text(page.title)
                    } icon: {
                        if let app = page.apps.first { AppIcon(bundle: app, size: 18) } else { Image(systemName: page.name == Config.generalName ? "square.grid.2x2" : "rectangle.grid.2x2") }
                    }
                    .tag(Place.page(page.name))
                    .contextMenu {
                        if page.name != Config.generalName {
                            Button(tr("Remove the page"), role: .destructive) { model.pageName = page.name; model.removePage() }
                        }
                    }
                }
            }
            Section { Label(tr("Settings"), systemImage: "gearshape").tag(Place.settings) }
        }
        .safeAreaInset(edge: .bottom) {
            Menu {
                Section(tr("Page for an app")) {
                    AppMenu(taken: Set(model.config.pages.flatMap(\.apps))) { model.addPage(app: $0, name: $1); model.showsSettings = false }
                }
                Button(tr("Loose page, to open from a button")) { model.addPage(named: tr("Page")); model.showsSettings = false }
            } label: { Label(tr("Add page"), systemImage: "plus") }
                .menuStyle(.button).buttonStyle(.glass).menuIndicator(.hidden)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - The trackpad

    private var page: some View {
        HStack(spacing: 0) {
            VStack(spacing: 14) {
                PadMap(model: model)
                Text(tr("Hold \(SettingsForm.title(model.config.hold)) and touch the trackpad to select what is under your finger."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { model.selection = nil }
            Divider()
            options.frame(width: 290)
        }
    }

    /// Not an inspector of SwiftUI: in macOS 26, taking it away to show the settings breaks the toolbar.
    private var options: some View {
        Group {
            if let id = model.selection, let control = model.selected {
                Inspector(id: id, control: control, model: model).id("\(model.pageName)/\(id)")
            } else {
                PageForm(model: model).id(model.pageName)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.background.secondary)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button(tr("Undo"), systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.canUndo)
            Button(tr("Redo"), systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.canRedo)
        }
        if !model.showsSettings {
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button(tr("Add a control"), systemImage: "plus") { isAdding = true }
                    .popover(isPresented: $isAdding, arrowEdge: .bottom) {
                        Gallery { item in model.add(item); isAdding = false }
                    }
            }
        }
    }

    // MARK: - What is wrong

    @ViewBuilder
    private var banner: some View {
        if let problem = model.problem {
            notice(problem, tr("The last config that worked is in use. Fix the file or discard your changes.")) {
                Button(tr("Discard the changes")) { model.discardFile() }
            }
        } else if !model.hasPermission {
            notice(
                tr("Padbar needs a permission to work"),
                tr("In System Settings › Privacy & Security › “\(Permission.name)”, turn on Padbar. It starts by itself as soon as you do.")
            ) {
                Button(tr("Open System Settings")) { Permission.ask(); Permission.openSettings() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func notice<Buttons: View>(_ title: String, _ detail: String, @ViewBuilder _ buttons: () -> Buttons) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            buttons()
        }
        .padding(14)
        .background(.fill.tertiary, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 20).padding(.top, 14)
    }
}

/// Everything that can be put on the pad, to pick from.
struct Gallery: View {
    let onPick: (GalleryItem) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(GalleryItem.sections, id: \.title) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title).font(.headline).padding(.leading, 10)
                        ForEach(section.items) { item in
                            Button { onPick(item) } label: { row(item) }.buttonStyle(RowStyle())
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 330, height: 460)
    }

    private func row(_ item: GalleryItem) -> some View {
        HStack(spacing: 12) {
            Symbol(item.control.icon, 15)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background((item.control.tint ?? .gray).gradient, in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                Text(item.detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private struct RowStyle: ButtonStyle {
        @State private var isOver = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, 10).padding(.vertical, 6)
                .contentShape(Rectangle())
                .background(.primary.opacity(configuration.isPressed ? 0.14 : isOver ? 0.07 : 0), in: .rect(cornerRadius: 12))
                .onHover { isOver = $0 }
        }
    }
}
