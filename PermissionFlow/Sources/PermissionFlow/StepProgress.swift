import Foundation

struct Scene: Hashable {
    static let list = Scene(moment: .list, windows: [], height: 0)

    let moment: Step.Moment
    let windows: [Int]
    let height: Int
}

struct StepProgress: Equatable {
    static let timeToSettle = 0.1
    static let timeToSettleOnTheList = 0.6
    static let growthOfAnotherStep = 1.4

    let steps: [Step]
    private(set) var current = 0
    private var scene = Scene.list
    private var arriving: Arrival?
    private var stepOfPlace: [Place: Int] = [:]
    private var firstHeight: [[Int]: Int] = [:]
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
        if next == .list { startOver() } else { enter(place(of: next)) }
    }

    mutating func dropped() {
        guard steps[current].moment == .filePicker, let next = step(after: current, at: .filePicker) else { return }
        current = next
        stepOfPlace[place(of: scene)] = next
    }

    private mutating func startOver() {
        current = 0
        stepOfPlace = [:]
        firstHeight = [:]
        guidedDialog = nil
    }

    private mutating func enter(_ place: Place) {
        if isDetour(place) {
            isOnDetour = true
        } else if let step = stepOfPlace[place] ?? step(after: current, at: place.moment) {
            current = step
            stepOfPlace[place] = step
            guidedDialog = place.bottomDialog
            isOnDetour = false
        }
    }

    private mutating func place(of scene: Scene) -> Place {
        let first = firstHeight[scene.windows] ?? scene.height
        firstHeight[scene.windows] = first
        let hasGrown = scene.moment == .dialog && Double(scene.height) >= Double(first) * Self.growthOfAnotherStep
        return Place(moment: hasGrown ? .grownDialog : scene.moment, windows: scene.windows)
    }

    private func isDetour(_ place: Place) -> Bool {
        guard place.moment != .dialogOnceAllowed, let guidedDialog, let bottomDialog = place.bottomDialog else { return false }
        return bottomDialog != guidedDialog
    }

    private func step(after step: Int, at moment: Step.Moment) -> Int? {
        steps.indices.first { $0 > step && steps[$0].moment == moment }
    }

    private struct Arrival: Equatable {
        let scene: Scene
        let since: Date
    }

    private struct Place: Hashable {
        let moment: Step.Moment
        let windows: [Int]

        var bottomDialog: Int? {
            switch moment {
            case .dialog, .grownDialog, .dialogOnceAllowed: windows.last
            case .list, .menu, .filePicker: nil
            }
        }
    }
}
