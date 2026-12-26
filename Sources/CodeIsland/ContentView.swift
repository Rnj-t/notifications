import AppKit
import CodeIslandCore
import SwiftUI

@MainActor
struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var copiedCodeID: String?
    @State private var showSetupHelp = false

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if let code = model.recentCodes.first {
                        islandPreview(for: code)
                    }
                    gmailCard
                    recentCodesCard
                    footer
                }
                .padding(28)
            }
        }
        .frame(minWidth: 720, minHeight: 620)
        .task {
            await model.restoreSessionIfNeeded()
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text("CODE ISLAND · PROTOTYPE")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)

                Text("Vos codes, sans quitter votre écran.")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .tracking(-1)

                Text("Source Gmail officielle en polling local. Les jetons restent dans le trousseau macOS.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusPill
        }
    }

    private var statusPill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(model.statusTitle)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private var statusColor: Color {
        switch model.connectionState {
        case .connected:
            return .green
        case .connecting:
            return .orange
        case .needsReconnect:
            return .red
        case .disconnected:
            return .gray
        }
    }

    private func islandPreview(for code: DetectedCode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("APERÇU DE LA PILULE")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                Text("G")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 26, height: 26)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 2) {
                    Text(code.formattedCode)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("\(code.sender) · à l’instant")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                }

                Spacer()

                Button {
                    copy(code)
                } label: {
                    Label(copiedCodeID == code.id ? "Copié" : "Copier", systemImage: copiedCodeID == code.id ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 27))
        }
    }

    private var gmailCard: some View {
        card(title: "Gmail", subtitle: "API Gmail · polling local toutes les 20 s") {
            VStack(alignment: .leading, spacing: 16) {
                if model.connectionState == .connected || model.connectionState == .needsReconnect {
                    connectedGmailContent
                } else {
                    disconnectedGmailContent
                }

                if let lastError = model.lastError {
                    Label(lastError, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var disconnectedGmailContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                labeledField("Client ID OAuth", text: $model.clientID, prompt: "xxxxx.apps.googleusercontent.com", secure: false)
                labeledField("Client Secret", text: $model.clientSecret, prompt: "Facultatif selon le client", secure: true)
            }

            HStack(spacing: 12) {
                Button {
                    Task { await model.connectGmail() }
                } label: {
                    HStack(spacing: 8) {
                        if model.isBusy {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(model.isBusy ? "Autorisation en cours…" : "Connecter Gmail")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canConnect)

                Text("Une page Google s’ouvrira dans votre navigateur.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            DisclosureGroup("Comment créer un Client ID OAuth ?", isExpanded: $showSetupHelp) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Dans Google Cloud Console, créez un projet personnel.")
                    Text("2. Activez l’API Gmail.")
                    Text("3. Configurez l’écran de consentement OAuth avec votre compte comme utilisateur de test.")
                    Text("4. Créez un identifiant OAuth de type « Application de bureau ».")
                    Text("5. Collez le Client ID et le Client Secret ci-dessus.")
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            }
        }
    }

    private var connectedGmailContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "envelope.fill")
                    .font(.system(size: 17))
                    .frame(width: 34, height: 34)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.accountEmail ?? "Compte Gmail connecté")
                        .font(.system(size: 13, weight: .semibold))
                    Text(model.isPollingEnabled ? "Polling actif toutes les 20 s" : "Polling en pause")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("Polling", isOn: Binding(
                    get: { model.isPollingEnabled },
                    set: { model.setPollingEnabled($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .help("Activer ou suspendre le polling Gmail")
            }

            HStack(spacing: 10) {
                Button {
                    Task { await model.pollNow() }
                } label: {
                    HStack(spacing: 7) {
                        if model.isBusy {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("Vérifier maintenant")
                    }
                }
                .disabled(model.isBusy)

                Button("Déconnecter", role: .destructive) {
                    Task { await model.disconnectGmail() }
                }

                Spacer()

                Button("Modifier les identifiants") {
                    Task { await model.disconnectGmail() }
                }
                .buttonStyle(.link)
            }
        }
    }

    private var recentCodesCard: some View {
        card(title: "Codes détectés", subtitle: "Session en cours · aucun historique persistant pour l’instant") {
            if model.recentCodes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "number")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Aucun code détecté")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Les nouveaux emails Gmail contenant un code apparaîtront ici au prochain polling.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.recentCodes) { code in
                        codeRow(code)
                        if code.id != model.recentCodes.last?.id {
                            Divider()
                                .padding(.vertical, 8)
                        }
                    }
                }
            }
        }
    }

    private func codeRow(_ code: DetectedCode) -> some View {
        HStack(spacing: 12) {
            Text("M")
                .font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 2) {
                Text(code.sender)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(code.subject)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Text(code.formattedCode)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()

            Button {
                copy(code)
            } label: {
                Image(systemName: copiedCodeID == code.id ? "checkmark" : "doc.on.doc")
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.borderless)
            .help("Copier le code")
        }
        .padding(.vertical, 3)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
            Text("Traitement local · le contenu des emails n’est jamais envoyé à un serveur Code Island.")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private func card<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.primary.opacity(0.09), lineWidth: 1)
        )
    }

    private func labeledField(
        _ label: String,
        text: Binding<String>,
        prompt: String,
        secure: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            if secure {
                SecureField(prompt, text: text)
                    .textFieldStyle(.roundedBorder)
            } else {
                TextField(prompt, text: text)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private func copy(_ code: DetectedCode) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code.code, forType: .string)
        copiedCodeID = code.id

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if copiedCodeID == code.id {
                copiedCodeID = nil
            }
        }
    }
}
