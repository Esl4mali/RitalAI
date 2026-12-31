import AppKit
import Carbon
import CoreGraphics
import Foundation
import RitalAICore
import ScreenCaptureKit
import Vision

public struct CapturedRegion: @unchecked Sendable {
    public let nsImage: NSImage
    public let jpegBase64: String
    public let ocrText: String
    public let cocoaRect: CGRect
}

public struct OCRTextBlock: Sendable {
    public let text: String
    public let cocoaRect: CGRect
}

public enum ScreenCaptureService {
    public static func capture(cocoaRect: CGRect, primaryScreenHeight: CGFloat) async throws -> CapturedRegion {
        guard !IsSecureEventInputEnabled() else {
            throw NSError(domain: "RitalAI.Capture", code: -4, userInfo: [NSLocalizedDescriptionKey: "Screen capture is disabled while secure input is active."])
        }
        let quartzRect = GeometryMath.cocoaGlobalRectToQuartz(cocoaRect, primaryScreenHeight: primaryScreenHeight)
        let cgImage = try await captureCGImage(quartzRect: quartzRect)
        let scaled = resizeIfNeeded(cgImage: cgImage, maxDimension: 1600)
        let ocr = await extractText(from: scaled)
        return region(from: scaled, ocrText: ocr, cocoaRect: cocoaRect)
    }

    /// A picture ready to be sent to a model.
    static func region(from image: CGImage, ocrText: String, cocoaRect: CGRect) -> CapturedRegion {
        let scaled = resizeIfNeeded(cgImage: image, maxDimension: 1600)
        return CapturedRegion(
            nsImage: NSImage(cgImage: scaled, size: NSSize(width: scaled.width, height: scaled.height)),
            jpegBase64: encodeJPEG(scaled, quality: 0.85) ?? "",
            ocrText: ocrText,
            cocoaRect: cocoaRect
        )
    }

    private static func backingScaleFactor(for displayID: CGDirectDisplayID) -> CGFloat {
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
               CGDirectDisplayID(num.uint32Value) == displayID {
                return max(1.0, screen.backingScaleFactor)
            }
        }
        return max(1.0, NSScreen.main?.backingScaleFactor ?? 2.0)
    }

    private static func captureCGImage(quartzRect: CGRect) async throws -> CGImage {
        if #available(macOS 15.2, *) {
            return try await withCheckedThrowingContinuation { continuation in
                SCScreenshotManager.captureImage(in: quartzRect) { image, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let image {
                        continuation.resume(returning: image)
                    } else {
                        continuation.resume(throwing: NSError(domain: "RitalAI.Capture", code: -1, userInfo: [NSLocalizedDescriptionKey: "No image captured."]))
                    }
                }
            }
        } else {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.frame.intersects(quartzRect) }) ?? content.displays.first else {
                throw NSError(domain: "RitalAI.Capture", code: -2, userInfo: [NSLocalizedDescriptionKey: "No display found."])
            }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()

            let displayBounds = CGRect(origin: .zero, size: display.frame.size)
            let rawLocal = CGRect(
                x: quartzRect.origin.x - display.frame.origin.x,
                y: quartzRect.origin.y - display.frame.origin.y,
                width: max(1, quartzRect.width),
                height: max(1, quartzRect.height)
            )
            let intersected = rawLocal.intersection(displayBounds)
            let localRect: CGRect
            if intersected.isNull || intersected.width < 1 || intersected.height < 1 {
                let clampedX = min(max(0, rawLocal.origin.x), max(0, displayBounds.width - 1))
                let clampedY = min(max(0, rawLocal.origin.y), max(0, displayBounds.height - 1))
                localRect = CGRect(x: clampedX, y: clampedY, width: 1, height: 1)
            } else {
                localRect = intersected
            }

            let scale = backingScaleFactor(for: display.displayID)
            config.sourceRect = localRect
            config.width = max(1, Int((localRect.width * scale).rounded()))
            config.height = max(1, Int((localRect.height * scale).rounded()))
            config.showsCursor = false

            return try await withCheckedThrowingContinuation { continuation in
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let image {
                        continuation.resume(returning: image)
                    } else {
                        continuation.resume(throwing: NSError(domain: "RitalAI.Capture", code: -3, userInfo: [NSLocalizedDescriptionKey: "No image captured."]))
                    }
                }
            }
        }
    }

    public static func recognizeBlocks(in cocoaRect: CGRect, primaryScreenHeight: CGFloat) async -> [OCRTextBlock] {
        guard CGPreflightScreenCaptureAccess(), !IsSecureEventInputEnabled() else { return [] }
        let quartzRect = GeometryMath.cocoaGlobalRectToQuartz(cocoaRect, primaryScreenHeight: primaryScreenHeight)
        guard let cgImage = try? await captureCGImage(quartzRect: quartzRect) else { return [] }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .fast
                request.recognitionLanguages = ["ar-SA", "en-US"]
                request.usesLanguageCorrection = false

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    let blocks: [OCRTextBlock] = observations.compactMap { obs in
                        guard let text = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                              !text.isEmpty else {
                            return nil
                        }
                        let box = obs.boundingBox
                        let blockRect = CGRect(
                            x: cocoaRect.minX + box.minX * cocoaRect.width,
                            y: cocoaRect.minY + box.minY * cocoaRect.height,
                            width: max(10, box.width * cocoaRect.width),
                            height: max(10, box.height * cocoaRect.height)
                        )
                        return OCRTextBlock(text: text, cocoaRect: blockRect)
                    }
                    continuation.resume(returning: blocks)
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    public static func extractText(from cgImage: CGImage) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["ar-SA", "en-US"]
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    let text = observations
                        .compactMap { $0.topCandidates(1).first?.string }
                        .joined(separator: "\n")
                    continuation.resume(returning: text)
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    /// Resizes oversized captures and normalizes HDR / wide-gamut images to 8-bit sRGB.
    private static func resizeIfNeeded(cgImage: CGImage, maxDimension: Int) -> CGImage {
        let w = cgImage.width
        let h = cgImage.height
        let longest = max(w, h)
        let isSRGB8Bit = cgImage.bitsPerComponent <= 8 && cgImage.colorSpace?.name == CGColorSpace.sRGB
        if longest <= maxDimension && isSRGB8Bit {
            return cgImage
        }

        let scale = (longest > maxDimension && longest > 0) ? (CGFloat(maxDimension) / CGFloat(longest)) : 1.0
        let newW = max(1, Int(CGFloat(w) * scale))
        let newH = max(1, Int(CGFloat(h) * scale))

        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return cgImage
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? cgImage
    }

    private static func encodeJPEG(_ cgImage: CGImage, quality: CGFloat) -> String? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            return nil
        }
        return data.base64EncodedString()
    }
}
