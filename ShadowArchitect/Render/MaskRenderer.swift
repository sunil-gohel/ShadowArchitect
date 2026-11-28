import CoreGraphics
import ShadowCore
import UIKit

/// Draws shadow masks into images: the live shadow as a soft dark fill and the
/// target as an outlined silhouette. Exactly the masks the game scores against.
enum MaskRenderer {
    /// `ghost` is a previewed shadow: drawn in the accent color while the live shadow fades back.
    static func image(current: ShadowMask?, ghost: ShadowMask? = nil, target: ShadowMask, matched: Bool, mirrored: Bool,
                      pixelsPerSample: Int = 8, background: UIColor? = nil, crop: Bool = false,
                      dark: Bool = false) -> CGImage? {
        // Dynamic theme colors are resolved for the requested appearance (drawing happens off-screen).
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        func resolved(_ c: UIColor) -> UIColor { c.resolvedColor(with: traits) }
        // Optional crop to the union of both silhouettes (for small HUD previews).
        var i0 = 0, j0 = 0, i1 = target.width - 1, j1 = target.height - 1
        if crop {
            let bounds = [target.filledBounds, current?.filledBounds, ghost?.filledBounds].compactMap { $0 }
            guard !bounds.isEmpty else { return nil }
            let pad = target.resolution / 2
            i0 = max(0, bounds.map(\.minI).min()! - pad)
            j0 = max(0, bounds.map(\.minJ).min()! - pad)
            i1 = min(target.width - 1, bounds.map(\.maxI).max()! + pad)
            j1 = min(target.height - 1, bounds.map(\.maxJ).max()! + pad)
            // Keep it square so previews line up.
            let side = max(i1 - i0, j1 - j0)
            i1 = min(target.width - 1, i0 + side)
            j1 = min(target.height - 1, j0 + side)
        }
        let w = (i1 - i0 + 1) * pixelsPerSample
        let h = (j1 - j0 + 1) * pixelsPerSample
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let p = CGFloat(pixelsPerSample)

        func rect(_ i: Int, _ j: Int) -> CGRect {
            let x = mirrored ? (i1 - i) : (i - i0)
            // Bitmap contexts have their origin at the bottom-left, matching wall "v up".
            return CGRect(x: CGFloat(x) * p, y: CGFloat(j - j0) * p, width: p, height: p)
        }

        if let background {
            ctx.setFillColor(resolved(background).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }

        let targetColor = resolved(matched ? Theme.targetMatched : Theme.target)

        // Target interior tint (stronger once matched).
        ctx.setFillColor(targetColor.withAlphaComponent(matched ? 0.26 : 0.14).cgColor)
        for j in j0...j1 { for i in i0...i1 where target[i, j] { ctx.fill(rect(i, j)) } }

        // Live shadow.
        if let current {
            let shadow = resolved(Theme.shadowFill)
            ctx.setFillColor((ghost == nil ? shadow : shadow.withAlphaComponent(0.2)).cgColor)
            for j in j0...j1 { for i in i0...i1 where current[i, j] { ctx.fill(rect(i, j)) } }
        }

        // Previewed shadow.
        if let ghost {
            ctx.setFillColor(UIColor(Theme.accent).withAlphaComponent(0.6).cgColor)
            for j in j0...j1 { for i in i0...i1 where ghost[i, j] { ctx.fill(rect(i, j)) } }
        }

        // Target outline: an edge wherever a filled sample meets an empty one.
        // Not color alone (red/green is hard for color-blind players): dashed and thin while
        // unmatched, solid and thick once matched.
        ctx.setStrokeColor(targetColor.cgColor)
        if matched {
            ctx.setLineWidth(max(3, p * 0.8))
            ctx.setLineCap(.square)
        } else {
            ctx.setLineWidth(max(2, p * 0.45))
            ctx.setLineCap(.butt)
            // Each edge is one cell long, so every edge shows the same dash.
            ctx.setLineDash(phase: p * 0.8, lengths: [p * 0.6, p * 0.4])
        }
        func filled(_ i: Int, _ j: Int) -> Bool {
            i >= 0 && j >= 0 && i < target.width && j < target.height && target[i, j]
        }
        for j in j0...j1 {
            for i in i0...i1 where target[i, j] {
                let r = rect(i, j)
                let leftEdge = mirrored ? r.maxX : r.minX
                let rightEdge = mirrored ? r.minX : r.maxX
                if !filled(i - 1, j) { ctx.move(to: CGPoint(x: leftEdge, y: r.minY)); ctx.addLine(to: CGPoint(x: leftEdge, y: r.maxY)) }
                if !filled(i + 1, j) { ctx.move(to: CGPoint(x: rightEdge, y: r.minY)); ctx.addLine(to: CGPoint(x: rightEdge, y: r.maxY)) }
                if !filled(i, j - 1) { ctx.move(to: CGPoint(x: r.minX, y: r.minY)); ctx.addLine(to: CGPoint(x: r.maxX, y: r.minY)) }
                if !filled(i, j + 1) { ctx.move(to: CGPoint(x: r.minX, y: r.maxY)); ctx.addLine(to: CGPoint(x: r.maxX, y: r.maxY)) }
            }
        }
        ctx.strokePath()
        return ctx.makeImage()
    }
}
