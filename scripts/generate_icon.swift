#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let w = rect.width
    let cornerRadius = w * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Flat deep midnight-slate background (#0E1420)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 14.0 / 255.0, green: 20.0 / 255.0, blue: 32.0 / 255.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Crisp subtle inner hairline border
    ctx.saveGState()
    let borderInset = max(0.5, s * 0.008)
    let borderRect = rect.insetBy(dx: borderInset, dy: borderInset)
    let borderPath = CGPath(roundedRect: borderRect, cornerWidth: max(0, cornerRadius - borderInset), cornerHeight: max(0, cornerRadius - borderInset), transform: nil)
    ctx.addPath(borderPath)
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.10))
    ctx.strokePath()
    ctx.restoreGState()

    // Geometric flat white "R" (slightly below vertical midline to balance the Maddah wave above)
    // Remember CGContext has bottom-left origin: higher y = closer to top.
    let cx = rect.midX
    let cy = rect.midY
    let rHeight = w * 0.44
    let rBottom = cy - w * 0.27
    let rTop = rBottom + rHeight
    let rLeft = cx - w * 0.215
    let stemW = w * 0.11
    let bowlHeight = rHeight * 0.56
    let bowlBottom = rTop - bowlHeight
    let bowlCenterY = (rTop + bowlBottom) * 0.5
    let bowlOuterR = bowlHeight * 0.5
    let bowlCenterX = rLeft + w * 0.21

    // Left vertical stem + upper bowl outer path
    let outerR = CGMutablePath()
    outerR.move(to: CGPoint(x: rLeft, y: rBottom))
    outerR.addLine(to: CGPoint(x: rLeft + stemW, y: rBottom))
    outerR.addLine(to: CGPoint(x: rLeft + stemW, y: bowlBottom))
    outerR.addLine(to: CGPoint(x: bowlCenterX, y: bowlBottom))
    outerR.addArc(center: CGPoint(x: bowlCenterX, y: bowlCenterY), radius: bowlOuterR, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    outerR.addLine(to: CGPoint(x: rLeft, y: rTop))
    outerR.closeSubpath()

    // Upper bowl interior cutout
    let bowlInnerR = max(1.5, bowlOuterR - stemW * 0.88)
    let innerBowl = CGMutablePath()
    innerBowl.move(to: CGPoint(x: rLeft + stemW, y: bowlBottom + stemW * 0.88))
    innerBowl.addLine(to: CGPoint(x: bowlCenterX, y: bowlBottom + stemW * 0.88))
    innerBowl.addArc(center: CGPoint(x: bowlCenterX, y: bowlCenterY), radius: bowlInnerR, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    innerBowl.addLine(to: CGPoint(x: rLeft + stemW, y: rTop - stemW * 0.88))
    innerBowl.closeSubpath()

    ctx.saveGState()
    ctx.addPath(outerR)
    ctx.addPath(innerBowl)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
    ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()

    // Clean flat diagonal right leg of "R"
    let leg = CGMutablePath()
    let legStartLeft = rLeft + w * 0.175
    let legStartRight = legStartLeft + stemW * 1.05
    let legEndRight = rLeft + w * 0.445
    let legEndLeft = legEndRight - stemW * 1.10
    leg.move(to: CGPoint(x: legStartLeft, y: bowlBottom + stemW * 0.25))
    leg.addLine(to: CGPoint(x: legStartRight, y: bowlBottom + stemW * 0.25))
    leg.addLine(to: CGPoint(x: legEndRight, y: rBottom))
    leg.addLine(to: CGPoint(x: legEndLeft, y: rBottom))
    leg.closeSubpath()

    ctx.saveGState()
    ctx.addPath(leg)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Flat cyan Maddah recitation wave (~) above the "R" — symbolizing الترتيل
    let waveY = rTop + w * 0.125
    let waveLeft = cx - w * 0.20
    let waveMid = cx - w * 0.025
    let waveRight = cx + w * 0.15
    let amp = w * 0.055
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: waveLeft, y: waveY - amp * 0.25))
    wave.addCurve(
        to: CGPoint(x: waveMid, y: waveY),
        control1: CGPoint(x: waveLeft + w * 0.045, y: waveY + amp * 1.35),
        control2: CGPoint(x: waveMid - w * 0.045, y: waveY + amp * 1.10)
    )
    wave.addCurve(
        to: CGPoint(x: waveRight, y: waveY + amp * 0.25),
        control1: CGPoint(x: waveMid + w * 0.045, y: waveY - amp * 1.10),
        control2: CGPoint(x: waveRight - w * 0.045, y: waveY - amp * 1.35)
    )

    ctx.saveGState()
    ctx.addPath(wave)
    ctx.setLineWidth(max(2.0, s * 0.056))
    ctx.setLineCap(.round)
    ctx.setStrokeColor(CGColor(red: 34.0 / 255.0, green: 211.0 / 255.0, blue: 238.0 / 255.0, alpha: 1.0))
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp flat 4-point AI spark (#38BDF8) nestled in upper-right negative space
    let sparkCenter = CGPoint(x: cx + w * 0.255, y: rTop + w * 0.115)
    let sparkOuter = w * 0.082
    let sparkInner = sparkOuter * 0.28
    let sparkPath = CGMutablePath()
    for i in 0..<8 {
        let angle = CGFloat(i) * (.pi / 4.0) - (.pi / 2.0)
        let r = (i % 2 == 0) ? sparkOuter : sparkInner
        let pt = CGPoint(x: sparkCenter.x + cos(angle) * r, y: sparkCenter.y + sin(angle) * r)
        if i == 0 {
            sparkPath.move(to: pt)
        } else {
            sparkPath.addLine(to: pt)
        }
    }
    sparkPath.closeSubpath()

    ctx.saveGState()
    ctx.addPath(sparkPath)
    ctx.setFillColor(CGColor(red: 56.0 / 255.0, green: 189.0 / 255.0, blue: 248.0 / 255.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    return ctx.makeImage()
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    guard let img = renderIcon(size: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode PNG for \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(filename))
}
