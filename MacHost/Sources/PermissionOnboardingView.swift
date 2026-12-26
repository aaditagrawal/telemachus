import AppKit
import SwiftUI

private enum OnboardingStep: Int, CaseIterable {
    case screenCapture
    case accessibility
    case ready

    var number: Int { rawValue + 1 }

    var title: String {
        switch self {
        case .screenCapture: return "Screen Capture"
        case .accessibility: return "Touch Control"
        case .ready: return "Ready"
        }
    }
}

struct TelemachusRootView: View {
    @ObservedObject var settings: DisplaySettings

    var body: some View {
        Group {
            if settings.hasCompletedOnboarding {
                SettingsView(settings: settings)
            } else {
                PermissionOnboardingView(settings: settings)
            }
        }
        .tint(.signalOrange)
        .accentColor(.signalOrange)
        .frame(width: 480, height: SettingsView.preferredHeight)
    }
}

struct PermissionOnboardingView: View {
    @ObservedObject var settings: DisplaySettings
    @State private var step: OnboardingStep
    @State private var screenRequestStarted = false
    @State private var accessibilityRequestStarted = false

    private var screenPermissionName: String {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
            ? "Screen & System Audio Recording"
            : "Screen Recording"
    }

    init(settings: DisplaySettings) {
        self.settings = settings

        let initialStep: OnboardingStep
        if !settings.hasScreenRecordingPermission {
            initialStep = .screenCapture
        } else if !settings.hasAccessibilityPermission {
            initialStep = .accessibility
        } else {
            initialStep = .ready
        }
        _step = State(initialValue: initialStep)
    }

    var body: some View {
        VStack(spacing: 0) {
            onboardingHeader
            GeometryReader { bounds in
                ScrollView {
                    Group {
                        switch step {
                        case .screenCapture: screenCaptureStep
                        case .accessibility: accessibilityStep
                        case .ready: readyStep
                        }
                    }
                    .padding(.horizontal, 34)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: bounds.size.height)
                    .id(step)
                    .transition(.opacity)
                }
            }
            Divider()
            HStack {
                Text("Telemachus only uses these permissions while streaming.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Link(
                    "A fork of SideScreen",
                    destination: URL(string: "https://github.com/tranvuongquocdat/SideScreen")!
                )
                    .font(.system(size: 11, weight: .medium))
            }
            .tint(.primary)
            .padding(.horizontal, 20)
            .frame(height: 48)
        }
        .onChange(of: settings.hasScreenRecordingPermission) { granted in
            guard granted, step == .screenCapture else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                step = settings.hasAccessibilityPermission ? .ready : .accessibility
            }
        }
        .onChange(of: settings.hasAccessibilityPermission) { granted in
            guard granted, step == .accessibility else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                step = .ready
            }
        }
    }

    private var onboardingHeader: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Set up Telemachus")
                        .font(.system(size: 21, weight: .semibold)).tracking(-0.45)
                    Text("Step \(step.number) of \(OnboardingStep.allCases.count)")
                        .font(.callout).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                DisplayLayers(connection: .idle)
            }
            .foregroundStyle(.white)
            .padding(.leading, 16).padding(.trailing, 8)
            .background(Color.graphite)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            HStack(spacing: 8) {
                ForEach(OnboardingStep.allCases, id: \.rawValue) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule()
                            .fill(item.rawValue <= step.rawValue
                                  ? Color.signalOrange
                                  : Color.secondary.opacity(0.18))
                            .frame(height: 3)
                        Text(item.title)
                            .font(.system(size: 10, weight: item == step ? .semibold : .regular))
                            .foregroundStyle(item.rawValue <= step.rawValue ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    private var screenCaptureStep: some View {
        VStack(spacing: 24) {
            VStack(spacing: 9) {
                Text("Allow screen capture")
                    .font(.system(size: 24, weight: .semibold))
                Text("Telemachus needs \(screenPermissionName) access to show your Mac screen on your tablet.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            permissionExplanation(
                rows: [
                    ("display", "Required for mirroring and extended display"),
                    ("speaker.slash.fill", "System audio is not captured"),
                    ("lock.shield.fill", "Video stays on your USB or local connection")
                ]
            )

            VStack(spacing: 10) {
                Button {
                    screenRequestStarted = true
                    settings.requestScreenRecordingPermission()
                } label: {
                    Label(
                        screenRequestStarted ? "Open \(screenPermissionName) Settings" : "Allow \(screenPermissionName)",
                        systemImage: "gear"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if screenRequestStarted && !settings.hasScreenRecordingPermission {
                    Label("Enable Telemachus in the list. macOS may ask you to quit and reopen it.", systemImage: "arrow.turn.down.left")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var accessibilityStep: some View {
        VStack(spacing: 24) {
            VStack(spacing: 9) {
                HStack(spacing: 7) {
                    Text("Enable touch control")
                        .font(.system(size: 24, weight: .semibold))
                    Text("Optional")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.thinMaterial, in: Capsule())
                }

                Text("Accessibility lets taps and gestures on the tablet control the Mac. Streaming works without it.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            permissionExplanation(
                rows: [
                    ("cursorarrow.click.2", "Tap, scroll, drag, and pinch from the tablet"),
                    ("keyboard", "No keyboard or text contents are read"),
                    ("switch.2", "Touch control can be disabled at any time")
                ]
            )

            VStack(spacing: 10) {
                Button {
                    accessibilityRequestStarted = true
                    settings.requestAccessibilityPermission()
                } label: {
                    Label(
                        accessibilityRequestStarted ? "Open Accessibility Settings" : "Enable Touch Control",
                        systemImage: "hand.tap"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("Continue without touch control") {
                    settings.touchEnabled = false
                    withAnimation(.easeInOut(duration: 0.25)) {
                        step = .ready
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
    }

    private var readyStep: some View {
        VStack(spacing: 24) {
            VStack(spacing: 9) {
                Text("Ready for your tablet")
                    .font(.system(size: 24, weight: .semibold))
                Text("Connect your tablet with a USB cable. Telemachus will open the Android app automatically.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 0) {
                readinessRow(
                    symbol: "rectangle.on.rectangle",
                    title: screenPermissionName,
                    status: settings.hasScreenRecordingPermission ? "Granted" : "Required"
                )
                Divider().padding(.leading, 38)
                readinessRow(
                    symbol: "hand.tap",
                    title: "Touch control",
                    status: settings.hasAccessibilityPermission && settings.touchEnabled ? "Enabled" : "Not enabled"
                )
                Divider().padding(.leading, 38)
                readinessRow(
                    symbol: "cable.connector",
                    title: "Connection",
                    status: "USB"
                )
            }
            .padding(.horizontal, 14)
            .settingsPanel()

            Button {
                if settings.connectionMode != .usb {
                    settings.connectionMode = .usb
                }
                settings.hasCompletedOnboarding = true
                if !settings.isRunning {
                    settings.toggleServer()
                }
            } label: {
                Label("Start over USB", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!settings.hasScreenRecordingPermission)

            if !settings.hasScreenRecordingPermission {
                Button("Back to screen capture") {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        step = .screenCapture
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
            }
        }
    }

    private func permissionExplanation(rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Label {
                    Text(row.1)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: row.0)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 18)
                }
            }
        }
        .padding(14)
        .settingsPanel()
    }

    private func readinessRow(
        symbol: String,
        title: String,
        status: String
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.signalOrange)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 12))
            Spacer()
            Text(status)
                .font(.callout.weight(.medium))
        }
        .frame(height: 42)
    }
}
