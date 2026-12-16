import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import Vision
import ZeusCore

@MainActor
extension DesktopCopilotExecutor {
    // MARK: - Post-Action Verification

    func verifyAfterStep(step: DesktopActionStep, localOnly: Bool, hasMore: Bool, token: UInt64) async throws -> String? {
        guard !localOnly, step.action.isMutating, let baseline = cachedObservation?.frame else {
            VoiceLatency.shared.mark(.verifyDone)
            return nil
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        guard var nextFrame = await capturePrimaryFrame() else {
            throw DesktopExecutorError.unsupported("No current screen. Paused.")
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        if nextFrame.jpegData == baseline.jpegData {
            await host.sleep(milliseconds: 120)
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            if let second = await capturePrimaryFrame() {
                nextFrame = second
            }
        }
        let changed = nextFrame.jpegData != baseline.jpegData
        let feedback = guardState.recordAfter(step: step, screenChanged: changed, hasMoreSteps: hasMore)
        freshFrameCache = nextFrame
        cachedObservation = (nextFrame, nil)
        VoiceLatency.shared.mark(.verifyDone)
        return feedback
    }

    static func patchMatches(old: FrameSnapshot, current: FrameSnapshot, step: DesktopActionStep) -> Bool {
        if old.jpegData == current.jpegData { return true }
        guard old.width == current.width, old.height == current.height else { return false }
        let oldImg: CGImage
        let curImg: CGImage
        if step.action.isClick, let nx = step.x, let ny = step.y {
            let patch = DesktopPatchCompare.clickPatchRect(
                normalizedX: nx, normalizedY: ny, imageWidth: old.width, imageHeight: old.height
            )
            let rect = CGRect(x: patch.x, y: patch.y, width: patch.width, height: patch.height)
            guard let a = old.cgImage.cropping(to: rect), let b = current.cgImage.cropping(to: rect) else {
                return false
            }
            oldImg = a
            curImg = b
        } else {
            oldImg = old.cgImage
            curImg = current.cgImage
        }
        let targetW = min(oldImg.width, 480)
        let targetH = max(1, Int((Double(oldImg.height) * Double(targetW) / Double(max(1, oldImg.width))).rounded()))
        guard let aBytes = rgbaBytes(of: oldImg, width: targetW, height: targetH),
              let bBytes = rgbaBytes(of: curImg, width: targetW, height: targetH) else {
            return false
        }
        return DesktopPatchCompare.matches(oldRGBA: aBytes, newRGBA: bBytes, width: targetW, height: targetH)
    }

    static func rgbaBytes(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ok = bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }
}
