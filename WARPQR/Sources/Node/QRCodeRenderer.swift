import Foundation
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins

/// 用 CoreImage 生成二维码，再用 CoreGraphics 以最近邻方式放大（保证边缘锐利、好扫码）。
/// 纯 CoreGraphics 实现，macOS 上也能编译，CI 里用 Vision 解码校验内容。
enum QRCodeRenderer {
    private static let context = CIContext(options: nil)

    static func makeCGImage(from string: String, pixelSide: CGFloat = 1024) -> CGImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let extent = output.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }
        guard let base = context.createCGImage(output, from: extent) else { return nil }

        let modulesW = Int(extent.width)
        let modulesH = Int(extent.height)
        let quiet = 4
        let totalW = modulesW + quiet * 2
        let totalH = modulesH + quiet * 2
        let scale = max(1, Int(pixelSide) / max(totalW, totalH))
        let width = totalW * scale
        let height = totalH * scale

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .none
        ctx.draw(base, in: CGRect(
            x: quiet * scale,
            y: quiet * scale,
            width: modulesW * scale,
            height: modulesH * scale
        ))
        return ctx.makeImage()
    }
}