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

    private(set) var isOpen = false
    private(set) var statusMessage: String?
    var mirrored = true

    private struct SessionBox: @unchecked Sendable {
        let session: AVCaptureSession
    }

    @ObservationIgnored private let captureQueue = DispatchQueue(label: "app.zeus.cameraPreview")
    @ObservationIgnored private var session: AVCaptureSession?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?
    @ObservationIgnored private var escapeMonitor: Any?
    @ObservationIgnored private var pausedFacePresence = false

    func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard !TopBarStyle.isSnapshot else { return }
        close()
        let auth = AVCaptureDevice.authorizationStatus(for: .video)
        switch auth {
        case .authorized:
            startSessionAndShowPanel()
        case .notDetermined:
            Task { @MainActor [weak self] in
                await PermissionPrompts.shared.run("camera") {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                }
                if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                    self?.startSessionAndShowPanel()
                } else {
                    self?.statusMessage = "Camera access is off for Zeus."
                    self?.showMessagePanel()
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

    func close() {
        isOpen = false
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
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
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            statusMessage = "No camera found on this Mac."
            showMessagePanel()
            return
        }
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
        created.contentView = NSHostingView(rootView: CameraPreviewView(controller: self, session: capture, message: nil))
        ZeusWindowSharing.apply(to: created, visibleInShare: false, surface: .zeusStandard)
        panel = created
        created.makeKeyAndOrderFront(nil)
        isOpen = true
        installEscapeMonitor()

        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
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
        created.contentView = NSHostingView(rootView: CameraPreviewView(controller: self, session: nil, message: statusMessage))
        ZeusWindowSharing.apply(to: created, visibleInShare: false, surface: .zeusStandard)
        panel = created
        created.makeKeyAndOrderFront(nil)
        isOpen = true
        installEscapeMonitor()
    }

    private func installEscapeMonitor() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = Self.installLocalEscape { [weak self] in self?.close() }
    }

    private nonisolated static func installLocalEscape(_ onEscape: @escaping @MainActor @Sendable () -> Void) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            Task { @MainActor in onEscape() }
            return nil
        }
    }

    private func makePanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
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
                CameraLayerView(session: session, mirrored: controller.mirrored)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                if session != nil {
                    Button {
                        controller.mirrored.toggle()
                    } label: {
                        Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(controller.mirrored ? Theme.accent : .white.opacity(0.8))
                            .padding(6)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(controller.mirrored ? "Disable mirror" : "Enable mirror")
                }
                Button {
                    controller.close()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.85))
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

private struct CameraLayerView: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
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
