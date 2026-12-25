import SwiftUI

/// The notch outline: a black tab that hangs from the top edge of the screen. It flares outwards
/// into a small "ear" at each top corner and is rounded at the bottom.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    /// Only the bottom radius animates. Animating the top one too makes the ears visibly pop.
    var animatableData: CGFloat {
        get { bottomCornerRadius }
        set { bottomCornerRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let sideX = rect.minX + topCornerRadius

        // The left half from the top down: the ear, the straight side, the bottom corner.
        let leftHalf = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: sideX, y: rect.minY), // control point of the ear
            CGPoint(x: sideX, y: rect.minY + topCornerRadius),
            CGPoint(x: sideX, y: rect.maxY - bottomCornerRadius),
            CGPoint(x: sideX, y: rect.maxY), // control point of the bottom corner
            CGPoint(x: sideX + bottomCornerRadius, y: rect.maxY)
        ]
        // The same points, mirrored and in reverse order, lead back up the right half.
        let rightHalf = leftHalf.reversed().map { CGPoint(x: rect.minX + rect.maxX - $0.x, y: $0.y) }

        var path = Path()
        path.move(to: leftHalf[0])
        for half in [leftHalf, rightHalf] {
            path.addLine(to: half[0])
            path.addQuadCurve(to: half[2], control: half[1])
            path.addLine(to: half[3])
            path.addQuadCurve(to: half[5], control: half[4])
        }
        path.closeSubpath()
        return path
    }
}
