@preconcurrency import AVFoundation
import VideoToolbox

final class FramePipeline: NSObject, @unchecked Sendable {
    static let delay = CMTime(seconds: 0.4, preferredTimescale: 600)

    let displayLayer = AVSampleBufferDisplayLayer()
    let videoQueue = DispatchQueue(label: "mirror.video", qos: .userInteractive)
    let audioQueue = DispatchQueue(label: "mirror.audio", qos: .userInteractive)
    var onSize: (@Sendable (CGSize) -> Void)?

    private let videoRenderer: AVSampleBufferVideoRenderer
    private let audioRenderer = AVSampleBufferAudioRenderer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private var transfer: VTPixelTransferSession?
    private var pool: CVPixelBufferPool?
    private var poolKey: (width: Int, height: Int, format: OSType)?
    private var formatDescription: CMVideoFormatDescription?
    private var started = false

    @MainActor
    override init() {
        videoRenderer = displayLayer.sampleBufferRenderer
        super.init()
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = .black
        synchronizer.addRenderer(displayLayer)
        synchronizer.addRenderer(audioRenderer)
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer)
    }

    func reset() {
        videoQueue.async { [self] in
            synchronizer.rate = 0
            videoRenderer.flush(removingDisplayedImage: false, completionHandler: nil)
            audioRenderer.flush()
            started = false
        }
    }

    private func startIfNeeded(at time: CMTime) {
        guard !started, time.isValid else { return }
        started = true
        synchronizer.setRate(1, time: time - Self.delay)
    }

    private func copyVideo(_ sample: CMSampleBuffer) -> CMSampleBuffer? {
        guard let source = sample.imageBuffer, let transfer else { return nil }
        let width = CVPixelBufferGetWidth(source)
        let height = CVPixelBufferGetHeight(source)
        let format = CVPixelBufferGetPixelFormatType(source)

        if poolKey?.width != width || poolKey?.height != height || poolKey?.format != format {
            pool = Self.makePool(width: width, height: height, format: format)
            poolKey = (width, height, format)
            formatDescription = nil
            onSize?(CGSize(width: width, height: height))
        }

        var target: CVPixelBuffer?
        guard let pool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &target) == noErr, let target,
              VTPixelTransferSessionTransferImage(transfer, from: source, to: target) == noErr
        else { return nil }

        if formatDescription == nil {
            CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: nil, imageBuffer: target, formatDescriptionOut: &formatDescription
            )
        }
        guard let formatDescription else { return nil }
        let timing = CMSampleTimingInfo(
            duration: sample.duration, presentationTimeStamp: sample.presentationTimeStamp, decodeTimeStamp: .invalid
        )
        return try? CMSampleBuffer(imageBuffer: target, formatDescription: formatDescription, sampleTiming: timing)
    }

    private static func makePool(width: Int, height: Int, format: OSType) -> CVPixelBufferPool? {
        let frames = Int((delay.seconds * 60).rounded(.up)) + 8
        let poolAttributes = [kCVPixelBufferPoolMinimumBufferCountKey: frames] as CFDictionary
        let bufferAttributes = [
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferPixelFormatTypeKey: format,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ] as CFDictionary
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, poolAttributes, bufferAttributes, &pool)
        return pool
    }
}

extension FramePipeline: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        if output is AVCaptureVideoDataOutput {
            guard let copy = copyVideo(sample) else { return }
            startIfNeeded(at: copy.presentationTimeStamp)
            let renderer = videoRenderer
            if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
                renderer.flush(removingDisplayedImage: false, completionHandler: nil)
            }
            renderer.enqueue(copy)
        } else {
            guard synchronizer.rate > 0 else { return }
            if audioRenderer.status == .failed { audioRenderer.flush() }
            audioRenderer.enqueue(sample)
        }
    }
}
