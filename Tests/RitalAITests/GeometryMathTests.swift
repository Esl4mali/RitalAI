import CoreGraphics
import Testing
@testable import RitalAICore

@Suite("GeometryMath")
struct GeometryMathTests {
    @Test func cocoaToQuartzCoordinateFlip() {
        let cocoaRect = CGRect(x: 100, y: 700, width: 200, height: 150)
        let quartz = GeometryMath.cocoaGlobalRectToQuartz(cocoaRect, primaryScreenHeight: 1080)
        #expect(quartz.origin.x == 100)
        #expect(quartz.origin.y == CGFloat(1080 - 850)) // 230.0
        #expect(quartz.size.width == 200)
        #expect(quartz.size.height == 150)
    }

    @Test func panelClampingInsideVisibleFrame() {
        let visible = CGRect(x: 0, y: 40, width: 1440, height: 860)
        let size = CGSize(width: 430, height: 540)
        let clamped = GeometryMath.clampPanelOrigin(
            preferred: CGPoint(x: 1300, y: 10),
            panelSize: size,
            visibleFrame: visible,
            margin: 12
        )
        #expect(clamped.x == CGFloat(1440 - 430 - 12))
        #expect(clamped.y == CGFloat(40 + 12))
    }

    @Test func bubbleEdgeSnap() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(GeometryMath.snapBubbleEdge(bubbleMidX: 300, screenVisibleFrame: visible) == .left)
        #expect(GeometryMath.snapBubbleEdge(bubbleMidX: 1100, screenVisibleFrame: visible) == .right)
    }

    @Test func boundingBoxWithPadding() {
        let pts = [CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 120)]
        let box = GeometryMath.boundingBox(of: pts, padding: 10, bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
        #expect(box == CGRect(x: 40, y: 40, width: 120, height: 90))
    }

    @Test func cocoaPointToQuartzAndDockZoneAndCompactBarAnchor() {
        let pt = GeometryMath.cocoaPointToQuartz(CGPoint(x: 320, y: 700), primaryScreenHeight: 1080)
        #expect(pt == CGPoint(x: 320, y: 380))

        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(GeometryMath.isPointInEdgeDockZone(CGPoint(x: 30, y: 450), screenVisibleFrame: visible))
        #expect(GeometryMath.isPointInEdgeDockZone(CGPoint(x: 1410, y: 450), screenVisibleFrame: visible))
        #expect(!GeometryMath.isPointInEdgeDockZone(CGPoint(x: 720, y: 450), screenVisibleFrame: visible))

        let barSize = CGSize(width: 424, height: 104)
        let above = GeometryMath.anchorCompactBarAboveOrBelow(point: CGPoint(x: 700, y: 400), barSize: barSize, visibleFrame: visible)
        #expect(above.y == 414)

        let flippedBelow = GeometryMath.anchorCompactBarAboveOrBelow(point: CGPoint(x: 700, y: 860), barSize: barSize, visibleFrame: visible)
        #expect(flippedBelow.y < 860)

        let origCocoa = CGRect(x: 120, y: 420, width: 300, height: 80)
        let q = GeometryMath.cocoaGlobalRectToQuartz(origCocoa, primaryScreenHeight: 1080)
        let roundTrip = GeometryMath.quartzRectToCocoa(q, primaryScreenHeight: 1080)
        #expect(roundTrip == origCocoa)

        let shortSize = GeometryMath.dynamicResultPanelSize(
            text: "مرحباً",
            hasError: false,
            showFollowUp: true,
            hasMissingKeyBanner: false,
            hasAccessibilityBanner: false,
            hasPickerStrip: false,
            serviceRows: 2,
            maxVisibleHeight: 900
        )
        #expect(shortSize.width == 420)
        #expect(shortSize.height >= 260)

        let mediumText = String(repeating: "Word ", count: 40)
        let mediumSize = GeometryMath.dynamicResultPanelSize(
            text: mediumText,
            hasError: false,
            showFollowUp: true,
            hasMissingKeyBanner: false,
            hasAccessibilityBanner: false,
            hasPickerStrip: false,
            serviceRows: 2,
            maxVisibleHeight: 900
        )
        #expect(mediumSize.width == 468)

        let longText = String(repeating: "This is a long paragraph for dynamic sizing verification.\n", count: 14)
        let longSize = GeometryMath.dynamicResultPanelSize(
            text: longText,
            hasError: false,
            showFollowUp: true,
            hasMissingKeyBanner: false,
            hasAccessibilityBanner: false,
            hasPickerStrip: false,
            serviceRows: 2,
            maxVisibleHeight: 900
        )
        #expect(longSize.width == 520)
        #expect(longSize.height > shortSize.height)

        #expect(GeometryMath.serviceRowCount(serviceCount: 8) == 2)
        #expect(GeometryMath.serviceRowCount(serviceCount: 10) == 2)
        #expect(GeometryMath.serviceRowCount(serviceCount: 11) == 3)
        #expect(GeometryMath.serviceRowCount(serviceCount: 16) == 4)

        let idle2 = GeometryMath.compactIdlePanelSize(serviceRows: 2, hasPickerStrip: false, hasMissingKeyBanner: false, hasAccessibilityBanner: false, hasNotice: false)
        let idle3 = GeometryMath.compactIdlePanelSize(serviceRows: 3, hasPickerStrip: false, hasMissingKeyBanner: false, hasAccessibilityBanner: false, hasNotice: false)
        #expect(idle3.height > idle2.height)

        for scale in [0.75, 0.85, 1.0, 1.20, 1.35] {
            let sz = GeometryMath.radialPopupSize(scale: scale, hasBanner: false)
            #expect(sz.width >= 336)
            #expect(sz.height >= 158)
        }
        #expect(GeometryMath.radialPopupSize(scale: 1.35).height > GeometryMath.radialPopupSize(scale: 0.75).height)
    }
}
