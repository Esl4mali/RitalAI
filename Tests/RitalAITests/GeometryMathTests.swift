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

    @Test func cocoaPointToQuartzDockZoneAndMorphAnchor() {
        let pt = GeometryMath.cocoaPointToQuartz(CGPoint(x: 320, y: 700), primaryScreenHeight: 1080)
        #expect(pt == CGPoint(x: 320, y: 380))

        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(GeometryMath.isPointInEdgeDockZone(CGPoint(x: 30, y: 450), screenVisibleFrame: visible))
        #expect(GeometryMath.isPointInEdgeDockZone(CGPoint(x: 1410, y: 450), screenVisibleFrame: visible))
        #expect(!GeometryMath.isPointInEdgeDockZone(CGPoint(x: 720, y: 450), screenVisibleFrame: visible))

        let origCocoa = CGRect(x: 120, y: 420, width: 300, height: 80)
        let q = GeometryMath.cocoaGlobalRectToQuartz(origCocoa, primaryScreenHeight: 1080)
        let roundTrip = GeometryMath.quartzRectToCocoa(q, primaryScreenHeight: 1080)
        #expect(roundTrip == origCocoa)

        let shortBox = GeometryMath.estimatedResultBoxHeight(text: "مرحباً", containerWidth: 392)
        let longText = String(repeating: "This is a long paragraph for dynamic sizing verification.\n", count: 14)
        let longBox = GeometryMath.estimatedResultBoxHeight(text: longText, containerWidth: 392)
        #expect(longBox > shortBox)

        let morphed = GeometryMath.anchorMorphFrame(
            from: CGRect(x: 500, y: 500, width: 200, height: 40),
            targetSize: CGSize(width: 400, height: 200),
            visibleFrame: visible,
            keepCenteredHorizontally: true
        )
        #expect(morphed.width == 400)
        #expect(morphed.height == 200)
        #expect(morphed.minX >= visible.minX + 12)
    }
}
