#if os(macOS)
import AppKit
import SwiftUI

private extension NSToolbarItem.Identifier {
    static let pageTitle = NSToolbarItem.Identifier("MelismaPlayground.pageTitle")
    static let toggleInspector = NSToolbarItem.Identifier("MelismaPlayground.toggleInspector")
}

/// Native macOS 3-column workbench split view matching Xcode's window geometry:
/// - Left sidebar: full-height to the top edge of the window, with vertical divider to the top edge
/// - Center detail: window titlebar/toolbar spans ONLY the middle region between both dividers
/// - Right inspector: full-height to the top edge of the window (no top bar covering it),
///   vertical divider to the top edge, and the `sidebar.right` collapse button placed in its top-right header.
struct MacWorkbenchSplitView<Sidebar: View, Detail: View, Inspector: View>: NSViewControllerRepresentable {
    let pageTitle: String
    let hasInspector: Bool
    @Binding var showInspector: Bool
    let sidebar: Sidebar
    let detail: Detail
    let inspector: Inspector

    init(
        pageTitle: String,
        hasInspector: Bool,
        showInspector: Binding<Bool>,
        @ViewBuilder sidebar: () -> Sidebar,
        @ViewBuilder detail: () -> Detail,
        @ViewBuilder inspector: () -> Inspector
    ) {
        self.pageTitle = pageTitle
        self.hasInspector = hasInspector
        self._showInspector = showInspector
        self.sidebar = sidebar()
        self.detail = detail()
        self.inspector = inspector()
    }

    func makeNSViewController(context: Context) -> MacWorkbenchSplitController<Sidebar, Detail, Inspector> {
        let controller = MacWorkbenchSplitController(
            sidebar: sidebar,
            detail: detail,
            inspector: inspector,
            pageTitle: pageTitle,
            hasInspector: hasInspector,
            showInspector: showInspector
        )
        controller.onInspectorCollapsedChange = { isCollapsed in
            DispatchQueue.main.async {
                if hasInspector && showInspector == isCollapsed {
                    showInspector = !isCollapsed
                }
            }
        }
        return controller
    }

    func updateNSViewController(
        _ controller: MacWorkbenchSplitController<Sidebar, Detail, Inspector>,
        context: Context
    ) {
        controller.onInspectorCollapsedChange = { isCollapsed in
            DispatchQueue.main.async {
                if hasInspector && showInspector == isCollapsed {
                    showInspector = !isCollapsed
                }
            }
        }
        controller.update(
            sidebar: sidebar,
            detail: detail,
            inspector: inspector,
            pageTitle: pageTitle,
            hasInspector: hasInspector,
            showInspector: showInspector
        )
    }
}

final class MacWorkbenchSplitController<Sidebar: View, Detail: View, Inspector: View>: NSSplitViewController, NSToolbarDelegate {
    private let sidebarHost: NSHostingController<Sidebar>
    private let detailHost: NSHostingController<Detail>
    private let inspectorHost: NSHostingController<Inspector>

    private let sidebarItem: NSSplitViewItem
    private let detailItem: NSSplitViewItem
    private let inspectorItem: NSSplitViewItem

    private let titleLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
        return label
    }()

    private lazy var titleContainer: NSView = {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -4),
            titleLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            titleLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2)
        ])
        return container
    }()

    private weak var configuredWindow: NSWindow?
    private var toolbarInstance: NSToolbar?
    private var toggleInspectorToolbarItem: NSToolbarItem?

    private var hasInspector: Bool
    private var desiredShowInspector: Bool
    private var hasInstalledInitialLayout = false
    private var isProgrammaticCollapseChange = false

    var onInspectorCollapsedChange: ((Bool) -> Void)?

    init(
        sidebar: Sidebar,
        detail: Detail,
        inspector: Inspector,
        pageTitle: String,
        hasInspector: Bool,
        showInspector: Bool
    ) {
        self.sidebarHost = NSHostingController(rootView: sidebar)
        self.detailHost = NSHostingController(rootView: detail)
        self.inspectorHost = NSHostingController(rootView: inspector)

        self.sidebarHost.sizingOptions = []
        self.detailHost.sizingOptions = []
        self.inspectorHost.sizingOptions = []

        self.sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHost)
        self.detailItem = NSSplitViewItem(viewController: detailHost)
        self.inspectorItem = NSSplitViewItem(inspectorWithViewController: inspectorHost)

        self.hasInspector = hasInspector
        self.desiredShowInspector = showInspector

        super.init(nibName: nil, bundle: nil)

        titleLabel.stringValue = pageTitle
        configureSplitItems()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureSplitItems() {
        sidebarItem.allowsFullHeightLayout = true
        sidebarItem.canCollapse = true
        sidebarItem.minimumThickness = 185
        sidebarItem.maximumThickness = 245
        sidebarItem.holdingPriority = .defaultHigh
        sidebarItem.titlebarSeparatorStyle = .none

        detailItem.allowsFullHeightLayout = false
        detailItem.canCollapse = false
        detailItem.minimumThickness = 460
        detailItem.holdingPriority = .defaultLow
        detailItem.titlebarSeparatorStyle = .line

        inspectorItem.allowsFullHeightLayout = true
        inspectorItem.canCollapse = true
        inspectorItem.canCollapseFromWindowResize = false
        inspectorItem.minimumThickness = 340
        inspectorItem.maximumThickness = 460
        inspectorItem.holdingPriority = .defaultHigh
        inspectorItem.titlebarSeparatorStyle = .none
        inspectorItem.isCollapsed = !(hasInspector && desiredShowInspector)

        addSplitViewItem(sidebarItem)
        addSplitViewItem(detailItem)
        addSplitViewItem(inspectorItem)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.autosaveName = nil
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        attachToolbarIfNeeded()
        if !hasInstalledInitialLayout {
            hasInstalledInitialLayout = true
            applyInitialColumnWidths()
        }
    }

    private func applyInitialColumnWidths() {
        let totalWidth = splitView.bounds.width
        guard totalWidth > 600 else { return }
        let sidebarWidth: CGFloat = 205
        let inspectorWidth: CGFloat = 382
        splitView.setPosition(sidebarWidth, ofDividerAt: 0)
        if !inspectorItem.isCollapsed {
            splitView.setPosition(max(sidebarWidth + 460, totalWidth - inspectorWidth), ofDividerAt: 1)
        }
    }

    private func attachToolbarIfNeeded() {
        guard let window = view.window else { return }
        if configuredWindow === window, window.toolbar === toolbarInstance {
            return
        }
        configuredWindow = window

        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .automatic

        let toolbar = NSToolbar(identifier: "MelismaPlaygroundWorkbenchToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false

        self.toolbarInstance = toolbar
        window.toolbar = toolbar
        syncInspectorToolbarItems()
    }

    func update(
        sidebar: Sidebar,
        detail: Detail,
        inspector: Inspector,
        pageTitle: String,
        hasInspector: Bool,
        showInspector: Bool
    ) {
        sidebarHost.rootView = sidebar
        detailHost.rootView = detail
        inspectorHost.rootView = inspector

        if titleLabel.stringValue != pageTitle {
            titleLabel.stringValue = pageTitle
            titleLabel.invalidateIntrinsicContentSize()
            titleContainer.needsLayout = true
        }

        let inspectorAvailabilityChanged = self.hasInspector != hasInspector
        self.hasInspector = hasInspector
        self.desiredShowInspector = showInspector

        attachToolbarIfNeeded()

        let shouldBeCollapsed = !(hasInspector && showInspector)
        if inspectorItem.isCollapsed != shouldBeCollapsed {
            isProgrammaticCollapseChange = true
            if inspectorAvailabilityChanged {
                inspectorItem.isCollapsed = shouldBeCollapsed
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.2
                    inspectorItem.animator().isCollapsed = shouldBeCollapsed
                }
            }
            isProgrammaticCollapseChange = false
        }

        if inspectorAvailabilityChanged {
            syncInspectorToolbarItems()
        }
        updateInspectorButtonTooltip()
    }

    private func syncInspectorToolbarItems() {
        guard let toolbar = toolbarInstance else { return }

        let desiredIDs: [NSToolbarItem.Identifier]
        if hasInspector {
            desiredIDs = [
                .toggleSidebar,
                .sidebarTrackingSeparator,
                .pageTitle,
                .flexibleSpace,
                .inspectorTrackingSeparator,
                .flexibleSpace,
                .toggleInspector
            ]
        } else {
            desiredIDs = [
                .toggleSidebar,
                .sidebarTrackingSeparator,
                .pageTitle,
                .flexibleSpace
            ]
        }

        let currentIDs = toolbar.items.map(\.itemIdentifier)
        guard currentIDs != desiredIDs else { return }

        for index in stride(from: toolbar.items.count - 1, through: 0, by: -1) {
            toolbar.removeItem(at: index)
        }
        for (index, identifier) in desiredIDs.enumerated() {
            toolbar.insertItem(withItemIdentifier: identifier, at: index)
        }
        updateInspectorButtonTooltip()
    }

    private func updateInspectorButtonTooltip() {
        toggleInspectorToolbarItem?.toolTip = inspectorItem.isCollapsed ? "显示参数面板" : "隐藏参数面板"
    }

    @objc override func toggleInspector(_ sender: Any?) {
        toggleInspectorAction(sender)
    }

    @objc private func toggleInspectorAction(_ sender: Any?) {
        guard hasInspector else { return }
        let nextCollapsed = !inspectorItem.isCollapsed
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            inspectorItem.animator().isCollapsed = nextCollapsed
        }
        desiredShowInspector = !nextCollapsed
        updateInspectorButtonTooltip()
        onInspectorCollapsedChange?(nextCollapsed)
    }

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        guard !isProgrammaticCollapseChange, hasInspector else { return }
        let isCollapsed = inspectorItem.isCollapsed
        if desiredShowInspector == isCollapsed {
            desiredShowInspector = !isCollapsed
            updateInspectorButtonTooltip()
            onInspectorCollapsedChange?(isCollapsed)
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        if hasInspector {
            return [
                .toggleSidebar,
                .sidebarTrackingSeparator,
                .pageTitle,
                .flexibleSpace,
                .inspectorTrackingSeparator,
                .flexibleSpace,
                .toggleInspector
            ]
        }
        return [
            .toggleSidebar,
            .sidebarTrackingSeparator,
            .pageTitle,
            .flexibleSpace
        ]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [
            .toggleSidebar,
            .sidebarTrackingSeparator,
            .pageTitle,
            .flexibleSpace,
            .inspectorTrackingSeparator,
            .toggleInspector
        ]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .sidebarTrackingSeparator:
            return NSTrackingSeparatorToolbarItem(
                identifier: .sidebarTrackingSeparator,
                splitView: splitView,
                dividerIndex: 0
            )
        case .inspectorTrackingSeparator:
            return NSTrackingSeparatorToolbarItem(
                identifier: .inspectorTrackingSeparator,
                splitView: splitView,
                dividerIndex: 1
            )
        case .pageTitle:
            let item = NSToolbarItem(itemIdentifier: .pageTitle)
            item.view = titleContainer
            item.isBordered = false
            return item
        case .toggleInspector:
            let item = NSToolbarItem(itemIdentifier: .toggleInspector)
            item.label = "参数面板"
            item.paletteLabel = "参数面板"
            item.isBordered = true
            item.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: "切换参数面板")
            item.target = self
            item.action = #selector(toggleInspectorAction(_:))
            item.toolTip = inspectorItem.isCollapsed ? "显示参数面板" : "隐藏参数面板"
            self.toggleInspectorToolbarItem = item
            return item
        default:
            return nil
        }
    }
}
#endif
