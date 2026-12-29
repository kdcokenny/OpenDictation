import CoreGraphics
import Foundation

enum Scene: Hashable {
    case list
    case menu
    case dialog(stack: [Int], height: Int, isAllowed: Bool)
    case filePicker(window: Int)

    var moment: Step.Moment {
        switch self {
        case .list: .list
        case .menu: .menu
        case .dialog(_, _, let isAllowed): isAllowed ? .dialogOnceAllowed : .dialog
        case .filePicker: .filePicker
        }
    }

    var bottomDialog: Int? {
        guard case .dialog(let stack, _, _) = self else { return nil }
        return stack.last
    }
}

struct StepProgress: Equatable {
    static let timeToSettle = 0.1
    static let timeToSettleOnTheList = 0.6

    let steps: [Step]
    private(set) var current = 0
    private var scene = Scene.list
    private var arriving: Arrival?
    private var stepOfScene: [Scene: Int] = [:]
    private var guidedDialog: Int?
    private var isOnDetour = false

    init(steps: [Step]) {
        self.steps = steps
    }

    var isAtTheEnd: Bool { current == steps.indices.last }
    var isAbandoned: Bool { isOnDetour && scene == .list }

    mutating func observe(_ next: Scene, at time: Date = .now) {
        guard next != scene else { return arriving = nil }
        let since = arriving?.scene == next ? arriving?.since ?? time : time
        arriving = Arrival(scene: next, since: since)
        guard time.timeIntervalSince(since) >= (next == .list ? Self.timeToSettleOnTheList : Self.timeToSettle) else { return }
        arriving = nil
        scene = next
        enter(next)
    }

    mutating func dropped() {
        guard steps[current].moment == .filePicker, let next = step(after: current, at: .filePicker) else { return }
        current = next
        stepOfScene[scene] = next
    }

    private mutating func enter(_ scene: Scene) {
        if scene == .list {
            current = 0
            stepOfScene = [:]
            guidedDialog = nil
        } else if isDetour(scene) {
            isOnDetour = true
        } else if let step = stepOfScene[scene] ?? step(after: current, at: scene.moment) {
            current = step
            stepOfScene[scene] = step
            guidedDialog = scene.bottomDialog
            isOnDetour = false
        }
    }

    private func isDetour(_ scene: Scene) -> Bool {
        guard scene.moment == .dialog, let guidedDialog else { return false }
        return scene.bottomDialog != guidedDialog
    }

    private func step(after step: Int, at moment: Step.Moment) -> Int? {
        steps.indices.first { $0 > step && steps[$0].moment == moment }
    }

    private struct Arrival: Equatable {
        let scene: Scene
        let since: Date
    }
}
