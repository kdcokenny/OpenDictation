import Dispatch

final class Answer<Value: Sendable>: @unchecked Sendable {
    private let isGiven = DispatchSemaphore(value: 0)
    private var value: Value?

    func give(_ value: Value) {
        self.value = value
        isGiven.signal()
    }

    func wait() -> Value {
        isGiven.wait()
        return value!
    }
}
