import CodeIslandCore
import SwiftUI

struct IslandView: View {
    @ObservedObject var controller: IslandController

    var body: some View {
        Group {
            switch controller.state {
            case .hidden:
                Color.clear
            case .compact:
                compactView
            case .expanded:
                expandedView
            case .copied:
                copiedView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var compactView: some View {
        if let code = controller.selectedCode {
            Button {
                controller.expand()
            } label: {
                HStack(spacing: 10) {
                    sourceBadge

                    Text(code.formattedCode)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)

                    if controller.otherCodeCount > 0 {
                        Text("+\(controller.otherCodeCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .padding(.horizontal, 15)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ouvrir le code \(code.formattedCode)")
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var expandedView: some View {
        if let code = controller.selectedCode {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    sourceBadge
                    Text("Gmail")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                    Circle()
                        .fill(Color.white.opacity(0.26))
                        .frame(width: 3, height: 3)
                    Text("à l’instant")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.5))
                    Spacer(minLength: 8)

                    if controller.otherCodeCount > 0 {
                        Button {
                            controller.showNextCode()
                        } label: {
                            Text("+\(controller.otherCodeCount) autre\(controller.otherCodeCount > 1 ? "s" : "")")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.78))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        controller.dismissSelected()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.45))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ignorer ce code")
                }

                Spacer(minLength: 8)

                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(code.formattedCode)
                            .font(.system(size: 35, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)

                        Text(detailText(for: code))
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Button {
                        controller.copySelected()
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "doc.on.doc")
                            Text("Copier")
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 15)
                        .frame(height: 36)
                        .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Copier le code \(code.formattedCode)")
                }

                Spacer(minLength: 8)

                HStack {
                    Text("Code détecté")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.38))

                    Spacer()

                    expiryLabel(for: code)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private var copiedView: some View {
        if let code = controller.selectedCode {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.08, green: 0.46, blue: 0.29))
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 36, height: 36)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Code copié")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Prêt à coller")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }

                Spacer()

                Text(code.formattedCode)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
        } else {
            Color.clear
        }
    }

    private var sourceBadge: some View {
        Text("G")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 22, height: 22)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
    }

    private func detailText(for code: DetectedCode) -> String {
        let subject = code.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if subject.isEmpty {
            return code.sender
        }
        return "\(code.sender) · \(subject)"
    }

    @ViewBuilder
    private func expiryLabel(for code: DetectedCode) -> some View {
        if let expiresAt = code.expiresAt {
            let remaining = max(0, Int(expiresAt.timeIntervalSinceNow))
            HStack(spacing: 7) {
                Image(systemName: "clock")
                    .font(.system(size: 9, weight: .semibold))
                Text(String(format: "Expire dans %02d:%02d", remaining / 60, remaining % 60))
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(.white.opacity(0.5))
        } else {
            Text("Code à usage unique")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.38))
        }
    }
}
