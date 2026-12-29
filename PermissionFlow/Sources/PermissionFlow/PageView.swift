import SwiftUI

struct PageView: View {
    static func size(rows: Int) -> CGSize {
        CGSize(width: 600, height: 600 + max(0, rows - 3) * 94)
    }

    let content: FlowContent
    let title: (Permission) -> String
    let states: [Permission: PermissionState]
    let allow: (Permission) -> Void
    let back: () -> Void
    let finish: () -> Void

    private var size: CGSize { Self.size(rows: content.rows.count) }

    private var next: Permission? {
        content.rows.first { states[$0.permission] != .allowed }?.permission
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: SystemIcon.systemSettings)
                .resizable()
                .frame(width: 70, height: 70)
                .padding(.top, 38.5)
            Text("\(content.appName) works with macOS")
                .font(.system(size: 26, weight: .semibold))
                .padding(.top, 6)
            Text(content.subtitle)
                .font(.system(size: 13))
                .padding(.top, 8.5)
            VStack(spacing: 14) {
                ForEach(content.rows) { row in
                    RowView(
                        icon: SystemIcon.icon(for: row.permission),
                        title: title(row.permission),
                        purpose: row.purpose,
                        state: states[row.permission] ?? .missing,
                        isNext: row.permission == next,
                        allow: { allow(row.permission) }
                    )
                }
            }
            .padding(.top, 37.5)
            VStack(spacing: 0) {
                Text(content.disclosure)
                    .foregroundStyle(Look.ink(0.5))
                    .lineSpacing(1.5)
                    .multilineTextAlignment(.center)
                    .frame(width: 400)
                Link("Learn more", destination: content.learnMore)
                    .foregroundStyle(Look.link)
                    .padding(.top, 0.5)
            }
            .font(.system(size: 11))
            .padding(.top, 67.5)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Look.ink)
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .bottomLeading) {
            BackButton(fill: 0.08, action: back).padding(12)
        }
        .overlay(alignment: .bottomTrailing) {
            Button("Continue", action: finish)
                .buttonStyle(CapsuleButtonStyle(kind: next == nil ? .next : .disabled, height: 28))
                .disabled(next != nil)
                .padding(12)
        }
        .background(Look.pageBackground)
        .animation(.spring(response: 0.5, dampingFraction: 1), value: states)
    }
}

private struct RowView: View {
    let icon: NSImage
    let title: String
    let purpose: String
    let state: PermissionState
    let isNext: Bool
    let allow: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 48, height: 48)
                .padding(.leading, 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(state == .chosenAppsOnly ? "Allowed for chosen apps only" : purpose)
                    .font(.system(size: 13))
                    .foregroundStyle(Look.ink(0.61))
            }
            .padding(.leading, 20)
            Spacer(minLength: 12)
            if state == .allowed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.white, .green)
                    .accessibilityLabel("Allowed")
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Allow", action: allow)
                    .buttonStyle(CapsuleButtonStyle(kind: isNext ? .next : .waiting))
            }
        }
        .padding(.trailing, 18.5)
        .frame(width: 500, height: 80)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Look.pageBackground)
                .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Look.surface.opacity(0.022)) }
                .shadow(color: .black.opacity(0.18), radius: 20)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Look.ink(0.1), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}
