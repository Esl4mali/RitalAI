import CoreGraphics
import Foundation

public enum GeometryMath {
    /// Converts a point in global Cocoa coordinates (bottom-left origin of primary screen)
    /// into Quartz/CoreGraphics coordinates (top-left origin of primary screen).
    public static func cocoaPointToQuartz(_ point: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    /// Returns true when `point` is near the left or right dock edge of `screenVisibleFrame`.
    public static func isPointInEdgeDockZone(
        _ point: CGPoint,
        screenVisibleFrame: CGRect,
        edgeMargin: CGFloat = 72
    ) -> Bool {
        point.x <= screenVisibleFrame.minX + edgeMargin || point.x >= screenVisibleFrame.maxX - edgeMargin
    }

    /// Converts a rect in Quartz/CoreGraphics coordinates (top-left origin of primary screen)
    /// into global Cocoa coordinates (bottom-left origin of primary screen).
    public static func quartzRectToCocoa(_ quartzRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: quartzRect.origin.x,
            y: primaryScreenHeight - quartzRect.maxY,
            width: quartzRect.width,
            height: quartzRect.height
        )
    }

    /// Computes an accurate dynamic result text box height sized between 1 and `maxLines` (default 7).
    /// Text beyond `maxLines` scrolls smoothly inside the capped height.
    public static func estimatedResultBoxHeight(
        text: String,
        containerWidth: CGFloat,
        maxLines: Int = 7
    ) -> CGFloat {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 58.0 }

        let containsArabic = trimmed.unicodeScalars.contains { scalar in
            (0x0600...0x06FF).contains(scalar.value)
                || (0x0750...0x077F).contains(scalar.value)
                || (0x08A0...0x08FF).contains(scalar.value)
        }
        let avgCharWidth: CGFloat = containsArabic ? 8.1 : 7.5
        let usableWidth = max(120.0, containerWidth - 36.0)
        let charsPerLine = max(14.0, Double(usableWidth / avgCharWidth))

        let paragraphs = trimmed.components(separatedBy: .newlines)
        var totalLines = 0
        for para in paragraphs {
            let count = para.trimmingCharacters(in: .whitespaces).count
            totalLines += max(1, Int(ceil(Double(max(1, count)) / charsPerLine)))
        }
        let clampedLines = min(max(1, maxLines), max(1, totalLines))
        return max(58.0, CGFloat(clampedLines) * 25.0 + 22.0)
    }

    /// Converts a rect in global Cocoa coordinates (bottom-left origin of primary screen)
    /// into Quartz/CoreGraphics coordinates (top-left origin of primary screen) for ScreenCaptureKit.
    public static func cocoaGlobalRectToQuartz(_ cocoaRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.origin.x,
            y: primaryScreenHeight - cocoaRect.maxY,
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }

    /// Clamps a floating panel origin so the entire panel stays within `visibleFrame` with `margin`.
    public static func clampPanelOrigin(
        preferred: CGPoint,
        panelSize: CGSize,
        visibleFrame: CGRect,
        margin: CGFloat = 12
    ) -> CGPoint {
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - panelSize.width - margin)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - panelSize.height - margin)

        return CGPoint(
            x: min(max(preferred.x, minX), maxX),
            y: min(max(preferred.y, minY), maxY)
        )
    }

    /// Anchors the Quick Panel cleanly near the mouse cursor (below-right of cursor, flipped/clamped if near edges).
    public static func anchorPanelNearCursor(
        cursor: CGPoint,
        panelSize: CGSize,
        visibleFrame: CGRect,
        offset: CGFloat = 16
    ) -> CGPoint {
        var preferredX = cursor.x + offset
        if preferredX + panelSize.width > visibleFrame.maxX - 12 {
            preferredX = cursor.x - panelSize.width - offset
        }
        var preferredY = cursor.y - panelSize.height - offset
        if preferredY < visibleFrame.minY + 12 {
            preferredY = cursor.y + offset
        }
        return clampPanelOrigin(
            preferred: CGPoint(x: preferredX, y: preferredY),
            panelSize: panelSize,
            visibleFrame: visibleFrame
        )
    }

    /// Determines which screen edge the bubble should snap to based on horizontal midpoint.
    public static func snapBubbleEdge(bubbleMidX: CGFloat, screenVisibleFrame: CGRect) -> BubbleEdge {
        bubbleMidX < screenVisibleFrame.midX ? .left : .right
    }

    /// Computes a padded bounding box for a freehand path, clamped inside `bounds`.
    public static func boundingBox(of points: [CGPoint], padding: CGFloat = 4, bounds: CGRect) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y

        for pt in points.dropFirst() {
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }

        let raw = CGRect(
            x: minX - padding,
            y: minY - padding,
            width: (maxX - minX) + padding * 2,
            height: (maxY - minY) + padding * 2
        )
        return raw.intersection(bounds)
    }

    public static func anchorMorphFrame(
        from currentFrame: CGRect,
        targetSize: CGSize,
        visibleFrame: CGRect,
        keepCenteredHorizontally: Bool
    ) -> CGRect {
        let preferredX = keepCenteredHorizontally
            ? (currentFrame.midX - targetSize.width * 0.5)
            : currentFrame.origin.x
        let preferredY = currentFrame.maxY - targetSize.height
        let clampedOrigin = clampPanelOrigin(
            preferred: CGPoint(x: preferredX, y: preferredY),
            panelSize: targetSize,
            visibleFrame: visibleFrame
        )
        return CGRect(origin: clampedOrigin, size: targetSize)
    }
}
