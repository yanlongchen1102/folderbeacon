import SwiftUI

struct LicenseSettingsView: View {
    @ObservedObject var license: LicenseManager
    @ObservedObject private var language = AppLanguage.shared
    @State private var keyInput = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showingDeactivateConfirm = false

    private var buyURL: URL {
        URL(string: language.localization == "zh-Hans"
            ? "https://folderbeacon.com/zh-cn/checkout/"
            : "https://folderbeacon.com/checkout/")!
    }
    private var lostKeyURL: URL {
        URL(string: language.localization == "zh-Hans"
            ? "https://folderbeacon.com/zh-cn/welcome/"
            : "https://folderbeacon.com/welcome/")!
    }

    private var analyticsProperties: [String: Any] {
        var properties: [String: Any] = ["license_state": license.state.analyticsLabel]
        if let days = license.state.trialDaysLeft() { properties["trial_days_left"] = days }
        return properties
    }

    var body: some View {
        Form {
            switch license.state {
            case .trial:
                Section {
                    Text(L10n.format("Free trial: %d days left", license.state.trialDaysLeft() ?? 0)).font(.headline)
                    Text(L10n.string("All features are unlocked during the trial. Purchase once to keep FolderBeacon forever."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                buySection
                activationSection
            case .trialExpired:
                Section {
                    Text(L10n.string("Your free trial has ended")).font(.headline)
                    Text(L10n.string("Auto popup and folder search are paused until you activate a license."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                buySection
                activationSection
            case .verificationRequired:
                Section {
                    Text(L10n.string("Connect to the internet to verify your license")).font(.headline)
                    Button(L10n.string("Retry")) { license.revalidateIfNeeded() }
                        .disabled(isWorking)
                }
            case .licensed(let maskedKey):
                Section {
                    LabeledContent(L10n.string("License"), value: maskedKey)
                        .font(.system(.body, design: .monospaced))
                    Text(L10n.string("This Mac is activated")).foregroundStyle(.secondary)
                    Button(L10n.string("Deactivate this Mac")) { showingDeactivateConfirm = true }
                        .disabled(isWorking)
                        .confirmationDialog(L10n.string("Deactivate this Mac?"), isPresented: $showingDeactivateConfirm) {
                            Button(L10n.string("Deactivate"), role: .destructive) { deactivate() }
                            Button(L10n.string("Cancel"), role: .cancel) {}
                        } message: {
                            Text(L10n.string("You can activate this license on another Mac afterwards."))
                        }
                }
            case .legacy:
                Section {
                    Text(L10n.string("You're an early FolderBeacon user — all features are free for you, forever.")).font(.headline)
                    Text(L10n.string("Thank you for being here from the start. If you purchase a license to support development, you can activate it below."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                buySection
                activationSection
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }
            Section {
                Link(L10n.string("Lost your license key?"), destination: lostKeyURL)
            }
        }
        .formStyle(.grouped)
    }

    private var buySection: some View {
        Section {
            Button {
                UsageAnalytics.capture(.buyClicked, properties: analyticsProperties)
                NSWorkspace.shared.open(buyURL)
            } label: {
                Label(L10n.string("Buy FolderBeacon"), systemImage: "cart")
            }
            .buttonStyle(.link)
            Text(L10n.string("One-time purchase, US$12. Works on up to 3 Macs."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var activationSection: some View {
        Section(L10n.string("Activate")) {
            TextField(L10n.string("License key (FB-…)"), text: $keyInput)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            HStack {
                Button(L10n.string("Activate")) { activate() }
                    .disabled(isWorking || keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if isWorking { ProgressView().controlSize(.small) }
            }
            Text(L10n.string("After purchasing, the key is emailed to your purchase address."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func activate() {
        errorMessage = nil
        isWorking = true
        let key = keyInput
        // Read before activating: success changes the license state.
        let properties = analyticsProperties
        func fail(_ message: String, reason: String) {
            errorMessage = message
            UsageAnalytics.capture(.licenseActivationFailed, properties: properties.merging(["reason": reason]) { _, new in new })
        }
        Task {
            defer { isWorking = false }
            do {
                try await license.activate(key: key)
                keyInput = ""
                UsageAnalytics.capture(.licenseActivationSucceeded, properties: properties)
            } catch LicenseActivationError.notConfigured {
                fail(L10n.string("Licensing is not configured in this build."), reason: "not_configured")
            } catch LicenseActivationError.emptyKey {
                fail(L10n.string("Enter your license key."), reason: "empty_key")
            } catch let error as LicenseClientError {
                fail(error.localizedMessage, reason: error.analyticsReason)
            } catch {
                fail(error.localizedDescription, reason: error as? LicenseActivationError == .invalidToken ? "invalid_token" : "unknown")
            }
        }
    }

    private func deactivate() {
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await license.deactivateThisMac() }
            catch let error as LicenseClientError { errorMessage = error.localizedMessage }
            catch { errorMessage = error.localizedDescription }
        }
    }
}
