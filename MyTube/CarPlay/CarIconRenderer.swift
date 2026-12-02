import UIKit

/// Genera iconos squircle para los botones de CarPlay.
enum CarIconRenderer {
    static let size = CGSize(width: 80, height: 80)

    @MainActor
    static func icon(for app: LinkedApp, scale: CGFloat) -> UIImage {
        if let site = IconProvider.shared.cachedSiteIcon(for: app) {
            let official = site.size.width * site.scale >= 256
            return render(scale: scale) { rect in
                UIColor.white.setFill()
                UIRectFill(rect)
                // Icono oficial del App Store: a sangre; favicon: centrado con margen.
                site.draw(in: official ? rect : aspectFit(site.size, in: rect.insetBy(dx: 6, dy: 6)))
            }
        }
        let base = UIColor(hexString: app.tintHex)
        return symbolIcon(app.symbolName, colors: [base.withAlphaComponent(0.85), base], scale: scale)
    }

    static func symbolIcon(_ name: String, colors: [UIColor], scale: CGFloat) -> UIImage {
        render(scale: scale) { rect in
            let context = UIGraphicsGetCurrentContext()
            let cgColors = colors.map(\.cgColor) as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
                context?.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
            }
            let config = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
            if let symbol = UIImage(systemName: name, withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                symbol.draw(in: aspectFit(symbol.size, in: rect.insetBy(dx: 20, dy: 20)))
            }
        }
    }

    private static func render(scale: CGFloat, draw: (CGRect) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let rect = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIBezierPath(roundedRect: rect, cornerRadius: size.width * 0.225).addClip()
            draw(rect)
        }
    }

    private static func aspectFit(_ content: CGSize, in rect: CGRect) -> CGRect {
        guard content.width > 0, content.height > 0 else { return rect }
        let ratio = min(rect.width / content.width, rect.height / content.height)
        let size = CGSize(width: content.width * ratio, height: content.height * ratio)
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }
}

extension UIColor {
    convenience init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255,
                  green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255,
                  alpha: 1)
    }
}
