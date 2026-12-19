import Cocoa
import SwiftUI

enum DisplaySourceMode: String, CaseIterable, Identifiable {
    case extended
    case currentMain

    var id: String { rawValue }
    var title: String {
        switch self {
        case .extended: return "Extend desktop"
        case .currentMain: return "Mirror main display"
        }
    }
}

// MARK: - Settings groups

private struct SettingsRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 8)
            configuration.content.foregroundStyle(.secondary)
        }
    }
}

extension View {
    func settingsPanel() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.09)))
    }
}

struct FrostedGroupBox<Content: View, Trailing: View>: View {
    let title: String
    var icon: String?
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.signalOrange)
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                trailing
            }
            content
        }
        .padding(14)
        .settingsPanel()
    }
}

extension FrostedGroupBox where Trailing == EmptyView {
    init(title: String, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
        self.trailing = EmptyView()
    }
}

// MARK: - Settings View

struct SettingsView: View {
    // Leave room for the title bar on smaller desktops with a visible Dock.
    static let preferredHeight = min(720, (NSScreen.main?.visibleFrame.height ?? 760) - 40)

    @ObservedObject var settings: DisplaySettings
    @State private var showResetConfirmation = false
    // Plain strings for the custom resolution fields: TextField(value:format:)
    // only commits on Return/focus-loss, so clicking Apply read stale values,
    // and .number formatting injected locale grouping separators ("1,200").
    @State private var customWidthText = ""
    @State private var customHeightText = ""
    @State private var daemonEnabled = false

    private var customWidthValue: Int? { Int(customWidthText.trimmingCharacters(in: .whitespaces)) }
    private var customHeightValue: Int? { Int(customHeightText.trimmingCharacters(in: .whitespaces)) }
    private var customResolutionValid: Bool {
        guard let w = customWidthValue, let h = customHeightValue else { return false }
        return DisplaySettings.isValidCustomResolution(width: w, height: h)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Telemachus").font(.system(size: 20, weight: .semibold)).tracking(-0.5)
                Spacer()
                Picker("Connection", selection: $settings.connectionMode) {
                    Text("USB").tag(ConnectionMode.usb)
                    Text("Wireless").tag(ConnectionMode.wireless)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 168)
                Menu {
                    Button("Reset Settings…") { showResetConfirmation = true }
                    Link("Forked from SideScreen", destination: URL(string: "https://github.com/tranvuongquocdat/SideScreen")!)
                    Divider()
                    Button("Restart Telemachus", action: restartApp)
                    Button("Quit Telemachus") { NSApp.terminate(nil) }
                } label: {
                    Label("App options", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .font(.title3)
                .help("App options")
            }
            .tint(.primary)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .alert("Reset Settings?", isPresented: $showResetConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Reset", role: .destructive) {
                    settings.resetToDefaults()
                    NSApp.windows.first { $0.title == "Telemachus" }?.center()
                }
            } message: {
                Text("This will restore the default settings.")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ConnectionPanel(settings: settings)
                    if settings.connectionMode == .wireless {
                        WirelessSection(settings: settings,
                                        pairedDeviceStore: (NSApp.delegate as? AppDelegate)?.pairedDeviceStore ?? PairedDeviceStore())
                    }
                    displayControls
                    VStack(spacing: 8) {
                        DisclosureGroup {
                            streamingControls
                        } label: {
                            HStack {
                                Text("Streaming").fontWeight(.semibold)
                                Spacer()
                                Text(settings.gamingBoost ? "Gaming Boost" : "\(settings.bitrate) Mbps")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Divider()
                        DisclosureGroup {
                            startupControls
                        } label: {
                            Text("Startup").fontWeight(.semibold)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .settingsPanel()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .id(settings.connectionMode)
        }
        .labeledContentStyle(SettingsRowStyle())
        .toggleStyle(.switch)
    }

    private var displayControls: some View {
        FrostedGroupBox(title: "Display", icon: "display", content: {
            LabeledContent("Source") {
                if settings.isRunning {
                    Label(settings.displaySource.title, systemImage: "lock")
                } else {
                    Picker("Source", selection: $settings.displaySource) {
                        ForEach(DisplaySourceMode.allCases) { source in Text(source.title).tag(source) }
                    }
                    .labelsHidden()
                }
            }
            .help(settings.isRunning ? "Stop streaming to change the display source." : "Mirror this Mac or create a separate desktop.")
            if settings.displaySource == .extended {
                LabeledContent("Virtual displays") {
                    Picker("Virtual displays", selection: $settings.virtualDisplayCount) {
                        ForEach(1...VirtualDisplayManager.maxDisplayCount, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                }
                if settings.virtualDisplayCount > 1 {
                    LabeledContent("Stream display") {
                        Picker("Stream display", selection: $settings.streamedDisplayIndex) {
                            ForEach(0..<settings.virtualDisplayCount, id: \.self) { index in
                                Text("Telemachus \(index + 1)").tag(index)
                            }
                        }
                        .labelsHidden()
                    }
                }
                Text("Displays sit side by side. Changing the count or selection restarts the stream.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            resolutionControls
            LabeledContent("Rotation") {
                Picker("Rotation", selection: $settings.rotation) {
                    ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
                }
                .labelsHidden()
            }
            LabeledContent("Refresh rate") {
                Picker("Refresh rate", selection: $settings.refreshRate) {
                    ForEach([30, 60, 90, 120], id: \.self) { Text("\($0) Hz").tag($0) }
                }
                .labelsHidden()
            }
            if settings.clientConnected, let maxHz = settings.connectedDeviceMaxRefreshRate {
                if settings.refreshRate > maxHz {
                    Label("This device supports up to \(maxHz) Hz.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                }
            } else if settings.refreshRate >= 90 {
                Text("Check that your device supports this refresh rate.").font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            SettingsToggle("HiDPI (Retina)", hint: "Render at 2× for sharper text. Uses more bandwidth.", isOn: $settings.hiDPI)
                .disabled(settings.isRunning)
            SettingsToggle("Touch control", hint: settings.hasAccessibilityPermission ? "Control your Mac from the tablet." : "Enable Accessibility in Connection details to use touch.", isOn: $settings.touchEnabled)
        }, trailing: {
            Button("Arrange Displays…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.displays?displayArrangement")!)
            }
            .tint(.primary)
            .controlSize(.small)
        })
    }

    @ViewBuilder private var resolutionControls: some View {
        HStack {
            Text(settings.displaySource == .extended ? "Resolution" : "Stream resolution")
            Spacer()
            Toggle("Show all", isOn: $settings.showAllResolutions)
                .toggleStyle(.checkbox).controlSize(.small).fixedSize()
                .help("Show all presets and custom sizes")
            Picker("Resolution", selection: $settings.resolution) {
                if settings.showAllResolutions {
                    ForEach(DisplaySettings.resolutionGroups) { group in
                        Section("\(group.name) · \(group.ratio)") {
                            ForEach(group.resolutions, id: \.self) { resolution in
                                Text(resolution.replacingOccurrences(of: "x", with: " × ")).tag(resolution)
                            }
                        }
                    }
                } else {
                    ForEach(DisplaySettings.commonResolutions, id: \.self) { resolution in
                        Text(resolution.replacingOccurrences(of: "x", with: " × ")).tag(resolution)
                    }
                }
                if !(settings.showAllResolutions ? DisplaySettings.allResolutions : DisplaySettings.commonResolutions).contains(settings.resolution) {
                    Text(settings.resolution.replacingOccurrences(of: "x", with: " × ")).tag(settings.resolution)
                }
            }
            .labelsHidden()
        }
        if settings.showAllResolutions {
            LabeledContent("Custom size") {
                TextField("Width", text: $customWidthText).frame(width: 68)
                Text("×").foregroundStyle(.secondary)
                TextField("Height", text: $customHeightText).frame(width: 68)
                Button("Apply") {
                    guard customResolutionValid, let width = customWidthValue, let height = customHeightValue else { return }
                    settings.customWidth = width
                    settings.customHeight = height
                    settings.applyCustomResolution()
                }
                .disabled(!customResolutionValid)
            }
            .onAppear {
                customWidthText = String(settings.customWidth)
                customHeightText = String(settings.customHeight)
            }
            if !customResolutionValid {
                Text("Supported range: 640–7680 × 480–4320").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var streamingControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsToggle("Gaming Boost", hint: "Use 45 Mbps and ultra-low latency with no frame reordering.", isOn: $settings.gamingBoost)
            Divider()
            LabeledContent("Bitrate", value: "\(settings.effectiveBitrate) Mbps").monospacedDigit()
            HStack {
                ForEach([20, 35, 50, 80, 120], id: \.self) { rate in
                    Button { settings.bitrate = rate } label: {
                        Text("\(rate)").frame(maxWidth: .infinity)
                    }
                    .disabled(settings.gamingBoost)
                }
            }
            Slider(value: Binding(
                get: { Double(settings.effectiveBitrate) },
                set: { settings.bitrate = Int($0) }
            ), in: 10...200, step: 5) {
                Text("Bitrate")
            } minimumValueLabel: { Text("10") } maximumValueLabel: { Text("200") }
            .labelsHidden()
            .disabled(settings.gamingBoost)
            Text("Quality preset")
            Picker("Quality preset", selection: settings.gamingBoost ? .constant(settings.effectiveQuality) : $settings.quality) {
                Text("Ultra Low").tag("ultralow")
                Text("Low").tag("low")
                Text("Medium").tag("medium")
                Text("High").tag("high")
            }
            .labelsHidden().pickerStyle(.segmented)
            .disabled(settings.gamingBoost)
        }
        .padding(.top, 12)
    }

    private var startupControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsToggle("Launch at Login", isOn: Binding(
                get: { daemonEnabled },
                set: { newValue in
                    do {
                        if newValue {
                            try DaemonManager.shared.enable()
                        } else {
                            try DaemonManager.shared.disable()
                        }
                    } catch {
                        print("Daemon toggle failed: \(error)")
                    }
                    daemonEnabled = DaemonManager.shared.isEnabled
                }
            ))
            .onAppear { daemonEnabled = DaemonManager.shared.isEnabled }
            SettingsToggle("Auto-start streaming on launch", isOn: $settings.autoStartStreamingOnLaunch)
            LabeledContent("Startup mode") {
                Picker("Startup mode", selection: $settings.startupMode) {
                    Text("USB").tag(ConnectionMode.usb)
                    Text("Wireless").tag(ConnectionMode.wireless)
                }
                .labelsHidden().pickerStyle(.segmented)
                .disabled(!settings.autoStartStreamingOnLaunch)
            }
            SettingsToggle("Hide Dock icon", hint: "Open settings from the menu bar instead.", isOn: $settings.hideDockIcon)
        }
        .padding(.top, 12)
    }

    /// Restart the app by launching a new instance and terminating current one
    private func restartApp() {
        // Get the app bundle path
        guard let appPath = Bundle.main.bundlePath as String? else {
            print("❌ Could not get app path")
            return
        }

        // Use Process to launch a new instance after a short delay
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.5 && open \"\(appPath)\""]

        do {
            try task.run()
            // Terminate current app
            NSApp.terminate(nil)
        } catch {
            print("❌ Failed to restart: \(error)")
        }
    }
}

private struct SettingsToggle: View {
    let title: String
    let hint: String?
    @Binding var isOn: Bool

    init(_ title: String, hint: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.hint = hint
        self._isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let hint { Text(hint).font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ConnectionPanel: View {
    @ObservedObject var settings: DisplaySettings

    private var needsPermission: Bool { !settings.hasScreenRecordingPermission && !settings.isRunning }

    private struct Status {
        let title: String
        let subtitle: String
        let layers: DisplayLayers.Connection
    }

    private var connectionStatus: Status {
        if needsPermission {
            return Status(title: "Screen access needed", subtitle: "Allow screen recording to share your Mac.", layers: .idle)
        }
        if !settings.isRunning {
            return Status(title: "Server stopped", subtitle: "Start the server to accept connections.", layers: .idle)
        }
        if !settings.clientConnected {
            return Status(title: "Waiting for a device", subtitle: connectionHint, layers: .waiting)
        }
        let device = settings.connectedDeviceModel ?? settings.currentWirelessDevice ?? "Connected device"
        return Status(title: device, subtitle: settings.connectionMode == .usb ? "Streaming over USB" : "Streaming wirelessly", layers: .streaming)
    }

    private var connectionHint: String {
        if settings.connectionMode == .wireless { return "Scan the code or reconnect a paired device." }
        if !settings.adbInstalled { return "ADB missing. See Connection details." }
        if !settings.usbDeviceConnected { return "Connect via USB and allow debugging." }
        return "Open Telemachus on the tablet."
    }

    var body: some View {
        let status = connectionStatus
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(status.title).font(.system(size: 21, weight: .semibold)).tracking(-0.45)
                        .lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.85)
                    Text(status.subtitle).font(.callout).foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                    Group {
                        if needsPermission {
                            Button("Allow access…", action: settings.requestScreenRecordingPermission)
                        } else if settings.isRunning {
                            Button(action: settings.toggleServer) { Label("Stop", systemImage: "stop.fill") }
                        } else {
                            Button(action: settings.toggleServer) { Label("Start", systemImage: "play.fill") }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(settings.isRunning ? Color(white: 0.9) : .signalOrange)
                    .foregroundStyle(.black).fontWeight(.medium)
                    .controlSize(.large).padding(.top, 7)
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                DisplayLayers(connection: status.layers)
            }
            .foregroundStyle(.white)
            .padding(.leading, 16).padding(.trailing, 8)
            .background(Color.graphite).clipped()
            if settings.clientConnected {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Frame rate").font(.callout).foregroundStyle(.secondary)
                        Text(String(format: "%.1f fps", settings.currentFPS)).font(.headline)
                    }
                    .frame(minWidth: 70, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Bitrate").font(.callout).foregroundStyle(.secondary)
                        Text(String(format: "%.1f Mbps", settings.currentBitrate)).font(.headline)
                    }
                    .frame(minWidth: 88, alignment: .leading)
                    if let level = settings.tabletBrightness, let session = settings.tabletBrightnessSession {
                        Divider()
                        VStack(spacing: 3) {
                            LabeledContent("Tablet brightness", value: "\(level)%").font(.callout)
                            Slider(value: Binding(
                                get: { Double(settings.tabletBrightness ?? level) },
                                set: { settings.setTabletBrightness(UInt8($0.rounded()), session: session) }
                            ), in: 1...100)
                            .id(session)
                            .accessibilityLabel("Tablet brightness")
                            .accessibilityValue("\(level)%")
                        }
                    } else if let maxHz = settings.connectedDeviceMaxRefreshRate {
                        Divider()
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Display limit").font(.callout).foregroundStyle(.secondary)
                            Text("\(maxHz) Hz").font(.headline)
                        }
                    }
                }
                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 10)
                Divider().padding(.horizontal, 14)
            }
            if settings.showPostUpdatePermissionHint {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Permissions after update", systemImage: "exclamationmark.triangle")
                        Spacer()
                        Button("Dismiss", action: settings.dismissPostUpdatePermissionHint)
                    }
                    Text("If capture or touch stopped working, remove Telemachus with − in System Settings, then add it again with +. Toggling access alone may keep the old grant.")
                    HStack {
                        Link("Screen Recording", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                        Link("Accessibility", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
                .font(.callout)
                .padding(14)
                Divider().padding(.horizontal, 14)
            }
            DisclosureGroup("Connection details") {
                details.padding(.top, 10)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
        .settingsPanel()
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("Display source", value: settings.displayCreated ? "Active" : "Inactive")
                .help(settings.displaySource == .extended ? "An extended desktop on this Mac." : "A mirror of the main Mac display.")
            if settings.clientConnected, let maxHz = settings.connectedDeviceMaxRefreshRate {
                LabeledContent("Maximum refresh rate", value: "\(maxHz) Hz")
            }
            if settings.isRunning {
                LabeledContent("Capture method", value: settings.captureMethod)
                    .help("macOS uses CGDisplayStream as a fallback if ScreenCaptureKit cannot capture this display.")
            }
            LabeledContent(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 ? "Screen & System Audio" : "Screen Recording") {
                if settings.hasScreenRecordingPermission {
                    Text("Granted")
                } else {
                    Button("Allow capture…", action: settings.requestScreenRecordingPermission)
                }
            }
            LabeledContent("Accessibility") {
                if settings.hasAccessibilityPermission {
                    Text("Granted")
                } else {
                    Button("Allow touch…", action: settings.requestAccessibilityPermission)
                }
            }
            .help("Only required for controlling your Mac from a tablet.")
            Divider()
            if settings.connectionMode == .usb {
                LabeledContent("Android Debug Bridge", value: settings.adbInstalled ? "Installed" : "Missing")
                if !settings.adbInstalled {
                    Text("brew install android-platform-tools").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
                LabeledContent("USB device", value: settings.usbDeviceConnected ? "Detected" : "Not detected")
                    .help("Connect a data cable and allow USB debugging on your tablet.")
                LabeledContent("ADB reverse", value: settings.adbReverseConfigured ? "Configured" : "Pending")
                    .help("The server forwards the port over USB automatically once you authorize the tablet.")
                if settings.availableADBDevices.count > 1 {
                    Picker("Target tablet", selection: $settings.adbDeviceSerial) {
                        ForEach(settings.availableADBDevices, id: \.self) { Text($0).tag($0) }
                    }
                }
            } else {
                LabeledContent("Network", value: settings.wifiConnected ? "Connected" : "Disconnected")
                LabeledContent("Listening on", value: settings.isRunning ? settings.listeningAddress.map { "\($0):\(settings.port)" } ?? "Unavailable" : "Stopped")
            }
            LabeledContent("Server port") {
                TextField("Port", value: $settings.port, format: .number.grouping(.never))
                    .frame(width: 74).disabled(settings.isRunning)
            }
            if settings.isRunning {
                Text("Stop the server to change the port.").foregroundStyle(.secondary)
            } else if settings.connectionMode == .wireless {
                Text("After changing ports, scan the new QR code on each tablet.").foregroundStyle(.secondary)
            } else if settings.port != 54321 {
                Text("Use the same port in the Android app.").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }
}

// MARK: - Display Settings

class DisplaySettings: ObservableObject {
    private let defaults: UserDefaults
    private let keyPrefix = "Telemachus_"

    @Published var resolution: String {
        didSet { save("resolution", resolution) }
    }
    @Published var refreshRate: Int {
        didSet { save("refreshRate", refreshRate) }
    }
    @Published var hiDPI: Bool {
        didSet { save("hiDPI", hiDPI) }
    }
    @Published var bitrate: Int {
        didSet { save("bitrate", bitrate) }
    }
    @Published var quality: String {
        didSet { save("quality", quality) }
    }
    @Published var gamingBoost: Bool {
        didSet { save("gamingBoost", gamingBoost) }
    }
    @Published var port: UInt16 {
        didSet { save("port", Int(port)) }
    }
    @Published var rotation: Int {
        didSet { save("rotation", rotation) }
    }
    @Published var showAllResolutions: Bool {
        didSet { save("showAllResolutions", showAllResolutions) }
    }
    @Published var customWidth: Int {
        didSet { save("customWidth", customWidth) }
    }
    @Published var customHeight: Int {
        didSet { save("customHeight", customHeight) }
    }
    @Published var touchEnabled: Bool {
        didSet { save("touchEnabled", touchEnabled) }
    }
    @Published var connectionMode: ConnectionMode {
        didSet { save("connectionMode", connectionMode.rawValue) }
    }
    @Published var autoStartStreamingOnLaunch: Bool {
        didSet { save("autoStartStreamingOnLaunch", autoStartStreamingOnLaunch) }
    }
    @Published var hideDockIcon: Bool {
        didSet { save("hideDockIcon", hideDockIcon) }
    }
    @Published var startupMode: ConnectionMode {
        didSet { save("startupMode", startupMode.rawValue) }
    }
    @Published var displaySource: DisplaySourceMode {
        didSet { save("displaySource", displaySource.rawValue) }
    }
    @Published var hasCompletedOnboarding: Bool {
        didSet { save("hasCompletedOnboarding", hasCompletedOnboarding) }
    }
    @Published var adbDeviceSerial: String {
        didSet { save("adbDeviceSerial", adbDeviceSerial) }
    }
    /// Number of virtual displays created in extended mode (1...4).
    @Published var virtualDisplayCount: Int {
        didSet {
            let count = VirtualDisplayManager.clampedDisplayCount(virtualDisplayCount)
            if count != virtualDisplayCount { virtualDisplayCount = count }
            let index = VirtualDisplayManager.clampedIndex(
                streamedDisplayIndex, count: virtualDisplayCount
            ) ?? 0
            if index != streamedDisplayIndex { streamedDisplayIndex = index }
            save("virtualDisplayCount", virtualDisplayCount)
        }
    }
    /// Index of the virtual display that gets streamed (0-based).
    @Published var streamedDisplayIndex: Int {
        didSet {
            let index = VirtualDisplayManager.clampedIndex(
                streamedDisplayIndex, count: virtualDisplayCount
            ) ?? 0
            if index != streamedDisplayIndex { streamedDisplayIndex = index }
            save("streamedDisplayIndex", streamedDisplayIndex)
        }
    }
    /// Selected Linux client target IP for the SSH trigger.
    @Published var linuxTargetIP: String {
        didSet { save("linuxTargetIP", linuxTargetIP) }
    }
    /// Explicit SSH username on the Linux host.
    @Published var linuxSSHUser: String {
        didSet { save("linuxSSHUser", linuxSSHUser) }
    }
    /// Last status text from triggering the Linux client.
    @Published var linuxTriggerStatus: String {
        didSet { save("linuxTriggerStatus", linuxTriggerStatus) }
    }

    // Runtime state (not persisted)
    @Published var displayCreated = false
    @Published var clientConnected = false
    @Published var tabletBrightness: UInt8?
    var tabletBrightnessSession: TabletBrightness.Session?
    var onSetTabletBrightness: ((UInt8, UInt64) -> Void)?

    func setTabletBrightness(_ level: UInt8, session: TabletBrightness.Session) {
        guard tabletBrightness != nil, tabletBrightnessSession == session,
              TabletBrightness.isValid(level) else { return }
        tabletBrightness = level
        onSetTabletBrightness?(level, session.connection)
    }

    /// Model string reported by the connected Android client (wire type 11).
    @Published var connectedDeviceModel: String?
    /// Max panel refresh rate (Hz) reported by the connected Android client.
    @Published var connectedDeviceMaxRefreshRate: Int?
    /// Device name of the wireless client currently streaming (nil when none).
    /// WirelessSection reads this to show a "Connected" badge on the matching row.
    @Published var currentWirelessDevice: String?
    /// Shown after a build/version change until the user dismisses it or both
    /// privacy grants look healthy again. Avoids the brittle admin `tccutil`
    /// reset path that XProtect has flagged in related apps.
    @Published var showPostUpdatePermissionHint = false
    @Published var hasScreenRecordingPermission = false
    @Published var hasAccessibilityPermission = false
    @Published var adbInstalled = false
    @Published var adbReverseConfigured = false
    @Published var usbDeviceConnected = false
    @Published var availableADBDevices: [String] = []
    @Published var wifiConnected = false
    @Published var listeningAddress: String?
    @Published var isRunning = false
    @Published var currentFPS: Double = 0
    @Published var currentBitrate: Double = 0
    @Published var captureMethod: String = "Initializing..."
    @Published var wirelessTokenError: String?

    var onToggleServer: (() -> Void)?
    var onRequestScreenRecordingPermission: (() -> Void)?
    var onRequestAccessibilityPermission: (() -> Void)?
    var onResetWirelessToken: (() -> Bool)?
    var onStartLinuxClient: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.resolution = defaults.string(forKey: keyPrefix + "resolution") ?? "2000x1200"
        self.refreshRate = defaults.object(forKey: keyPrefix + "refreshRate") as? Int ?? 60  // Default: 60 — balanced for most tablets. 120 may saturate high-res panel pipelines.
        self.hiDPI = defaults.bool(forKey: keyPrefix + "hiDPI")
        self.bitrate = defaults.object(forKey: keyPrefix + "bitrate") as? Int ?? 35
        self.quality = defaults.string(forKey: keyPrefix + "quality") ?? "ultralow"  // Default: fastest encoding
        self.gamingBoost = defaults.bool(forKey: keyPrefix + "gamingBoost")
        // Default port 54321 (was 8888 in <=0.7.1; 8888 collides with jupyter/splunk/HP printers).
        // Existing users keep their saved value.
        self.port = UInt16(defaults.object(forKey: keyPrefix + "port") as? Int ?? 54321)
        self.rotation = defaults.object(forKey: keyPrefix + "rotation") as? Int ?? 0
        self.showAllResolutions = defaults.bool(forKey: keyPrefix + "showAllResolutions")
        self.customWidth = defaults.object(forKey: keyPrefix + "customWidth") as? Int ?? 1920
        self.customHeight = defaults.object(forKey: keyPrefix + "customHeight") as? Int ?? 1200
        self.touchEnabled = defaults.object(forKey: keyPrefix + "touchEnabled") as? Bool ?? true
        let modeRaw = defaults.string(forKey: keyPrefix + "connectionMode") ?? ConnectionMode.usb.rawValue
        self.connectionMode = ConnectionMode(rawValue: modeRaw) ?? .usb
        self.autoStartStreamingOnLaunch = defaults.object(forKey: keyPrefix + "autoStartStreamingOnLaunch") as? Bool ?? true
        self.hideDockIcon = defaults.object(forKey: keyPrefix + "hideDockIcon") as? Bool ?? false
        let startupRaw = defaults.string(forKey: keyPrefix + "startupMode") ?? modeRaw
        self.startupMode = ConnectionMode(rawValue: startupRaw) ?? .usb
        let sourceRaw = defaults.string(forKey: keyPrefix + "displaySource") ?? DisplaySourceMode.currentMain.rawValue
        self.displaySource = DisplaySourceMode(rawValue: sourceRaw) ?? .currentMain
        self.hasCompletedOnboarding = defaults.bool(forKey: keyPrefix + "hasCompletedOnboarding")
        self.adbDeviceSerial = defaults.string(
            forKey: keyPrefix + "adbDeviceSerial"
        ) ?? ""
        let displayCount = VirtualDisplayManager.clampedDisplayCount(
            defaults.object(forKey: keyPrefix + "virtualDisplayCount") as? Int ?? 1
        )
        self.virtualDisplayCount = displayCount
        self.streamedDisplayIndex = VirtualDisplayManager.clampedIndex(
            defaults.object(forKey: keyPrefix + "streamedDisplayIndex") as? Int ?? 0,
            count: displayCount
        ) ?? 0

        self.linuxTargetIP = defaults.string(forKey: keyPrefix + "linuxTargetIP") ?? ""
        self.linuxSSHUser = defaults.string(forKey: keyPrefix + "linuxSSHUser") ?? ""
        self.linuxTriggerStatus = defaults.string(forKey: keyPrefix + "linuxTriggerStatus") ?? ""

        print("Loaded settings: \(resolution) @ \(refreshRate)Hz, bitrate=\(bitrate), quality=\(quality)")
    }

    private func save(_ key: String, _ value: Any) {
        defaults.set(value, forKey: keyPrefix + key)
    }

    struct ResolutionGroup: Identifiable {
        let id = UUID()
        let name: String
        let ratio: String
        let resolutions: [String]
    }

    static let resolutionGroups: [ResolutionGroup] = [
        ResolutionGroup(name: "16:10", ratio: "Widescreen", resolutions: [
            "1280x800", "1440x900", "1680x1050", "1920x1200", "2560x1600"
        ]),
        ResolutionGroup(name: "16:9", ratio: "HD/4K", resolutions: [
            "1280x720", "1366x768", "1600x900", "1920x1080", "2560x1440", "3840x2160"
        ]),
        ResolutionGroup(name: "4:3", ratio: "Classic", resolutions: [
            "1024x768", "1280x960", "1600x1200"
        ]),
        ResolutionGroup(name: "3:2", ratio: "Surface/Pixel", resolutions: [
            "1920x1280", "2160x1440", "2736x1824"
        ]),
        ResolutionGroup(name: "5:3", ratio: "Tablet Wide", resolutions: [
            "2000x1200", "2560x1536", "2800x1680"
        ]),
        ResolutionGroup(name: "4:3", ratio: "iPad", resolutions: [
            "2048x1536", "2224x1668", "2388x1668", "2732x2048"
        ])
    ]

    static let commonResolutions = [
        "1920x1080", "1920x1200", "2560x1440", "2560x1600"
    ]

    static var allResolutions: [String] {
        resolutionGroups.flatMap { $0.resolutions }
    }

    var effectiveBitrate: Int {
        return gamingBoost ? 45 : bitrate
    }

    var effectiveQuality: String {
        return gamingBoost ? "ultralow" : quality
    }

    var effectiveRefreshRate: Int {
        return refreshRate
    }

    func toggleServer() {
        onToggleServer?()
    }

    func requestScreenRecordingPermission() {
        onRequestScreenRecordingPermission?()
    }

    func requestAccessibilityPermission() {
        onRequestAccessibilityPermission?()
    }

    func resetWirelessToken() -> Bool {
        onResetWirelessToken?() ?? false
    }

    func startLinuxClient() {
        onStartLinuxClient?()
    }

    /// Detect rebuilds / re-signs that can leave stale TCC grants. Uses a
    /// fingerprint of CFBundleVersion plus the executable's mtime and size so
    /// ad-hoc source builds that keep `0.0.0` still trip the hint.
    func evaluatePostUpdatePermissionHint() {
        let fingerprint = currentBinaryFingerprint()
        guard !fingerprint.isEmpty else {
            showPostUpdatePermissionHint = false
            return
        }

        let lastKey = keyPrefix + "lastKnownBinaryFingerprint"
        let dismissedKey = keyPrefix + "dismissedPostUpdatePermissionHintFingerprint"
        let pendingKey = keyPrefix + "pendingPostUpdatePermissionHintFingerprint"
        let lastFingerprint = defaults.string(forKey: lastKey) ?? ""
        let dismissedFor = defaults.string(forKey: dismissedKey) ?? ""

        if lastFingerprint.isEmpty {
            // First launch of this tracking code. If other Telemachus settings
            // already exist, this is an upgrade/re-sign into the fix — seed the
            // pending hint so the recovery banner appears on this update.
            let looksLikePriorInstall =
                defaults.object(forKey: keyPrefix + "hasCompletedOnboarding") != nil ||
                defaults.object(forKey: keyPrefix + "refreshRate") != nil ||
                defaults.object(forKey: keyPrefix + "port") != nil
            if looksLikePriorInstall {
                defaults.set(fingerprint, forKey: pendingKey)
                debugLog("Prior install detected without fingerprint history; seeding post-update permission hint")
            }
        } else if lastFingerprint != fingerprint {
            defaults.set(fingerprint, forKey: pendingKey)
            debugLog("App binary fingerprint changed; showing post-update permission hint")
        }

        defaults.set(fingerprint, forKey: lastKey)

        let pending = defaults.string(forKey: pendingKey) ?? ""
        showPostUpdatePermissionHint =
            pending == fingerprint && dismissedFor != fingerprint
    }

    func dismissPostUpdatePermissionHint() {
        let fingerprint = currentBinaryFingerprint()
        if !fingerprint.isEmpty {
            defaults.set(fingerprint, forKey: keyPrefix + "dismissedPostUpdatePermissionHintFingerprint")
            defaults.removeObject(forKey: keyPrefix + "pendingPostUpdatePermissionHintFingerprint")
        }
        showPostUpdatePermissionHint = false
    }

    /// Clear only once Screen Recording and Accessibility both look healthy,
    /// so a still-stale Accessibility grant does not lose the recovery guidance.
    /// Users who do not need Accessibility can dismiss manually.
    func clearPostUpdatePermissionHintIfResolved() {
        guard showPostUpdatePermissionHint else { return }
        if hasScreenRecordingPermission && hasAccessibilityPermission {
            dismissPostUpdatePermissionHint()
        }
    }

    /// Version alone is not enough: `scripts/package_mac.sh` defaults to
    /// `CFBundleVersion` `0.0.0` on every local rebuild, which still re-signs
    /// and can invalidate TCC.
    private func currentBinaryFingerprint() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        guard let executableURL = Bundle.main.executableURL else {
            return version
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: executableURL.path),
              let modified = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? NSNumber else {
            return version
        }
        return "\(version)|\(Int(modified.timeIntervalSince1970))|\(size.intValue)"
    }

    func resetToDefaults() {
        let keys = ["resolution", "refreshRate", "hiDPI", "bitrate", "quality",
                    "gamingBoost", "port", "rotation", "showAllResolutions",
                    "customWidth", "customHeight", "touchEnabled", "autoStartStreamingOnLaunch", "hideDockIcon", "startupMode",
                    "displaySource", "adbDeviceSerial", "virtualDisplayCount", "streamedDisplayIndex"]
        for key in keys {
            defaults.removeObject(forKey: keyPrefix + key)
        }

        resolution = "2000x1200"
        refreshRate = 60
        hiDPI = false
        bitrate = 35
        quality = "ultralow"  // Default: fastest encoding
        gamingBoost = false
        port = 54321
        rotation = 0
        showAllResolutions = false
        customWidth = 1920
        customHeight = 1200
        touchEnabled = true
        autoStartStreamingOnLaunch = true
        hideDockIcon = false
        startupMode = .usb
        displaySource = .currentMain
        adbDeviceSerial = ""
        virtualDisplayCount = 1
        streamedDisplayIndex = 0

        print("Settings reset to defaults")
    }

    var resolutionSize: (width: Int, height: Int) {
        let parts = resolution.split(separator: "x")
        let baseWidth = Int(parts[0]) ?? 1920
        let baseHeight = Int(parts[1]) ?? 1200
        if rotation == 90 || rotation == 270 {
            return (baseHeight, baseWidth)
        }
        return (baseWidth, baseHeight)
    }

    static func isValidCustomResolution(width: Int, height: Int) -> Bool {
        width >= 640 && width <= 7680 && height >= 480 && height <= 4320
    }

    func applyCustomResolution() {
        if DisplaySettings.isValidCustomResolution(width: customWidth, height: customHeight) {
            resolution = "\(customWidth)x\(customHeight)"
        }
    }
}

// MARK: - Window Controller

class SettingsWindowController: NSWindowController, NSWindowDelegate {
    convenience init(settings: DisplaySettings) {
        let window = ConstrainedWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: SettingsView.preferredHeight),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Telemachus"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(white: 0.075, alpha: 1)
                : NSColor(srgbRed: 0.935, green: 0.93, blue: 0.92, alpha: 1)
        }
        window.isMovableByWindowBackground = true
        window.center()
        window.contentView = NSHostingView(rootView: TelemachusRootView(settings: settings))
        window.isReleasedWhenClosed = false

        self.init(window: window)
        window.delegate = self
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let screen = window.screen ?? NSScreen.main else { return }

        var frame = window.frame
        let visibleFrame = screen.visibleFrame
        let minVisibleWidth: CGFloat = 100
        let minVisibleHeight: CGFloat = 50

        if frame.maxX < visibleFrame.minX + minVisibleWidth {
            frame.origin.x = visibleFrame.minX - frame.width + minVisibleWidth
        } else if frame.minX > visibleFrame.maxX - minVisibleWidth {
            frame.origin.x = visibleFrame.maxX - minVisibleWidth
        }

        if frame.maxY < visibleFrame.minY + minVisibleHeight {
            frame.origin.y = visibleFrame.minY - frame.height + minVisibleHeight
        } else if frame.minY > visibleFrame.maxY - minVisibleHeight {
            frame.origin.y = visibleFrame.maxY - minVisibleHeight
        }

        if window.frame != frame {
            window.setFrame(frame, display: true)
        }
    }
}

class ConstrainedWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        guard let screen = screen ?? self.screen ?? NSScreen.main else {
            return frameRect
        }

        var constrainedRect = frameRect
        let visibleFrame = screen.visibleFrame
        let minVisibleWidth: CGFloat = 100
        let minVisibleHeight: CGFloat = 50

        if constrainedRect.maxX < visibleFrame.minX + minVisibleWidth {
            constrainedRect.origin.x = visibleFrame.minX - constrainedRect.width + minVisibleWidth
        } else if constrainedRect.minX > visibleFrame.maxX - minVisibleWidth {
            constrainedRect.origin.x = visibleFrame.maxX - minVisibleWidth
        }

        if constrainedRect.maxY < visibleFrame.minY + minVisibleHeight {
            constrainedRect.origin.y = visibleFrame.minY - constrainedRect.height + minVisibleHeight
        } else if constrainedRect.minY > visibleFrame.maxY - minVisibleHeight {
            constrainedRect.origin.y = visibleFrame.maxY - minVisibleHeight
        }

        return constrainedRect
    }
}

// MARK: - Wireless Section

struct WirelessSection: View {
    @ObservedObject var settings: DisplaySettings
    let pairedDeviceStore: PairedDeviceStore
    @State private var qrImage: NSImage?
    @State private var pairedDevices: [PairedDevice] = []
    @State private var showResetConfirm = false
    /// Used to force the relative-time labels to recompute every tick even when
    /// the underlying lastConnected timestamp hasn't changed (e.g. while a
    /// device is disconnected and we still want "5 minutes ago" to count up).
    @State private var nowTick: Date = Date()
    /// Peers from `tailscale status --json`; empty when Tailscale is missing
    /// or stopped.
    @State private var tailscalePeers: [TailscalePeer] = []
    /// Whether the `tailscale` CLI is installed and its daemon is reachable.
    @State private var tailscaleAvailable = false
    /// Drives the transient "Copied" label on the copy button.
    @State private var copied = false
    /// Full authorized_keys line for this Mac's SSH key, shown in the Linux client setup hint.
    @State private var macAuthorizedKeysLine = ""
    /// Transient "Copied" state for the authorized_keys copy button.
    @State private var copiedAuthorizedKeys = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.trianglebadge.exclamationmark")
                    .foregroundColor(.orange)
                Text("Wireless is experimental and intended only for a trusted private LAN. Video, input, and the pairing token are not encrypted; the saved token is protected by macOS Keychain.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(8)
            .background(Color.orange.opacity(0.12))
            .cornerRadius(6)

            FrostedGroupBox(title: "Pair device", icon: "qrcode") {
                VStack(spacing: 8) {
                    if let qr = qrImage {
                        Image(nsImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 180, height: 180)
                            .padding(8)
                            .background(Color.white)
                            .cornerRadius(8)
                    } else {
                        Text(
                            settings.wirelessTokenError.map {
                                "Could not access the pairing token: \($0)"
                            } ?? "Connect this Mac to the tablet's trusted LAN to generate a QR code."
                        )
                            .font(.system(size: 11))
                            .foregroundColor(
                                settings.wirelessTokenError == nil ? .secondary : .red
                            )
                            .multilineTextAlignment(.center)
                    }
                    if qrImage != nil {
                        Text(settings.isRunning ? "Scan this code in the Android app’s Wireless tab." : "Start the server, then scan this code in the Android app.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if settings.isRunning, let address = settings.listeningAddress {
                        Text("\(address):\(String(settings.port))").monospacedDigit().textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            FrostedGroupBox(
                title: "Tailscale peers",
                icon: "network",
                content: {
                VStack(alignment: .leading, spacing: 8) {
                    if !tailscaleAvailable {
                        Text("Tailscale not installed or not running.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if tailscalePeers.isEmpty {
                        Text("No peers reported by Tailscale.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(tailscalePeers) { peer in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(peer.name)
                                            .font(.system(size: 12, weight: .medium))
                                        Text(peer.os.isEmpty
                                             ? peer.ip
                                             : "\(peer.ip) · \(peer.os)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text(peer.online ? "Online" : "Offline")
                                        .font(.callout.weight(.medium))
                                        .foregroundColor(peer.online ? .primary : .secondary)
                                }
                                .padding(6)
                                .background(.ultraThinMaterial)
                                .cornerRadius(6)
                            }
                        }
                    }

                    Button(action: copyPairingURL) {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "Copied" : "Copy pairing URL")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Copies a telemachus:// pairing URL over the Tailscale address when available, otherwise the LAN address.")
                }
            },
            trailing: {
                Button(action: refreshTailscale) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("Refresh Tailscale peers")
            })

            FrostedGroupBox(title: "Linux client", icon: "terminal", content: {
                VStack(alignment: .leading, spacing: 8) {
                    let onlinePeers = tailscalePeers.filter { $0.online }
                    if onlinePeers.isEmpty {
                        Text("No online Tailscale peers. Start Tailscale and refresh.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Picker("Peer", selection: $settings.linuxTargetIP) {
                            ForEach(onlinePeers) { peer in
                                Text("\(peer.name) (\(peer.ip))").tag(peer.ip)
                            }
                        }
                        .font(.system(size: 11))
                    }

                    TextField("SSH user on Linux", text: $settings.linuxSSHUser)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))

                    HStack(spacing: 8) {
                        Button(action: { settings.startLinuxClient() }) {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill")
                                Text("Start Linux client")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(settings.linuxTargetIP.isEmpty
                                  || settings.linuxSSHUser.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if !settings.linuxTriggerStatus.isEmpty {
                            Text(settings.linuxTriggerStatus)
                                .font(.system(size: 11))
                                .foregroundColor(settings.linuxTriggerStatus.lowercased().contains("fail") || settings.linuxTriggerStatus.lowercased().contains("error") ? .red : .secondary)
                                .lineLimit(2)
                        }
                    }

                    if !macAuthorizedKeysLine.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Install this Mac's public key on the Linux host (authorized_keys):")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.secondary)
                            TextField("", text: $macAuthorizedKeysLine)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 9, design: .monospaced))
                                .disabled(true)
                                .textSelection(.enabled)
                            Button(action: copyMacAuthorizedKeysLine) {
                                HStack(spacing: 4) {
                                    Image(systemName: copiedAuthorizedKeys ? "checkmark" : "doc.on.doc")
                                    Text(copiedAuthorizedKeys ? "Copied" : "Copy")
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(8)
                        .background(Color.orange.opacity(0.1))
                        .cornerRadius(6)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            })

            FrostedGroupBox(
                title: "Paired Devices (\(pairedDevices.count))",
                icon: "ipad.and.iphone",
                content: {
                if pairedDevices.isEmpty {
                    Text("No devices paired yet.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 6) {
                        ForEach(pairedDevices, id: \.name) { device in
                            let isLive = settings.currentWirelessDevice == device.name
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name).font(.system(size: 12, weight: .medium))
                                    Text(isLive ? "Connected" : relativeTimeString(from: device.lastConnected, to: nowTick))
                                        .font(.callout)
                                        .foregroundColor(isLive ? .primary : .secondary)
                                }
                                Spacer()
                                Button("Remove History") {
                                    pairedDeviceStore.forget(name: device.name)
                                    refreshPaired()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("Removes this name from local history. Reset the token below to revoke access.")
                            }
                            .padding(6)
                            .background(.ultraThinMaterial)
                            .cornerRadius(6)
                        }
                    }
                }
                Button("Reset Token (forget all)") {
                    showResetConfirm = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .foregroundColor(.red)
                .padding(.top, 6)
            },
            trailing: {
                Button(action: {
                    nowTick = Date()
                    refreshPaired()
                }) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .help("Refresh list and timestamps")
            })
        }
        .onAppear {
            refreshQR()
            refreshPaired()
            refreshTailscale()
            refreshMacAuthorizedKeysLine()
            nowTick = Date()
        }
        // One-parameter onChange(of:perform:) works on macOS 13+. The
        // two-parameter form requires macOS 14 and would block Ventura.
        // Deprecation is a compile-time warning only on Xcode 15+ SDKs.
        .onChange(of: settings.port) { _ in refreshQR() }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { now in
            nowTick = now
            refreshPaired()
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            refreshTailscale()
        }
        .alert("Reset Token?", isPresented: $showResetConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Reset", role: .destructive) {
                if settings.resetWirelessToken() {
                    pairedDeviceStore.clear()
                }
                refreshQR()
                refreshPaired()
            }
        } message: {
            Text("This will disconnect all paired devices. They will need to scan the new QR to connect again.")
        }
    }

    private func refreshQR() {
        let token: Data
        do {
            token = try WirelessAuth.loadOrCreate()
            settings.wirelessTokenError = nil
        } catch {
            settings.wirelessTokenError = error.localizedDescription
            qrImage = nil
            return
        }
        guard let host = LANAddressResolver.primaryIPv4() else {
            qrImage = nil
            return
        }
        let name = Host.current().localizedName ?? "Mac"
        let url = PairingURL.build(host: host, port: settings.port, token: token, name: name)
        qrImage = QRRenderer.render(url: url, size: 180)
    }

    private func refreshPaired() {
        pairedDevices = pairedDeviceStore.all()
    }

    /// Runs `tailscale status` off the main thread — it spawns a process, and
    /// this fires on appear plus every 10s. Results are applied on main.
    private func refreshTailscale() {
        DispatchQueue.global(qos: .utility).async {
            let available = TailscaleStatus.available()
            let peers = available ? TailscaleStatus.peers() : []
            DispatchQueue.main.async {
                tailscaleAvailable = available
                tailscalePeers = peers
            }
        }
    }

    /// Copies a pairing URL to the clipboard, preferring this Mac's Tailscale
    /// address and falling back to the LAN address when Tailscale is absent.
    private func copyPairingURL() {
        let token: Data
        do {
            token = try WirelessAuth.loadOrCreate()
            settings.wirelessTokenError = nil
        } catch {
            settings.wirelessTokenError = error.localizedDescription
            return
        }
        guard let host = TailscaleStatus.tailscaleIP() ?? LANAddressResolver.primaryIPv4() else {
            return
        }
        let name = Host.current().localizedName ?? "Mac"
        let url = PairingURL.build(host: host, port: settings.port, token: token, name: name)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
    }

    /// Ensures this Mac has an SSH key pair and loads its authorized_keys line.
    private func refreshMacAuthorizedKeysLine() {
        let launcher = LinuxClientLauncher()
        do {
            macAuthorizedKeysLine = try launcher.generateKey()
        } catch {
            macAuthorizedKeysLine = ""
            settings.linuxTriggerStatus = "Failed to prepare SSH key: \(error.localizedDescription)"
        }
    }

    private func copyMacAuthorizedKeysLine() {
        guard !macAuthorizedKeysLine.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(macAuthorizedKeysLine, forType: .string)
        copiedAuthorizedKeys = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedAuthorizedKeys = false }
    }

    private func relativeTimeString(from past: Date, to now: Date) -> String {
        let elapsed = max(0, now.timeIntervalSince(past))
        if elapsed < 30 { return "just now" }
        if elapsed < 60 { return "\(Int(elapsed)) seconds ago" }
        if elapsed < 3600 {
            let m = Int(elapsed / 60)
            return "\(m) minute\(m == 1 ? "" : "s") ago"
        }
        if elapsed < 86400 {
            let h = Int(elapsed / 3600)
            return "\(h) hour\(h == 1 ? "" : "s") ago"
        }
        let d = Int(elapsed / 86400)
        return "\(d) day\(d == 1 ? "" : "s") ago"
    }
}
