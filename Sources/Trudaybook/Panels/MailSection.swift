import SwiftUI
import TrudaybookCore

extension AppModel {
    /// Главная папка роли; при нескольких ящиках — общая для всех.
    func mainMailFolder(_ role: MailFolder.Role) -> MailFolder? {
        let all = orderedFolders.filter { $0.role == role }
        return all.first(where: { $0.accountName == nil }) ?? all.first
    }
}

/// Раздел «Почта»: дерево папок, список писем и письмо — на всё окно.
/// Список тот же, что на домашней (свайпы, перетаскивание, отмена), только
/// без вкладок: папки — деревом слева, его можно спрятать.
struct MailSectionView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("mailFoldersHidden") private var foldersHidden = false
    @AppStorage("mailFolderWidth") private var preferredFolderWidth: Double = 0
    @AppStorage("mailListWidth") private var preferredListWidth: Double = 0
    @ViewState private var compactFolders = false
    @ViewState private var resizingListWidth: CGFloat?

    static let foldersWidth: CGFloat = 240

    var body: some View {
        SectionPage(.mail) {
            MailQuickActions()
            if !model.isShowingDrafts {
                ViewThatFits(in: .horizontal) {
                    viewPicker.labelStyle(.titleAndIcon)
                    viewPicker.labelStyle(.titleOnly)
                    viewPicker.labelStyle(.iconOnly)
                }
                .tourSpot(.mailView)
            }
            Button { model.showSavedFilters() } label: { Label("Фильтры", systemImage: "line.3.horizontal.decrease") }
                .disabled(model.draft != nil)
            MailStatus()
                .glassCapsule()
        } content: {
            GeometryReader { geometry in
                let width = geometry.size.width
                let autoHideFolders = width < 940 && !foldersHidden
                let rail = foldersHidden || autoHideFolders
                let minColumns = Double(rail ? 44 : 150) + 280 + 400 + MainView.gap * 2
                if width < minColumns {
                    HStack(spacing: MainView.gap) {
                        folderToggleCompact.glassBar().frame(width: 44).frame(maxHeight: .infinity, alignment: .top)
                        if compactFolders {
                            MailFolderTree(onHide: { compactFolders = false }, onSelect: { compactFolders = false })
                        } else if model.inspectorHasContent {
                            VStack(spacing: Space.xs) {
                                if model.draft == nil {
                                    Button { model.showDayOverview() } label: { Label("К списку писем", systemImage: "chevron.left") }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                letter
                            }
                        } else { MailListPanel(showsTabs: false) }
                    }
                } else {
                    let folderLimit = max(150, min(320, width - 260 - 320 - MainView.gap * 2))
                    let folderWidth = min(max(preferredFolderWidth > 0 ? preferredFolderWidth : width < 950 ? 180 : Self.foldersWidth, 150), folderLimit)
                    let free = width - (rail ? 44 : folderWidth) - MainView.gap * 2
                    let listLimit = max(260, free - 320)
                    let requested = preferredListWidth > 0 ? preferredListWidth : max(320, free * 0.43)
                    let idealList = min(max(requested, 260), listLimit)
                    // AppKit измеряет высоту всех строк при изменении ширины таблицы.
                    // При автоподборе ширины обновляем её небольшими шагами;
                    // правая область чтения занимает текущий остаток без задержки.
                    let fitted = preferredListWidth > 0 && preferredListWidth <= listLimit
                        ? idealList : max(260, (idealList / 16).rounded(.down) * 16)
                    // При перетягивании края окна бережём ширину текста.
                    // Уменьшаем список лишь когда письму перестаёт хватать места.
                    let list = min(resizingListWidth ?? fitted, listLimit)
                    HStack(spacing: 0) {
                        if rail {
                            BarIconButton(symbol: "sidebar.left", help: String(localized: "Показать папки")) {
                                if width < 940 { compactFolders.toggle() }
                                else { withAnimation(Motion.move) { foldersHidden = false } }
                            }
                            .glassBar()
                            .popover(isPresented: $compactFolders) {
                                MailFolderTree(onHide: { compactFolders = false }, onSelect: { compactFolders = false })
                                    .frame(width: 260, height: 480)
                            }
                            .frame(width: 44).frame(maxHeight: .infinity, alignment: .top)
                            Color.clear.frame(width: MainView.gap)
                        } else {
                            MailFolderTree(onHide: { withAnimation(Motion.move) { foldersHidden = true } })
                                .frame(width: folderWidth)
                            ResizeHandle(value: $preferredFolderWidth, current: folderWidth, range: 150...folderLimit,
                                         dimension: .width, reset: 0, name: String(localized: "Ширина папок"))
                        }
                        MailListPanel(showsTabs: false).frame(width: list).tourSpot(.mailList)
                        ResizeHandle(value: $preferredListWidth, current: list, range: 260...listLimit,
                                     dimension: .width, reset: 0, name: String(localized: "Ширина списка писем"))
                        letter.frame(maxWidth: .infinity).tourSpot(.inspector)
                    }
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willStartLiveResizeNotification)) { event in
                        if event.object is MainWindow, preferredListWidth == 0 { resizingListWidth = fitted }
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndLiveResizeNotification)) { event in
                if event.object is MainWindow, resizingListWidth != nil { resizingListWidth = nil }
            }
        }
        .sheet(item: $model.chatArchiveRequest, onDismiss: { model.chatArchivePreview = nil }) { request in
            ChatArchiveSheet(request: request).environmentObject(model)
        }
        .task(id: model.chatHistoryRequest) { await model.loadChatHistory() }
    }

    private var viewPicker: some View {
        CapsulePicker("Вид почты", selection: $model.mailMessenger, values: [false, true], glass: true) { messenger in
            if messenger {
                Label("Мессенджер", systemImage: "bubble.left.and.bubble.right")
                    .labelHelp(String(localized: "Мессенджер"))
            } else {
                Label("Почта", systemImage: "envelope")
                    .labelHelp(String(localized: "Почта"))
            }
        }
        .fixedSize()
    }

    @ViewBuilder private var letter: some View {
        if model.inspectorHasContent {
            InspectorView()
                .frame(maxHeight: .infinity, alignment: .top)
                .clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
        } else {
            EmptyState(symbol: model.showsMailConversations ? "bubble.left.and.bubble.right" : "envelope.open",
                       text: model.showsMailConversations ? String(localized: "Выберите переписку") : String(localized: "Выберите письмо"), large: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Panel())
        }
    }

    private var folderToggleCompact: some View {
        BarIconButton(symbol: "sidebar.left", help: String(localized: "Папки")) { compactFolders.toggle() }
    }

    private var folderToggle: some View {
        BarIconButton(symbol: "sidebar.left", help: String(localized: "Показать папки")) {
            withAnimation(Motion.move) { foldersHidden = false }
        }
    }
}

/// Действия над выделением списка. Внутри чата у отдельной реплики
/// остаётся собственное меню, у архива по темам — просмотр цепочки.
private struct MailQuickActions: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let selection = model.quickActionLetters
        let folders = model.moveDestinations(for: selection)
        let archive = String(localized: "Архив")
        let move = String(localized: "Переместить")
        let delete = String(localized: "Удалить")
        HStack(spacing: Space.xxs) {
            BarIconButton(symbol: "archivebox", help: model.showsMailConversations && !model.chatsByPerson
                          ? String(localized: "Цепочку в архив…") : archive) {
                if selection.count > 1 { model.archiveSelection() }
                else if let letter = selection.first { model.performListAction(.archive, on: letter.id) }
            }
            .disabled(!selection.contains { model.listAvailability(of: .archive, for: $0).isEnabled })
            Menu {
                ForEach(folders) { folder in
                    Button { model.moveSelectedLetters(selection, to: folder) } label: {
                        Label(folder.path, systemImage: MailFolderTree.symbol(folder.role))
                    }
                }
            } label: {
                Image(systemName: "folder").font(.body.weight(.medium))
                    .frame(width: GlassBar.itemHeight, height: GlassBar.itemHeight)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .labelHelp(move)
            .disabled(folders.isEmpty)
            BarIconButton(symbol: "trash", help: delete) {
                model.trash(selection.map(\.id))
            }
            .disabled(selection.isEmpty || selection.contains {
                model.chatFolder(for: $0)?.role == .trash || model.chatMoves.destination($0.id) != nil
            })
        }
        .glassBar()
        .fixedSize()
    }
}

/// Папки всех ящиков деревом: «Входящие / Спам» — под «Входящими». Ящиков
/// несколько — сначала общие папки, затем каждого ящика под его адресом.
struct MailFolderTree: View {
    @EnvironmentObject private var model: AppModel
    let onHide: () -> Void
    var onSelect: () -> Void = {}
    /// Свёрнутые ветви — по строке на ветвь.
    @AppStorage("mailFoldersCollapsed") private var collapsedText = ""

    struct Node: Identifiable {
        let id: String
        let name: String
        var folder: MailFolder?
        var children: [Node] = []
    }

    struct Row: Identifiable {
        let node: Node
        let depth: Int
        var id: String { node.id }
    }

    private struct Group: Identifiable {
        let name: String?
        var folders: [MailFolder]
        var id: String { name ?? "" }
    }

    private var collapsed: Set<String> {
        Set(collapsedText.split(separator: "\n").map(String.init))
    }

    private func toggle(_ id: String) {
        var set = collapsed
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        collapsedText = set.sorted().joined(separator: "\n")
    }

    private var groups: [Group] {
        var groups: [Group] = []
        for folder in model.orderedFolders {
            if let index = groups.firstIndex(where: { $0.name == folder.accountName }) {
                groups[index].folders.append(folder)
            } else {
                groups.append(Group(name: folder.accountName, folders: [folder]))
            }
        }
        return groups
    }

    /// Дерево по пути папки: «Работа / Проекты» — ветвь «Работа». Ветвь,
    /// которой нет на сервере как папки, — только заголовок.
    static func tree(_ folders: [MailFolder], prefix: String) -> [Node] {
        var roots: [Node] = []
        for folder in folders {
            let parts = folder.path.components(separatedBy: " / ").filter { !$0.isEmpty }
            insert(folder, parts: parts.isEmpty ? [folder.name] : parts, into: &roots, prefix: prefix)
        }
        return roots
    }

    private static func insert(_ folder: MailFolder, parts: [String], into nodes: inout [Node], prefix: String) {
        guard let first = parts.first else { return }
        let id = prefix + "/" + first
        let index: Int
        if let found = nodes.firstIndex(where: { $0.name == first }) {
            index = found
        } else {
            nodes.append(Node(id: id, name: first))
            index = nodes.count - 1
        }
        if parts.count == 1 {
            nodes[index].folder = folder
        } else {
            insert(folder, parts: Array(parts.dropFirst()), into: &nodes[index].children, prefix: id)
        }
    }

    private func rows(_ nodes: [Node], collapsed: Set<String>, depth: Int = 0) -> [Row] {
        nodes.flatMap { node in
            [Row(node: node, depth: depth)] + (collapsed.contains(node.id) ? [] : rows(node.children, collapsed: collapsed, depth: depth + 1))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Папки").font(.headline)
                Spacer()
                BarIconButton(symbol: "sidebar.left", tint: Color.accentColor,
                              help: String(localized: "Скрыть папки"), action: onHide)
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.sm)
            ScrollView {
                let collapsed = self.collapsed
                LazyVStack(alignment: .leading, spacing: Space.xxs) {
                    ForEach(groups) { group in
                        if let name = group.name {
                            Text(verbatim: name)
                                .font(.app(.label, weight: .semibold))
                                .foregroundStyle(Palette.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .padding(.horizontal, Space.sm)
                                .padding(.top, Space.lg)
                                .padding(.bottom, Space.xxs)
                        }
                        ForEach(rows(Self.tree(group.folders, prefix: group.id), collapsed: collapsed)) { row in
                            let node = row.node
                            FolderRow(title: node.name, symbol: Self.symbol(node.folder?.role ?? .other), depth: row.depth,
                                      count: node.folder.flatMap(model.mailFolderCountMode.count),
                                      countMode: model.mailFolderCountMode,
                                      selected: node.folder.map { model.isListing(folderID: $0.id) } ?? false,
                                      expanded: node.children.isEmpty ? nil : !collapsed.contains(node.id),
                                      toggle: { withAnimation(Motion.quick) { toggle(node.id) } }) {
                                if let folder = node.folder {
                                    model.show(list: .folder(folder.id))
                                    onSelect()
                                } else {
                                    withAnimation(Motion.quick) { toggle(node.id) }
                                }
                            }
                            .contextMenu { FolderReadMenu(folder: node.folder) }
                        }
                    }
                }
                .padding(Space.lg)
            }
        }
        .frame(maxHeight: .infinity)
        .background(Panel())
        // Прокрутка на macOS 26 рисует за своей рамкой: без обрезки папки
        // уезжали на заголовок окна.
        .clipShape(RoundedRectangle(cornerRadius: Panel.radius, style: .continuous))
    }

    static func symbol(_ role: MailFolder.Role) -> String {
        switch role {
        case .inbox: "tray"
        case .sent: "paperplane"
        case .archive: "archivebox"
        case .drafts: "doc"
        case .trash: "trash"
        case .junk: "xmark.bin"
        case .other: "folder"
        }
    }
}

struct FolderReadMenu: View {
    @EnvironmentObject private var model: AppModel
    let folder: MailFolder?

    var body: some View {
        if let folder {
            Button("Прочитать все", systemImage: "envelope.open") { model.markAllRead(in: folder) }
                .disabled(model.markingReadFolders.contains(folder.id))
        }
    }
}

/// Строка папки: стрелка ветви, значок, имя и счётчик.
private struct FolderRow: View {
    let title: String
    let symbol: String
    let depth: Int
    let count: Int?
    let countMode: MailFolderCountMode
    let selected: Bool
    /// Есть ветви: раскрыта или нет. `nil` — листок.
    var expanded: Bool?
    var toggle: () -> Void = {}
    let action: () -> Void
    @ViewState private var hovered = false

    static let height: CGFloat = 28
    static let indent: CGFloat = 14

    var body: some View {
        HStack(spacing: Space.xs) {
            Group {
                if let expanded {
                    Button(action: toggle) {
                        Image(systemName: "chevron.right")
                            .font(.app(.label, weight: .semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 14, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.secondaryText)
                    .labelHelp(expanded ? String(localized: "Свернуть") : String(localized: "Развернуть"))
                } else {
                    Color.clear.frame(width: 14, height: 14)
                }
            }
            Button(action: action) {
                HStack(spacing: Space.sm) {
                    Image(systemName: symbol)
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .frame(width: 18)
                    Text(title)
                        .fontWeight(selected ? .semibold : .regular)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    if let count, count > 0 {
                        Tag(text: count.formatted(), tint: Palette.warning, style: .badge)
                            .accessibilityLabel(Text(countMode.label(count)))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(depth) * Self.indent + Space.xs)
        .padding(.trailing, Space.sm)
        .frame(height: Self.height)
        // Скругление строки — как у строк заметок и телефона.
        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
            .fill(hovered && !selected ? Fill.faint : .clear))
        .overlay(alignment: .leading) {
            if selected { Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, Space.xs).allowsHitTesting(false) }
        }
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}
