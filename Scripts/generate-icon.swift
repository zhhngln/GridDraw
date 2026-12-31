import AppKit
import CoreGraphics
import Foundation

// Monochrome Bento Split. Geometry follows the v2.1 reference renderer
// in a 256-unit canvas: obsidian squircle, bright active tile, two charcoal panes.

private func sat(_ v: Float) -> Float { min(1, max(0, v)) }

private func hex(_ value: Int) -> (Float, Float, Float) {
    (Float((value >> 16) & 255), Float((value >> 8) & 255), Float(value & 255))
}

private func mix(_ a: (Float, Float, Float), _ b: (Float, Float, Float), _ t: Float) -> (Float, Float, Float) {
    let u = sat(t)
    return (a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u, a.2 + (b.2 - a.2) * u)
}

private func ramp(_ t: Float, _ colors: [(Float, Float, Float)]) -> (Float, Float, Float) {
    let scaled = sat(t) * Float(colors.count - 1)
    var out = colors[0]
    for i in 1..<colors.count {
        out = mix(out, colors[i], scaled - Float(i - 1))
    }
    return out
}

private func spot(_ x: Float, _ y: Float, _ cx: Float, _ cy: Float, _ rx: Float, _ ry: Float) -> Float {
    exp(-pow((x - cx) / rx, 2) - pow((y - cy) / ry, 2))
}

private func boxDistance(
    x: Float, y: Float,
    l: Float, t: Float, r: Float, b: Float,
    radius: (Float, Float, Float, Float),
    power: Float
) -> Float {
    let midX = (l + r) / 2
    let midY = (t + b) / 2
    let corner: Float = y < midY ? (x < midX ? radius.0 : radius.1) : (x < midX ? radius.3 : radius.2)
    let dx = max(l - x, x - r) + corner
    let dy = max(t - y, y - b) + corner
    let curve: Float = power == 2
        ? hypot(max(dx, 0), max(dy, 0))
        : pow(pow(max(dx, 0), power) + pow(max(dy, 0), power), 1 / power)
    return min(0, max(dx, dy)) + curve - corner
}

private func boxDistance(
    x: Float, y: Float, l: Float, t: Float, r: Float, b: Float, radius: Float, power: Float
) -> Float {
    boxDistance(x: x, y: y, l: l, t: t, r: r, b: b, radius: (radius, radius, radius, radius), power: power)
}

private final class Drawing {
    let px: Int
    let unit: Float
    let n: Int
    var canvas: [Float]
    let xs: [Float]
    var outside: [Float] = []
    var mask: [Float] = []

    init(px: Int) {
        self.px = px
        self.unit = 256 / Float(px)
        let factor = max(4, min(16, 1024 / max(px, 1)))
        // Keep the working canvas at 1024 so 512/1024 masters stay sharp without a 4096 blur.
        self.n = min(1024, max(px, px * factor))
        self.canvas = [Float](repeating: 0, count: n * n * 4)
        let step = 256 / Float(n)
        self.xs = (0..<n).map { (Float($0) + 0.5) * step }
    }

    func paint(_ color: (Float, Float, Float), alpha: [Float]) {
        canvas.withUnsafeMutableBufferPointer { buf in
            for p in 0..<(n * n) {
                let a = sat(alpha[p])
                let i = p * 4
                let inv = 1 - a
                buf[i] = buf[i] * inv + color.0 * a
                buf[i + 1] = buf[i + 1] * inv + color.1 * a
                buf[i + 2] = buf[i + 2] * inv + color.2 * a
                buf[i + 3] = buf[i + 3] * inv + a
            }
        }
    }

    func paintField(_ rgb: [(Float, Float, Float)], alpha: [Float]) {
        canvas.withUnsafeMutableBufferPointer { buf in
            for p in 0..<(n * n) {
                let a = sat(alpha[p])
                let i = p * 4
                let inv = 1 - a
                let c = rgb[p]
                buf[i] = buf[i] * inv + c.0 * a
                buf[i + 1] = buf[i + 1] * inv + c.1 * a
                buf[i + 2] = buf[i + 2] * inv + c.2 * a
                buf[i + 3] = buf[i + 3] * inv + a
            }
        }
    }

    func coverage(_ distance: [Float], opacity: Float = 1) -> [Float] {
        let scale = Float(n) / 256
        return distance.map { sat(0.5 - $0 * scale) * opacity }
    }

    func fill(_ distance: [Float], _ color: (Float, Float, Float), opacity: Float = 1) {
        paint(color, alpha: coverage(distance, opacity: opacity))
    }

    func fillField(_ distance: [Float], _ rgb: [(Float, Float, Float)]) {
        paintField(rgb, alpha: coverage(distance))
    }

    func fillAlpha(_ distance: [Float], _ color: (Float, Float, Float), opacity: [Float]) {
        let scale = Float(n) / 256
        paint(color, alpha: zip(distance, opacity).map { sat(0.5 - $0 * scale) * $1 })
    }

    func shadow(_ distance: [Float], color: (Float, Float, Float), alpha: Float, radius: Float, y: Float = 0, x: Float = 0) {
        let scale = Float(n) / 256
        var cover = [Float](repeating: 0, count: n * n)
        for i in 0..<(n * n) { cover[i] = sat(0.5 - distance[i] * scale) }

        let work = min(n, 384)
        let small = work == n ? cover : downsample(cover, from: n, to: work)
        let sigma = max(0.35, (Float(work) / 256) * radius)
        let blurred = gaussianBlur(small, n: work, sigma: sigma)
        let dx = Int(((Float(work) / 256) * x).rounded())
        let dy = Int(((Float(work) / 256) * y).rounded())
        var shifted = [Float](repeating: 0, count: work * work)
        for row in 0..<work {
            let srcY = row - dy
            guard srcY >= 0 && srcY < work else { continue }
            for col in 0..<work {
                let srcX = col - dx
                guard srcX >= 0 && srcX < work else { continue }
                shifted[row * work + col] = blurred[srcY * work + srcX] * alpha
            }
        }
        let full = work == n ? shifted : upsample(shifted, from: work, to: n)
        paint(color, alpha: full)
    }

    func field(_ make: (Float, Float) -> Float) -> [Float] {
        var out = [Float](repeating: 0, count: n * n)
        for y in 0..<n {
            let yy = xs[y]
            for x in 0..<n {
                out[y * n + x] = make(xs[x], yy)
            }
        }
        return out
    }

    func shell() {
        let d = field { x, y in boxDistance(x: x, y: y, l: 20, t: 20, r: 236, b: 236, radius: 68, power: 2.55) }
        shadow(d, color: hex(0x050505), alpha: 0.28, radius: 5.7, y: 6.0)
        shadow(d, color: hex(0x000000), alpha: 0.22, radius: 1.9, y: 2.1)
        outside = canvas
        let scale = Float(n) / 256
        mask = d.map { sat(0.5 - $0 * scale) }

        var base = [(Float, Float, Float)](repeating: (0, 0, 0), count: n * n)
        var edge = base
        var highlight = [Float](repeating: 0, count: n * n)
        for y in 0..<n {
            let yy = xs[y]
            let v = (yy - 20) / 216
            for x in 0..<n {
                let xx = xs[x]
                let p = y * n + x
                let light = spot(xx, yy, 64, 12, 156, 94)
                let glint = spot(xx, yy, 59, 32, 34, 32) + spot(xx, yy, 205, 33, 34, 30)
                var tone = ramp(v, [hex(0x2c2c2e), hex(0x161618), hex(0x0a0a0b)])
                tone = mix(tone, hex(0x3a3a3c), light * 0.28)
                tone = mix(tone, hex(0x050505), 0.34 * exp(-abs(d[p]) / 3))
                base[p] = tone
                edge[p] = mix(ramp(v, [hex(0x8e8e93), hex(0x48484a), hex(0x2c2c2e)]), hex(0xf5f5f7), 0.42 * glint)
                highlight[p] = 0.16 * exp(-abs(d[p] + 1.5) / 2.5) * (1 - v)
            }
        }
        fillField(d, edge)
        fillField(d.map { $0 + max(1.1, 0.28 * unit) }, base)
        fillAlpha(d.map { $0 + 1.4 }, hex(0xf5f5f7), opacity: highlight)
    }

    func bento() {
        let small = px <= 64
        let l: Float = small ? 48 : 51
        let r: Float = small ? 208 : 205
        let middle: Float = small ? 128 : 129
        var right: Float = small ? 140 : 139
        if px == 32 { right = 144 }
        let gap: Float = px == 32 ? 16 : (small ? 12 : 10)

        let left = field { x, y in
            boxDistance(x: x, y: y, l: l, t: l, r: middle, b: r, radius: (18, 11, 11, 18), power: 2.25)
        }
        shadow(left, color: hex(0xffffff), alpha: 0.10, radius: 12)

        for top in [true, false] {
            let t: Float = top ? l : 128 + gap / 2
            let b: Float = top ? 128 - gap / 2 : r
            let radius: (Float, Float, Float, Float) = top ? (11, 18, 11, 11) : (11, 11, 18, 11)
            let q = field { x, y in
                boxDistance(x: x, y: y, l: right, t: t, r: r, b: b, radius: radius, power: 2.25)
            }
            shadow(q, color: hex(0x000000), alpha: 0.55, radius: 3, y: 3)
            shadow(q, color: hex(0x000000), alpha: 0.38, radius: 1, y: 1)
            var face = [(Float, Float, Float)](repeating: (0, 0, 0), count: n * n)
            var rim = face
            for y in 0..<n {
                let yy = xs[y]
                let v = (yy - t) / (b - t)
                for x in 0..<n {
                    let xx = xs[x]
                    let p = y * n + x
                    let u = (xx - right) / (r - right)
                    var tone = top
                        ? ramp(0.25 * u + 0.75 * v, [hex(0x5c5c60), hex(0x3a3a3c), hex(0x2c2c2e)])
                        : ramp(0.24 * u + 0.76 * v, [hex(0x4a4a4e), hex(0x323234), hex(0x242426)])
                    tone = mix(tone, hex(0xd1d1d6), 0.16 * exp(-abs(xx - right) / 9))
                    if small { tone = mix(tone, hex(0xc7c7cc), 0.10) }
                    face[p] = tone
                    rim[p] = ramp(v, [hex(0xc7c7cc), hex(0x8e8e93), hex(0x636366)])
                }
            }
            fillField(q, rim)
            fillField(q.map { $0 + max(1, 0.25 * unit) }, face)
        }

        shadow(left, color: hex(0x000000), alpha: 0.50, radius: 4, y: 4)
        shadow(left, color: hex(0xffffff), alpha: 0.18, radius: 6)
        var face = [(Float, Float, Float)](repeating: (0, 0, 0), count: n * n)
        var rim = face
        for y in 0..<n {
            let yy = xs[y]
            let v = (yy - l) / (r - l)
            for x in 0..<n {
                let xx = xs[x]
                let p = y * n + x
                let u = (xx - l) / (middle - l)
                var tone = ramp(0.24 * u + 0.76 * v, [hex(0xffffff), hex(0xf4f4f6), hex(0xe8e8ea), hex(0xd8d8dc)])
                tone = mix(tone, hex(0xffffff), spot(xx, yy, l + 10, l, 60, 36) * 0.35)
                tone = mix(tone, hex(0xc7c7cc), spot(xx, yy, l + 10, r, 30, 90) * 0.22)
                tone = mix(tone, hex(0xffffff), 0.28 * exp(-abs(left[p]) / 3))
                face[p] = tone
                rim[p] = ramp(0.28 * u + 0.72 * v, [hex(0xffffff), hex(0xf5f5f7), hex(0xe5e5ea)])
            }
        }
        fillField(left, rim)
        fillField(left.map { $0 + max(1.4, unit * 0.31) }, face)
    }

    func finish() -> Data {
        for p in 0..<(n * n) where mask[p] <= 0 {
            let i = p * 4
            canvas[i] = outside[i]
            canvas[i + 1] = outside[i + 1]
            canvas[i + 2] = outside[i + 2]
            canvas[i + 3] = outside[i + 3]
        }

        var planes = [[Float]](repeating: [Float](repeating: 0, count: n * n), count: 4)
        for p in 0..<(n * n) {
            for c in 0..<4 { planes[c][p] = canvas[p * 4 + c] }
        }
        let resized = planes.map { n == px ? $0 : downsample($0, from: n, to: px) }
        var rgba = [UInt8](repeating: 0, count: px * px * 4)
        var rng = LCG(seed: 21)
        for p in 0..<(px * px) {
            let a = sat(resized[3][p])
            var r = resized[0][p] / max(0.001, a)
            var g = resized[1][p] / max(0.001, a)
            var b = resized[2][p] / max(0.001, a)
            let noise = rng.nextUnit() * 1.1 - 0.55
            r = min(255, max(0, r + noise))
            g = min(255, max(0, g + noise))
            b = min(255, max(0, b + noise))
            if a < 0.002 { r = 0; g = 0; b = 0 }
            rgba[p * 4] = UInt8((r * a).rounded())
            rgba[p * 4 + 1] = UInt8((g * a).rounded())
            rgba[p * 4 + 2] = UInt8((b * a).rounded())
            rgba[p * 4 + 3] = UInt8((a * 255).rounded())
        }

        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: &rgba, width: px, height: px, bitsPerComponent: 8, bytesPerRow: px * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = ctx.makeImage(),
           let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            fatalError("Could not render the \(px)-pixel icon.")
        }
        return png
    }
}

private struct LCG {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func nextUnit() -> Float {
        state = state &* 6364136223846793005 &+ 1
        return Float(state >> 40) / Float(1 << 24)
    }
}

private func gaussianBlur(_ src: [Float], n: Int, sigma: Float) -> [Float] {
    if sigma < 0.15 { return src }
    let radius = max(1, Int(ceil(sigma * 3)))
    var kernel = [Float](repeating: 0, count: radius * 2 + 1)
    var sum: Float = 0
    for i in -radius...radius {
        let v = exp(-Float(i * i) / (2 * sigma * sigma))
        kernel[i + radius] = v
        sum += v
    }
    for i in 0..<kernel.count { kernel[i] /= sum }

    var tmp = [Float](repeating: 0, count: n * n)
    var out = [Float](repeating: 0, count: n * n)
    src.withUnsafeBufferPointer { srcBuf in
        tmp.withUnsafeMutableBufferPointer { tmpBuf in
            for y in 0..<n {
                let row = y * n
                for x in 0..<n {
                    var acc: Float = 0
                    for k in -radius...radius {
                        acc += srcBuf[row + min(n - 1, max(0, x + k))] * kernel[k + radius]
                    }
                    tmpBuf[row + x] = acc
                }
            }
        }
    }
    tmp.withUnsafeBufferPointer { tmpBuf in
        out.withUnsafeMutableBufferPointer { outBuf in
            for y in 0..<n {
                for x in 0..<n {
                    var acc: Float = 0
                    for k in -radius...radius {
                        acc += tmpBuf[min(n - 1, max(0, y + k)) * n + x] * kernel[k + radius]
                    }
                    outBuf[y * n + x] = acc
                }
            }
        }
    }
    return out
}

private func downsample(_ src: [Float], from: Int, to: Int) -> [Float] {
    var out = [Float](repeating: 0, count: to * to)
    let scale = Float(from) / Float(to)
    for y in 0..<to {
        let y0 = Float(y) * scale
        let y1 = Float(y + 1) * scale
        let iy0 = Int(y0)
        let iy1 = min(from - 1, Int(ceil(y1) - 1))
        for x in 0..<to {
            let x0 = Float(x) * scale
            let x1 = Float(x + 1) * scale
            let ix0 = Int(x0)
            let ix1 = min(from - 1, Int(ceil(x1) - 1))
            var acc: Float = 0
            var weight: Float = 0
            for yy in iy0...iy1 {
                let wy = min(y1, Float(yy + 1)) - max(y0, Float(yy))
                for xx in ix0...ix1 {
                    let wx = min(x1, Float(xx + 1)) - max(x0, Float(xx))
                    let w = wx * wy
                    acc += src[yy * from + xx] * w
                    weight += w
                }
            }
            out[y * to + x] = weight > 0 ? acc / weight : 0
        }
    }
    return out
}

private func upsample(_ src: [Float], from: Int, to: Int) -> [Float] {
    var out = [Float](repeating: 0, count: to * to)
    let scale = Float(from) / Float(to)
    for y in 0..<to {
        let fy = (Float(y) + 0.5) * scale - 0.5
        let y0 = min(from - 1, max(0, Int(floor(fy))))
        let y1 = min(from - 1, y0 + 1)
        let ty = sat(fy - Float(y0))
        for x in 0..<to {
            let fx = (Float(x) + 0.5) * scale - 0.5
            let x0 = min(from - 1, max(0, Int(floor(fx))))
            let x1 = min(from - 1, x0 + 1)
            let tx = sat(fx - Float(x0))
            let a = src[y0 * from + x0]
            let b = src[y0 * from + x1]
            let c = src[y1 * from + x0]
            let d = src[y1 * from + x1]
            out[y * to + x] = (a + (b - a) * tx) * (1 - ty) + (c + (d - c) * tx) * ty
        }
    }
    return out
}

func renderIcon(pixels: Int) -> Data {
    let drawing = Drawing(px: pixels)
    drawing.shell()
    drawing.bento()
    return drawing.finish()
}

let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"
fputs("Rendering 1024…\n", stderr)
let master = renderIcon(pixels: 1024)
try master.write(to: URL(fileURLWithPath: output), options: .atomic)
if let directory = CommandLine.arguments.dropFirst(2).first {
    let iconset = URL(fileURLWithPath: directory, isDirectory: true)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let pixels = size * scale
            let suffix = scale == 2 ? "@2x" : ""
            let file = iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
            fputs("Rendering \(pixels)…\n", stderr)
            let data = pixels == 1024 ? master : renderIcon(pixels: pixels)
            try data.write(to: file, options: .atomic)
        }
    }
}
print("Wrote \(output)")
