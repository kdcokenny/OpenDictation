import AppKit
import SwiftUI

@MainActor
public final class PermissionFlow: ObservableObject {
    @Published public private(set) var states: [Permission: PermissionState]
    public var onChange: () -> Void = {}

    let content: FlowContent
    let guides: Guides
    private static let isOnTour = "PermissionFlowIsOnTour"
    private let system: PermissionSystem
    private var watch: Task<Void, Never>?
    private var notifications: Task<Void, Never>?
    private var page: PageWindow?
    private var tour: SettingsTour?

    public convenience init(content: FlowContent, system: PermissionSystem? = nil) {
        self.init(content: content, system: system ?? .macOS(networkHelper: content.networkHelper), guides: .running)
    }

    init(content: FlowContent, system: PermissionSystem, guides: Guides) {
        self.content = content
        self.system = system
        self.guides = guides
        states = Self.read(content.rows, from: system)
        watchWhileUnfinished()
        comeBackAfterQuitting()
        notifications = Task { [weak self] in
            let changes = DistributedNotificationCenter.default().notifications(named: .init("com.apple.accessibility.api"))
            for await _ in changes.map({ _ in () }) {
                try? await Task.sleep(for: .milliseconds(250))
                self?.refresh()
            }
        }
    }

    isolated deinit {
        watch?.cancel()
        notifications?.cancel()
    }

    public var isComplete: Bool { content.rows.allSatisfy { states[$0.permission] == .allowed } }

    public func state(of permission: Permission) -> PermissionState { system.state(permission) }

    public func isAllowed(_ permission: Permission) -> Bool { state(of: permission) == .allowed }

    public func show() {
        refresh()
        let page = page ?? PageWindow(flow: self)
        self.page = page
        NSApp.activate(ignoringOtherApps: true)
        page.makeKeyAndOrderFront(nil)
    }

    public func close() {
        endTour()
        page?.close()
        page = nil
    }

    func allow(_ permission: Permission) {
        Task {
            let request = await system.request(permission)
            refresh()
            if request == .needsSystemSettings, !isAllowed(permission) {
                startTour(of: permission)
            } else if tour == nil {
                show()
            }
        }
    }

    private func comeBackAfterQuitting() {
        guard UserDefaults.standard.bool(forKey: Self.isOnTour) else { return }
        endTour()
        Task { show() }
    }

    private func startTour(of permission: Permission) {
        endTour()
        UserDefaults.standard.set(true, forKey: Self.isOnTour)
        tour = SettingsTour(
            guide: guides.guide(for: permission),
            content: content,
            isAllowed: { [weak self] in self?.isAllowed(permission) ?? false },
            comeBack: { [weak self] in
                self?.endTour()
                self?.show()
            }
        )
    }

    private func endTour() {
        tour?.end()
        tour = nil
        UserDefaults.standard.removeObject(forKey: Self.isOnTour)
    }

    func refresh() {
        let current = Self.read(content.rows, from: system)
        guard current != states else { return }
        states = current
        watchWhileUnfinished()
        onChange()
    }

    private func watchWhileUnfinished() {
        watch?.cancel()
        guard !isComplete else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.refresh()
            }
        }
    }

    private static func read(_ rows: [FlowContent.Row], from system: PermissionSystem) -> [Permission: PermissionState] {
        Dictionary(uniqueKeysWithValues: rows.map { ($0.permission, system.state($0.permission)) })
    }
}
