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

    /// Anchors a compact floating action bar centered horizontally around `point`,
    /// preferring just above `point` (in Cocoa coords) and flipping below if near top edge.
    public static func anchorCompactBarAboveOrBelow(
        point: CGPoint,
        barSize: CGSize,
        visibleFrame: CGRect,
        offset: CGFloat = 14
    ) -> CGPoint {
        let preferredX = point.x - (barSize.width * 0.5)
        var preferredY = point.y + offset
        if preferredY + barSize.height > visibleFrame.maxY - 12 {
            preferredY = point.y - barSize.height - offset
        }
        return clampPanelOrigin(
            preferred: CGPoint(x: preferredX, y: preferredY),
            panelSize: barSize,
            visibleFrame: visibleFrame
        )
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

    /// Computes the number of grid rows (at least 2, capped at `maxVisibleRows`) for `serviceCount` items.
    public static func serviceRowCount(
        serviceCount: Int,
        columns: Int = 5,
        maxVisibleRows: Int = 4
    ) -> Int {
        let rows = Int(ceil(Double(max(1, serviceCount)) / Double(max(1, columns))))
        return min(maxVisibleRows, max(2, rows))
    }

    /// Computes sleek minimalist compact panel size before any result is generated.
    public static func compactIdlePanelSize(
        serviceRows: Int,
        hasPickerStrip: Bool,
        hasMissingKeyBanner: Bool,
        hasAccessibilityBanner: Bool,
        hasNotice: Bool,
        extraDropdownHeight: CGFloat = 0,
        showMoreActions: Bool = false
    ) -> CGSize {
        let extraRowsHeight: CGFloat = CGFloat(max(0, serviceRows - 2)) * 58.0
        var height: CGFloat = 134.0 + extraRowsHeight
        if showMoreActions { height += 124 }
        if hasPickerStrip { height += 34 }
        if hasMissingKeyBanner { height += 38 }
        if hasAccessibilityBanner { height += 40 }
        if hasNotice { height += 22 }
        height += extraDropdownHeight
        return CGSize(width: 400, height: height)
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

    /// Computes a dynamic panel size that expands smoothly between 1 and 7 visible lines
    /// around translated/generated content, scrolling beyond 7 lines.
    public static func dynamicResultPanelSize(
        text: String,
        hasError: Bool,
        showFollowUp: Bool,
        hasMissingKeyBanner: Bool,
        hasAccessibilityBanner: Bool,
        hasPickerStrip: Bool,
        serviceRows: Int = 2,
        maxVisibleHeight: CGFloat,
        extraDropdownHeight: CGFloat = 0,
        showMoreActions: Bool = false
    ) -> CGSize {
        let width: CGFloat
        if text.count > 320 {
            width = 520
        } else if text.count > 130 {
            width = 468
        } else {
            width = 420
        }

        let outputHeight = estimatedResultBoxHeight(text: text, containerWidth: width - 28, maxLines: 7)

        var baseChrome: CGFloat = 172.0
        if showMoreActions { baseChrome += 124 }
        if showFollowUp { baseChrome += 34 }
        if hasError { baseChrome += 46 }
        if hasMissingKeyBanner { baseChrome += 38 }
        if hasAccessibilityBanner { baseChrome += 40 }
        if hasPickerStrip { baseChrome += 34 }
        baseChrome += extraDropdownHeight

        let totalHeight = min(baseChrome + outputHeight, max(280, maxVisibleHeight - 36))
        return CGSize(width: width, height: totalHeight)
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

    /// Anchors the Quick Panel beside the docked floating bubble.
    public static func anchorPanelBesideBubble(
        bubbleFrame: CGRect,
        edge: BubbleEdge,
        panelSize: CGSize,
        visibleFrame: CGRect,
        gap: CGFloat = 12
    ) -> CGPoint {
        let preferredX: CGFloat = (edge == .right)
            ? bubbleFrame.minX - panelSize.width - gap
            : bubbleFrame.maxX + gap
        let preferredY = bubbleFrame.midY - (panelSize.height * 0.5)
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

    // MARK: - Drag & Drop Floating Micro-Pill & Dynamic Morph Layout

    public static let dropDockOuterHorizontalInset: CGFloat = 10
    public static let dropDockOuterBottomInset: CGFloat = 8
    public static let dropDockOuterTopInset: CGFloat = 22

    public static func radialPopupSize(
        scale: Double = 1.0,
        hasBanner: Bool = false
    ) -> CGSize {
        let s = CGFloat(min(max(scale, 0.75), 1.35))
        let width = round(436.0 * s)
        let bannerH: CGFloat = hasBanner ? 30.0 : 0.0
        // Matches 2 * (66*s) + 8*s gap + 20*s tray padding + 20 outer padding cleanly at all scales
        let height = round(184.0 * s) + 20.0 + bannerH
        return CGSize(width: max(336.0, width), height: max(158.0, height))
    }

    public static func radialMoreToolsCardSize(
        hasCustomPrompts: Bool,
        hasExternalExtensions: Bool
    ) -> CGSize {
        let extraStrip: CGFloat = (hasCustomPrompts || hasExternalExtensions) ? 42.0 : 0.0
        // 444x224 sleek 5-column dark tile card sized for deduplicated tools + outer margins
        return CGSize(width: 444.0, height: 224.0 + extraStrip)
    }

    public static func anchorRadialMenuCentered(
        at point: CGPoint,
        size: CGSize,
        visibleFrame: CGRect
    ) -> CGPoint {
        let preferredX = point.x - size.width * 0.5
        // Place center of the circular disc slightly above selection so text stays readable underneath
        let preferredY = point.y - size.height * 0.22
        return clampPanelOrigin(
            preferred: CGPoint(x: preferredX, y: preferredY),
            panelSize: size,
            visibleFrame: visibleFrame
        )
    }

    public static func dropIconDockSize(
        actionCount: Int = 3,
        extraIconCount: Int = 0,
        hasBanner: Bool = false
    ) -> CGSize {
        let iconSlots = max(0, actionCount + max(0, extraIconCount))
        // Hero Translate micro-pill (~72) + core/contextual micro-icons (33 each) + divider/more/padding (~51)
        let capsuleWidth = 72.0 + CGFloat(iconSlots) * 33.0 + 51.0
        let minWidth: CGFloat = hasBanner ? 310 : 216
        let totalWidth = max(minWidth, capsuleWidth + dropDockOuterHorizontalInset * 2)
        let capsuleHeight: CGFloat = 38.0
        let totalHeight = dropDockOuterTopInset + capsuleHeight + dropDockOuterBottomInset + (hasBanner ? 30 : 0)
        return CGSize(width: totalWidth, height: totalHeight)
    }

    public static func morphResultCardSize(
        text: String,
        isStreaming: Bool,
        hasError: Bool,
        hasEngineDropdown: Bool,
        enabledEngineCount: Int,
        maxVisibleHeight: CGFloat,
        hasScopeBar: Bool = false,
        hasOriginalPreview: Bool = false,
        isDictionaryCard: Bool = false,
        isSmartCard: Bool = false,
        hasLanguageDropdown: Bool = false,
        extraHeight: CGFloat = 0
    ) -> CGSize {
        let outerInset: CGFloat = 12
        let cardWidth: CGFloat
        if isDictionaryCard {
            cardWidth = 420
        } else if isSmartCard {
            cardWidth = 370
        } else if text.count > 320 {
            cardWidth = 480
        } else if text.count > 130 {
            cardWidth = 430
        } else {
            cardWidth = 380
        }

        let dropdownHeight: CGFloat = hasEngineDropdown
            ? CGFloat(min(max(1, enabledEngineCount), 5)) * 36.0 + 16.0
            : (hasLanguageDropdown ? 242.0 : 0)
        let errorHeight: CGFloat = hasError ? 50 : 0
        let scopeHeight: CGFloat = hasScopeBar ? 28 : 0
        let originalHeight: CGFloat = hasOriginalPreview ? 26 : 0

        let rawCardHeight: CGFloat
        if isStreaming && text.isEmpty && !hasError && !isDictionaryCard {
            rawCardHeight = 138 + scopeHeight + originalHeight + dropdownHeight
        } else if isDictionaryCard {
            let lineFactor = max(4, min(14, Int(ceil(Double(max(1, text.count)) / 48.0)) + 2))
            let bodyH = min(max(140, CGFloat(lineFactor) * 23.0 + 42.0), min(410, max(220, maxVisibleHeight * 0.56)))
            rawCardHeight = 94 + scopeHeight + bodyH + errorHeight + dropdownHeight
        } else if isSmartCard {
            let bodyH: CGFloat = text.components(separatedBy: "\n").count > 3 ? 128 : 92
            rawCardHeight = 94 + scopeHeight + bodyH + errorHeight
        } else {
            let outputHeight = estimatedResultBoxHeight(text: text, containerWidth: cardWidth - 22, maxLines: 7)
            let chromeHeight: CGFloat = 34 + 36 + 24
            rawCardHeight = chromeHeight + scopeHeight + originalHeight + outputHeight + errorHeight + dropdownHeight
        }

        let clampedCardHeight = min(max(148, rawCardHeight + extraHeight), max(148, maxVisibleHeight - 64))
        return CGSize(
            width: cardWidth + outerInset * 2,
            height: clampedCardHeight + outerInset * 2
        )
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
