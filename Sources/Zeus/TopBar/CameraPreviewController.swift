import AppKit
@preconcurrency import AVFoundation
import Observation
import SwiftUI
import ZeusCore

/// Opt-in live camera mirror preview.
///
/// Never requests camera permission at launch; asks macOS only after the user explicitly opens Camera preview.
/// Pauses `FacePresenceController` while open and tears down the session immediately on close or sleep.
@MainActor
@Observable
final class CameraPreviewController {
    static let shared = CameraPreviewController()
    static let settingID = "camera.preview"

    struct CameraOption: Equatable, Identifiable, Sendable {
        var id: String
        var name: String
    }

    private(set) var isOpen = false
    private(set) var statusMessage: String?
    private(set) var sessionRunningGeneration = 0
    private(set) var availableCameras: [CameraOption] = []
    private(set) var selectedCameraID: String?
    var mirrored = true

    private struct SessionBox: @unchecked Sendable {
        let session: AVCaptureSession
    }

    @ObservationIgnored private let captureQueue = DispatchQueue(label: "app.zeus.cameraPreview")
    @ObservationIgnored private var session: AVCaptureSession?
    @ObservationIgnored private var panel: BorderlessKeyPanel?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?
    @ObservationIgnored private var runningObserver: NSObjectProtocol?
    @ObservationIgnored private var escapeMonitor: Any?
    @ObservationIgnored private var permissionTask: Task<Void, Never>?
    @ObservationIgnored private var openGeneration = 0
    @ObservationIgnored private var pausedFacePresence = false

    func refreshCameras() {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified)
        availableCameras = discovery.devices.map { CameraOption(id: $0.uniqueID, name: $0.localizedName) }
        if selectedCameraID == nil || !availableCameras.contains(where: { $0.id == selectedCameraID }) {
            selectedCameraID = AVCaptureDevice.default(for: .video)?.uniqueID ?? availableCameras.first?.id
        }
    }

    func selectCamera(id: String) {
        guard selectedCameraID != id else { return }
        selectedCameraID = id
        if isOpen {
            open()
        }
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            close()
            return
        }
        if SettingsStore.shared.bool(Self.settingID) {
            if !isOpen { open() }
        } else if isOpen || permissionTask != nil {
            close()
        }
    }

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard !TopBarStyle.isSnapshot else { return }
        close(clearSetting: false)
        let generation = openGeneration
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        switch auth {
        case .authorized:
            startSessionAndShowPanel()
        case .notDetermined:
            permissionTask = Task { @MainActor [weak self] in
                await PermissionPrompts.shared.run("camera") {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                }
                guard let self, !Task.isCancelled, self.openGeneration == generation else { return }
                self.permissionTask = nil
                if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                    self.startSessionAndShowPanel()
                } else {
                    self.statusMessage = "Camera access is off for Zeus."
                    self.showMessagePanel()
                }
            }
        case .denied, .restricted:
            statusMessage = "Camera access is off. Allow Zeus in System Settings > Privacy & Security > Camera."
            showMessagePanel()
        @unknown default:
            statusMessage = "Camera unavailable."
            showMessagePanel()
        }
    }

    func close(clearSetting: Bool = true) {
        openGeneration &+= 1
        permissionTask?.cancel()
        permissionTask = nil
        isOpen = false
        if clearSetting, SettingsStore.shared.bool(Self.settingID) {
            SettingsStore.shared.set(Self.settingID, "false")
        }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        if let runningObserver { NotificationCenter.default.removeObserver(runningObserver) }
        runningObserver = nil
        if let active = session {
            session = nil
            let box = SessionBox(session: active)
            captureQueue.async { box.session.stopRunning() }
        }
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        if pausedFacePresence {
            pausedFacePresence = false
            FacePresenceController.shared.setZeusCapture(owner: "camera-preview", active: false)
        }
    }

    private func startSessionAndShowPanel() {
        refreshCameras()
        let selectedDevice = selectedCameraID.flatMap { AVCaptureDevice(uniqueID: $0) }
        guard let device = selectedDevice ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            statusMessage = "No camera found on this Mac."
            showMessagePanel()
            return
        }
        selectedCameraID = device.uniqueID
        let capture = AVCaptureSession()
        capture.sessionPreset = .medium
        guard capture.canAddInput(input) else {
            statusMessage = "Camera input could not start."
            showMessagePanel()
            return
        }
        capture.addInput(input)
        pausedFacePresence = true
        FacePresenceController.shared.setZeusCapture(owner: "camera-preview", active: true)
        session = capture
        statusMessage = nil

        let size = NSSize(width: 320, height: 220)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 84) }
            ?? NSPoint(x: 320, y: 420)
        let created = makePanel(frame: NSRect(origin: origin, size: size))
        created.contentView = FirstMouseHostingView(rootView: CameraPreviewView(controller: self, session: capture, message: nil))
        ZeusWindowSharing.apply(to: created, visibleInShare: false, surface: .zeusStandard)
        panel = created
        NSApp.activate(ignoringOtherApps: true)
        created.makeKeyAndOrderFront(nil)
        isOpen = true
        installEscapeMonitor(for: created)

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        runningObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.didStartRunningNotification,
            object: capture,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sessionRunningGeneration &+= 1
            }
        }
        let box = SessionBox(session: capture)
        captureQueue.async { box.session.startRunning() }
    }

    private func showMessagePanel() {
        let size = NSSize(width: 320, height: 130)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 84) }
            ?? NSPoint(x: 320, y: 420)
        let created = makePanel(frame: NSRect(origin: origin, size: size))
        created.contentView = FirstMouseHostingView(rootView: CameraPreviewView(controller: self, session: nil, message: statusMessage))
        ZeusWindowSharing.apply(to: created, visibleInShare: false, surface: .zeusStandard)
        panel = created
        NSApp.activate(ignoringOtherApps: true)
        created.makeKeyAndOrderFront(nil)
        isOpen = true
        installEscapeMonitor(for: created)
    }

    private func installEscapeMonitor(for target: BorderlessKeyPanel) {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        let targetWindowNumber = target.windowNumber
        escapeMonitor = Self.installLocalEscape(targetWindowNumber: targetWindowNumber) { [weak self] in self?.close() }
    }

    private nonisolated static func installLocalEscape(
        targetWindowNumber: Int,
        _ onEscape: @escaping @MainActor @Sendable () -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, targetWindowNumber > 0, event.windowNumber == targetWindowNumber else { return event }
            Task { @MainActor in onEscape() }
            return nil
        }
    }

    private func makePanel(frame: NSRect) -> BorderlessKeyPanel {
        let panel = BorderlessKeyPanel(
            contentRect: frame,
            nonActivating: true,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 1)
        )
        panel.onCancel = { [weak self] in self?.close() }
        return panel
    }
}

private struct CameraPreviewView: View {
    let controller: CameraPreviewController
    let session: AVCaptureSession?
    let message: String?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let session {
                CameraLayerView(
                    session: session,
                    mirrored: controller.mirrored,
                    runningGeneration: controller.sessionRunningGeneration
                )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .allowsHitTesting(false)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.cloudSecondary)
                    Text(message ?? "Camera unavailable.")
                        .font(TopBarStyle.label(11.5))
                        .foregroundStyle(Theme.cloudSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 6) {
                if session != nil && controller.availableCameras.count > 1 {
                    Menu {
                        ForEach(controller.availableCameras) { cam in
                            Button {
                                controller.selectCamera(id: cam.id)
                            } label: {
                                if cam.id == controller.selectedCameraID {
                                    Label(cam.name, systemImage: "checkmark")
                                } else {
                                    Text(cam.name)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.6)))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Switch camera")
                }
                if session != nil {
                    Button {
                        controller.mirrored.toggle()
                    } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(controller.mirrored ? Theme.accent : .white.opacity(0.85))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.6)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(controller.mirrored ? "Disable mirror" : "Enable mirror")
                }
                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.black.opacity(0.5)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close camera preview")
            }
            .padding(10)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}

private final class CameraPreviewPassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct CameraLayerView: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool
    let runningGeneration: Int

    func makeNSView(context: Context) -> NSView {
        let view = CameraPreviewPassThroughView()
        view.wantsLayer = true
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        applyMirroring(to: preview)
        view.layer = preview
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.layer?.frame = nsView.bounds
        if let preview = nsView.layer as? AVCaptureVideoPreviewLayer {
            applyMirroring(to: preview)
        }
    }

    private func applyMirroring(to preview: AVCaptureVideoPreviewLayer) {
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = mirrored
        }
    }
}
