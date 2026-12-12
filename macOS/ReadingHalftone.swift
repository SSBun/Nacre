import SwiftUI

private final class HalftonePath: NSObject {
    let value: CGPath
    init(_ value: CGPath) { self.value = value }
}

enum ReadingHalftone {
    private static let paths: NSCache<NSString, HalftonePath> = {
        let cache = NSCache<NSString, HalftonePath>()
        cache.countLimit = 128
        return cache
    }()

    static func path(size: CGSize, step: CGFloat, seed: Int, bottom: Bool) -> Path {
        let key = "\(size.width):\(size.height):\(step):\(seed):\(bottom)" as NSString
        if let cached = paths.object(forKey: key) { return Path(cached.value) }
        let columns = Int(size.width / step)
        let rows = Int(size.height / step)
        guard columns > 1, rows > 1 else { return Path() }
        let values = (1...6).map { salt in random(seed &* 92_821 &+ salt, salt &* 31) }
        let exponent = 1.15 + 1.1 * values[0]
        let reach = 0.62 + 0.3 * values[1]
        let roughness = 0.35 + 0.55 * values[2]
        let grain = 0.06 + 0.1 * values[3]
        let fringe = 0.35 + 0.55 * values[4]
        let stretch = sqrt(0.7 + 0.8 * values[5])
        let phase = Double(seed) * 17.3
        var cells: [CGRect] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let x = (1 - (Double(column) + 0.5) / Double(columns)) / stretch
                let yPosition = (Double(row) + 0.5) / Double(rows)
                let y = (bottom ? 1 - yPosition : yPosition) * stretch
                let distance = pow(pow(x, exponent) + pow(y, exponent), 1 / exponent)
                let noiseX = Double(column) * grain + 7 + phase
                let noiseY = Double(row) * grain + 3 + phase / 2
                let irregularity = field(noiseX, noiseY) * 0.55
                    + field(noiseX * 2.1, noiseY * 2.1) * 0.3
                    + field(noiseX * 4.3, noiseY * 4.3) * 0.15
                let coverage = 1 - smooth((distance + (irregularity - 0.5) * roughness) / reach)
                let edge = smooth((1 - distance) / 0.3)
                var density = coverage * edge
                if density < 0.14 {
                    let probability = smooth(coverage / 0.14) * edge * fringe
                    density = random(column &* 7 &+ seed, row &* 13) < probability ? 0.16 : 0
                }
                guard density > 0.05 else { continue }
                let side = max(0.5, (step * (0.25 + 0.5 * pow(density, 0.8)) * 2).rounded() / 2)
                let left = (((CGFloat(column) + 0.5) * step - side / 2) * 2).rounded() / 2
                let top = (((CGFloat(row) + 0.5) * step - side / 2) * 2).rounded() / 2
                cells.append(CGRect(x: left, y: top, width: side, height: side))
            }
        }
        var result = Path()
        result.addRects(cells)
        paths.setObject(HalftonePath(result.cgPath), forKey: key)
        return result
    }

    private static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func random(_ x: Int, _ y: Int) -> Double {
        let mixed = x &* 374_761_393 &+ y &* 668_265_263
        let value = UInt64(bitPattern: Int64(mixed))
        let scrambled = (value ^ (value >> 13)) &* 1_274_126_177
        return Double((scrambled ^ (scrambled >> 16)) & 65_535) / 65_535
    }

    private static func field(_ x: Double, _ y: Double) -> Double {
        let column = Int(floor(x)), row = Int(floor(y))
        let horizontal = smooth(x - floor(x)), vertical = smooth(y - floor(y))
        let upper = random(column, row) * (1 - horizontal) + random(column + 1, row) * horizontal
        let lower = random(column, row + 1) * (1 - horizontal) + random(column + 1, row + 1) * horizontal
        return upper * (1 - vertical) + lower * vertical
    }
}
