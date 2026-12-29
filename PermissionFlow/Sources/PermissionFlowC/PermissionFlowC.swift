import Foundation
import PermissionFlow

@MainActor private var flow: PermissionFlow?
@MainActor private var networkHelper: NetworkHelper?

@_cdecl("permission_flow_use_network_helper")
public func useNetworkHelper(
    program: UnsafePointer<CChar>, ask: @escaping @Sendable @convention(c) (UnsafeMutableRawPointer?) -> Void, context: UnsafeMutableRawPointer?
) {
    let program = URL(filePath: String(cString: program))
    let context = Int(bitPattern: context)
    onMain { networkHelper = NetworkHelper(program: program) { ask(UnsafeMutableRawPointer(bitPattern: context)) } }
}

@_cdecl("permission_flow_prepare")
public func prepare(
    content: UnsafePointer<CChar>, onChange: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?, context: UnsafeMutableRawPointer?
) -> UnsafeMutablePointer<CChar>? {
    let content = Data(String(cString: content).utf8)
    let context = Int(bitPattern: context)
    let problem = onMain { () -> String? in
        do {
            var content = try JSONDecoder().decode(FlowContent.self, from: content)
            content.networkHelper = networkHelper
            let next = PermissionFlow(content: content)
            next.onChange = { onChange?(UnsafeMutableRawPointer(bitPattern: context)) }
            flow?.close()
            flow = next
            return nil
        } catch {
            return "\(error)"
        }
    }
    return problem.flatMap { strdup($0) }
}

@_cdecl("permission_flow_show")
public func show() {
    onMain { flow?.show() }
}

@_cdecl("permission_flow_close")
public func close() {
    onMain { flow?.close() }
}

@_cdecl("permission_flow_state")
public func state(of permission: UnsafePointer<CChar>) -> CInt {
    guard let permission = Permission(rawValue: String(cString: permission)) else { return -1 }
    return switch onMain({ flow?.state(of: permission) }) {
    case nil: -1
    case .missing: 0
    case .chosenAppsOnly: 1
    case .allowed: 2
    }
}

private func onMain<Result: Sendable>(_ work: @MainActor () -> Result) -> Result {
    if Thread.isMainThread { return MainActor.assumeIsolated(work) }
    return DispatchQueue.main.sync { MainActor.assumeIsolated(work) }
}
