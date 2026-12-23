import SwiftUI

struct PermissionGuideView: View {
    static let height: CGFloat = 96
    @ObservedObject var guide: PermissionGuideController
    @ObservedObject private var language = AppLanguage.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrowRaised = false

    var body: some View {
        HStack(spacing: 12) {
            Button { guide.returnToApp() } label: {
                Image(systemName: "chevron.left").frame(width: 26, height: 26).background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.string("Back to FolderBeacon"))
            .accessibilityLabel(L10n.string("Back to FolderBeacon"))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(guide.phase == .granted ? Color.green : Color.accentColor)
                        .offset(y: arrowRaised && guide.phase == .drag ? -3 : 0)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: arrowRaised)
                    Text(L10n.string(message)).font(.callout).lineLimit(2).minimumScaleFactor(0.85)
                }
                AppDragRow(onDragBegan: guide.dragBegan, onDragEnded: guide.dragEnded)
                    .allowsHitTesting(guide.phase != .granted)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .onAppear { arrowRaised = !reduceMotion }
    }

    private var symbol: String {
        switch guide.phase {
        case .drag: "arrow.up"
        case .confirm: "switch.2"
        case .granted: "checkmark.circle.fill"
        }
    }

    private var message: String {
        switch guide.phase {
        case .drag: "Drag FolderBeacon to the list above to allow access"
        case .confirm: "Make sure the FolderBeacon switch is on in the list above"
        case .granted: "File dialog access is enabled"
        }
    }
}
