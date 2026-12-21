import AppKit
import RitalAICore
import CoreGraphics
import Foundation
import ScreenCaptureKit
import Vision

public struct CapturedRegion: Sendable {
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
        let quartzRect = GeometryMath.cocoaGlobalRectToQuartz(cocoaRect, primaryScreenHeight: primaryScreenHeight)
        let cgImage = try await captureCGImage(quartzRect: quartzRect)
        let scaled = resizeIfNeeded(cgImage: cgImage, maxDimension: 1600)
        let nsImage = NSImage(cgImage: scaled, size: NSSize(width: scaled.width, height: scaled.height))
        let base64 = encodeJPEG(scaled, quality: 0.85) ?? ""
        let ocr = await extractText(from: scaled)

        return CapturedRegion(
            nsImage: nsImage,
            jpegBase64: base64,
            ocrText: ocr,
            cocoaRect: cocoaRect
        )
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
            let localRect = CGRect(
                x: max(0, quartzRect.origin.x - display.frame.origin.x),
                y: max(0, quartzRect.origin.y - display.frame.origin.y),
                width: max(1, quartzRect.width),
                height: max(1, quartzRect.height)
            )
            config.sourceRect = localRect
            config.width = Int(localRect.width * 2)
            config.height = Int(localRect.height * 2)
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
        guard CGPreflightScreenCaptureAccess() else { return [] }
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

    private static func resizeIfNeeded(cgImage: CGImage, maxDimension: Int) -> CGImage {
        let w = cgImage.width
        let h = cgImage.height
        let longest = max(w, h)
        guard longest > maxDimension, longest > 0 else { return cgImage }

        let scale = CGFloat(maxDimension) / CGFloat(longest)
        let newW = max(1, Int(CGFloat(w) * scale))
        let newH = max(1, Int(CGFloat(h) * scale))

        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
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
