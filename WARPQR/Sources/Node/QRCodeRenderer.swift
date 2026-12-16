import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// 用 CoreImage 生成二维码，再以最近邻方式放大（保证边缘锐利、扫码好认）。
enum QRCodeRenderer {
    private static let context = CIContext(options: nil)

    static func makeImage(from string: String, pixelSide: CGFloat = 1024) -> UIImage? {
        guard let data = string.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let extent = output.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }
        guard let cg = context.createCGImage(output, from: extent) else { return nil }

        let modules = Int(max(extent.width, extent.height))
        let quiet = 4
        let total = modules + quiet * 2
        let scale = max(1, Int(pixelSide) / max(1, total))
        let side = CGFloat(total * scale)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            ctx.cgContext.interpolationQuality = .none
            let base = UIImage(cgImage: cg)
            base.draw(in: CGRect(
                x: CGFloat(quiet * scale),
                y: CGFloat(quiet * scale),
                width: CGFloat(extent.width) * CGFloat(scale),
                height: CGFloat(extent.height) * CGFloat(scale)
            ))
        }
    }
}