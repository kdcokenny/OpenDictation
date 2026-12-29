import SwiftUI

struct PanelView: View {
    static let width = 294.0

    let guide: Guide
    let appName: String
    let appURL: URL
    let currentStep: Int
    let back: () -> Void
    var dropped: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackButton(fill: 0.06, action: back)
                Text(guide.title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .frame(height: 52)
            Rectangle().fill(Look.ink(0.17)).frame(height: 1)
            VStack(spacing: 8) {
                ForEach(guide.steps.indices, id: \.self) { index in
                    StepView(
                        number: index + 1,
                        step: guide.steps[index],
                        appName: appName,
                        appURL: appURL,
                        isCurrent: index == currentStep,
                        dropped: dropped
                    )
                }
            }
            .padding(10)
        }
        .foregroundStyle(Look.ink)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.spring(response: 0.3, dampingFraction: 1), value: currentStep)
    }
}

private struct StepView: View {
    let number: Int
    let step: Step
    let appName: String
    let appURL: URL
    let isCurrent: Bool
    let dropped: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isCurrent ? .white : Look.ink)
                .frame(width: 24, height: 24)
                .background(isCurrent ? Look.currentNumber : Look.ink(0.18), in: .circle)
            text
                .font(.system(size: 14))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(isCurrent ? Look.blue.opacity(0.125) : .clear, in: .rect(cornerRadius: 10))
        .overlay {
            if step.moment == .filePicker, step.parts.contains(.app) { AppDragSource(app: appURL, dropped: dropped) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var text: Text {
        Text(step.parts.reduce(into: AttributedString()) { line, part in
            let (words, opacity) = switch part {
            case .plain(let words): (words, 0.61)
            case .name(let words): (words, 0.9)
            case .app: (appName, 0.9)
            }
            var run = AttributedString(words)
            run.foregroundColor = Look.ink(opacity)
            line += run
        })
    }
}
