@preconcurrency import AVFoundation
import CoreMediaIO
import Observation

@MainActor
@Observable
final class MirrorCapture {
    static let fallbackSize = CGSize(width: 1260, height: 2736)

    let session = AVCaptureSession()
    let pipeline = FramePipeline()
    private(set) var deviceName: String?
    private(set) var screenSize = fallbackSize

    @ObservationIgnored private let videoOutput = AVCaptureVideoDataOutput()
    @ObservationIgnored private let audioOutput = AVCaptureAudioDataOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "mirror.capture")
    @ObservationIgnored private var device: AVCaptureDevice?
    @ObservationIgnored private let activity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled],
        reason: "Mirroring a connected iPhone"
    )

    init() {
        Self.allowScreenCaptureDevices()
        videoOutput.alwaysDiscardsLateVideoFrames = false
        videoOutput.setSampleBufferDelegate(pipeline, queue: pipeline.videoQueue)
        audioOutput.setSampleBufferDelegate(pipeline, queue: pipeline.audioQueue)
        pipeline.onSize = { [weak self] size in
            Task { @MainActor in self?.screenSize = size }
        }
    }

    func start() async {
        _ = await AVCaptureDevice.requestAccess(for: .video)
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        attach()

        let center = NotificationCenter.default
        Task {
            for await _ in center.notifications(named: AVCaptureDevice.wasConnectedNotification) {
                attach()
            }
        }
        Task {
            for await _ in center.notifications(named: AVCaptureDevice.wasDisconnectedNotification) {
                if let device, !device.isConnected { detach() }
            }
        }
    }

    private func attach() {
        guard device == nil, let found = Self.findPhone() else { return }
        guard let input = try? AVCaptureDeviceInput(device: found) else { return }

        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        if session.canAddInput(input) { session.addInput(input) }
        if session.outputs.isEmpty {
            if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
            if session.canAddOutput(audioOutput) { session.addOutput(audioOutput) }
        }
        if let format = Self.preferredPixelFormat(in: videoOutput.availableVideoPixelFormatTypes) {
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: format]
        }
        session.commitConfiguration()

        device = found
        deviceName = found.localizedName
        pipeline.reset()

        let session = session
        queue.async { if !session.isRunning { session.startRunning() } }
    }

    private func detach() {
        device = nil
        deviceName = nil
        session.beginConfiguration()
        session.inputs.forEach(session.removeInput)
        session.commitConfiguration()
        let session = session
        queue.async { session.stopRunning() }
        Task { try? await Task.sleep(for: .seconds(1)); attach() }
    }

    private static func preferredPixelFormat(in available: [OSType]) -> OSType? {
        [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            .first(where: available.contains)
    }

    private static func findPhone() -> AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: nil, position: .unspecified)
            .devices
            .first { $0.hasMediaType(.muxed) }
    }

    private static func allowScreenCaptureDevices() {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var allow: UInt32 = 1
        CMIOObjectSetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &allow
        )
    }
}
