import Foundation
import Security

struct SignedProgram {
    let identifier: String
    let path: String
}

extension SignedProgram {
    init?(at url: URL) {
        var code: SecStaticCode?
        var information: CFDictionary?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, [], &information) == errSecSuccess,
              let identifier = (information as? [CFString: Any])?[kSecCodeInfoIdentifier] as? String else { return nil }
        self.init(identifier: identifier, path: url.realPath)
    }
}

extension URL {
    var realPath: String { resolvingSymlinksInPath().path }
}
