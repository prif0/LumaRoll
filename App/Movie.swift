import AVFoundation
import CoreImage
import Foundation

struct MovieInfo {
    let size: CGSize
    let seconds: Double

    static func read(_ url: URL) async throws -> MovieInfo {
        let asset = AVURLAsset(url: url)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else { throw StudioError.badMovie }
        let duration = try await asset.load(.duration)
        let (natural, transform) = try await video.load(.naturalSize, .preferredTransform)
        let size = CGRect(origin: .zero, size: natural).applying(transform).standardized.size
        guard size.width > 0, size.height > 0, duration.seconds.isFinite, duration.seconds > 0 else {
            throw StudioError.badMovie
        }
        return MovieInfo(size: size, seconds: duration.seconds)
    }

    static func frame(_ url: URL, at second: Double, maxSide: Int) async throws -> CIImage {
        let reader = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        reader.appliesPreferredTrackTransform = true
        reader.maximumSize = CGSize(width: maxSide, height: maxSide)
        reader.requestedTimeToleranceBefore = CMTime(seconds: 0.08, preferredTimescale: 600)
        reader.requestedTimeToleranceAfter = CMTime(seconds: 0.08, preferredTimescale: 600)
        let (cg, _) = try await reader.image(at: CMTime(seconds: max(0, second), preferredTimescale: 600))
        return CIImage(cgImage: cg)
    }
}

private final class MovieInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    var requiredSourceTrackIDs: [NSValue]? { [NSNumber(value: sourceID)] }
    let sourceID: CMPersistentTrackID
    let transform: CGAffineTransform
    let plan: RenderPlan

    init(track: CMPersistentTrackID, duration: CMTime, transform: CGAffineTransform, plan: RenderPlan) {
        sourceID = track
        timeRange = CMTimeRange(start: .zero, duration: duration)
        self.transform = transform
        self.plan = plan
    }
}

// Both preview playback and final files use this compositor. Keep one render in flight to bound memory.
final class MovieCompositor: NSObject, AVVideoCompositing {
    private let queue = DispatchQueue(label: "app.prif0.lumaroll.compositor", qos: .userInitiated)
    private let lock = NSLock()
    private var epoch = 0
    private var generation: Int { lock.withLock { epoch } }

    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA],
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        let token = generation
        queue.async { [self] in
            autoreleasepool {
                guard token == generation else { request.finishCancelledRequest(); return }
                guard let step = request.videoCompositionInstruction as? MovieInstruction,
                      let input = request.sourceFrame(byTrackID: step.sourceID),
                      let output = request.renderContext.newPixelBuffer() else {
                    request.finish(with: StudioError.badMovie)
                    return
                }
                // QuickTime transforms use the top left, Core Image uses the bottom left.
                let invert = CGAffineTransform(scaleX: 1, y: -1)
                let tr = invert.concatenating(step.transform).concatenating(invert)
                let frame = CIImage(cvPixelBuffer: input).transformed(by: tr).atOrigin()
                let final = step.plan.render(frame, time: request.compositionTime.seconds)
                let target = CGSize(width: CVPixelBufferGetWidth(output), height: CVPixelBufferGetHeight(output))
                let image = final.extent.size == target ? final : final.sized(target)
                Images.context.render(image, to: output, bounds: image.extent, colorSpace: ColorLab.space)
                request.finish(withComposedVideoFrame: output)
            }
        }
    }
    func cancelAllPendingVideoCompositionRequests() { lock.withLock { epoch += 1 } }
}

struct Movie {
    let asset: AVMutableComposition
    let composition: AVMutableVideoComposition
    let duration: CMTime

    static func build(url: URL, project: Project, companions: [UUID: CIImage] = [:],
                      preview: Bool = false) async throws -> Movie {
        let source = AVURLAsset(url: url)
        guard let track = try await source.loadTracks(withMediaType: .video).first else { throw StudioError.badMovie }
        let (size, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let original = try await source.load(.duration)
        let motion = project.edit.motion
        let start = CMTimeMultiplyByFloat64(original, multiplier: motion.start)
        let end = CMTimeMultiplyByFloat64(original, multiplier: motion.end)
        let range = CMTimeRange(start: start, end: end)
        let duration = CMTimeMultiplyByFloat64(range.duration, multiplier: 1 / motion.speed)
        guard start >= .zero, end <= original, duration.seconds.isFinite, duration > .zero
        else { throw StudioError.badMovie }
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid) else { throw StudioError.badMovie }
        try video.insertTimeRange(range, of: track, at: .zero)
        if !motion.muted, let inputAudio = try await source.loadTracks(withMediaType: .audio).first {
            guard let audio = composition.addMutableTrack(withMediaType: .audio,
                    preferredTrackID: kCMPersistentTrackID_Invalid) else { throw StudioError.badMovie }
            let audioRange = try await inputAudio.load(.timeRange)
            let overlap = CMTimeRangeGetIntersection(range, otherRange: audioRange)
            if overlap.isValid && !overlap.isEmpty {
                try audio.insertTimeRange(overlap, of: inputAudio, at: CMTimeSubtract(overlap.start, start))
            }
        }
        if motion.speed != 1 {
            composition.scaleTimeRange(CMTimeRange(start: .zero, duration: range.duration), toDuration: duration)
        }
        let oriented = CGRect(origin: .zero, size: size).applying(transform).standardized.size
        // Apply the preview limit before allocating overlays and filters. Final export
        // still draws at the original crop dimensions, up to the 4K video cap.
        let crop = project.edit.crop.outputSize(for: oriented)
        let s = preview ? min(1, 1440 / max(crop.width, crop.height)) : 1
        let working = CGSize(width: oriented.width * s, height: oriented.height * s)
        let plan = RenderPlan(edit: project.edit, input: working, date: project.created, movie: true,
                              companions: companions, meter: project.meter)
        let renderSpec = AVMutableVideoComposition()
        renderSpec.customVideoCompositorClass = MovieCompositor.self
        renderSpec.instructions = [MovieInstruction(track: video.trackID, duration: duration,
                                                     transform: transform, plan: plan)]
        renderSpec.renderSize = plan.size
        let nativeRate = rate.isFinite && rate > 0 ? min(60, max(1, Int(rate.rounded()))) : 30
        let fps = motion.fps == 0 ? nativeRate : motion.fps
        renderSpec.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
        return Movie(asset: composition, composition: renderSpec, duration: duration)
    }

    func playerItem() -> AVPlayerItem {
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = composition
        item.audioTimePitchAlgorithm = .timeDomain
        return item
    }

    func write(to url: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mp4) else { throw StudioError.badMovie }
        session.videoComposition = composition
        session.audioTimePitchAlgorithm = .timeDomain
        session.shouldOptimizeForNetworkUse = true
        if #available(iOS 18.0, *) {
            try await session.export(to: url, as: .mp4)
            return
        }
        session.outputURL = url
        session.outputFileType = .mp4
        let cancellation = LegacyCancellation(session: session)
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            await session.export()
            if session.status == .cancelled { throw CancellationError() }
            guard session.status == .completed else { throw session.error ?? StudioError.output }
        } onCancel: {
            cancellation.cancel()
        }
    }
}

// On iOS 17 the cancellation handler may run on any executor. Only expose AVFoundation's
// asynchronous cancellation entry point across that boundary, never session configuration.
private struct LegacyCancellation: @unchecked Sendable {
    let session: AVAssetExportSession
    func cancel() { session.cancelExport() }
}
