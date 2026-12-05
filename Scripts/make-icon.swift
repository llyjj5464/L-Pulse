// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("无法创建图标画布")
}

let iconRect = CGRect(x: 64, y: 64, width: 896, height: 896)
let iconPath = CGPath(roundedRect: iconRect, cornerWidth: 210, cornerHeight: 210, transform: nil)
context.addPath(iconPath)
context.clip()

let colors = [
    CGColor(red: 0.12, green: 0.72, blue: 1.0, alpha: 1.0),
    CGColor(red: 0.31, green: 0.24, blue: 0.85, alpha: 1.0)
] as CFArray
let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1])!
context.drawLinearGradient(
    gradient,
    start: CGPoint(x: 180, y: 940),
    end: CGPoint(x: 850, y: 100),
    options: []
)

let glowColors = [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.24),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0)
] as CFArray
let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1])!
context.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 280, y: 800),
    startRadius: 0,
    endCenter: CGPoint(x: 280, y: 800),
    endRadius: 520,
    options: []
)

context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
context.setLineWidth(5)
context.addPath(CGPath(
    roundedRect: iconRect.insetBy(dx: 14, dy: 14),
    cornerWidth: 196,
    cornerHeight: 196,
    transform: nil
))
context.strokePath()

context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
context.setLineWidth(76)
context.setLineCap(.round)
context.setLineJoin(.round)

context.beginPath()
context.move(to: CGPoint(x: 360, y: 746))
context.addLine(to: CGPoint(x: 360, y: 400))
context.move(to: CGPoint(x: 245, y: 515))
context.addLine(to: CGPoint(x: 360, y: 400))
context.addLine(to: CGPoint(x: 475, y: 515))
context.strokePath()

context.beginPath()
context.move(to: CGPoint(x: 664, y: 278))
context.addLine(to: CGPoint(x: 664, y: 624))
context.move(to: CGPoint(x: 549, y: 509))
context.addLine(to: CGPoint(x: 664, y: 624))
context.addLine(to: CGPoint(x: 779, y: 509))
context.strokePath()

guard let image = context.makeImage() else {
    fatalError("无法生成图标")
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("无法创建 PNG 文件")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    fatalError("无法写入 PNG 文件")
}
