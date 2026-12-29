import Foundation

struct Guide: Equatable {
    let permission: Permission
    let title: String
    let page: URL
    let steps: [Step]
}

struct Step: Equatable {
    enum Part: Equatable, ExpressibleByStringInterpolation {
        case plain(String)
        case name(String)
        case app

        init(stringLiteral value: String) { self = .plain(value) }
    }

    enum Moment: Equatable {
        case list
        case menu
        case dialog
        case grownDialog
        case dialogOnceAllowed
        case filePicker
    }

    let moment: Moment
    let parts: [Part]

    init(_ moment: Moment, _ parts: Part...) {
        self.moment = moment
        self.parts = parts
    }
}
