import UIKit

extension QRCodeRenderer {
    static func makeImage(from string: String, pixelSide: CGFloat = 1024) -> UIImage? {
        guard let cg = makeCGImage(from: string, pixelSide: pixelSide) else { return nil }
        return UIImage(cgImage: cg)
    }
}