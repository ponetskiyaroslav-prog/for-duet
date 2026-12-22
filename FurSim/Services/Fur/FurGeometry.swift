import CoreGraphics
import simd

/// The patch of cat on screen: a rounded back, X across it, Z from the head (top of the screen)
/// to the tail. All lengths are centimetres.
enum FurPatch {
    static let halfWidth: Float = 6.5
    static let zMin: Float = -15
    static let zMax: Float = 12
    static let curvature: Float = 0.018
    static let hairLength: Float = 2

    static func height(x: Float) -> Float { -curvature * x * x }
    static func normal(x: Float) -> SIMD3<Float> { simd_normalize(SIMD3(2 * curvature * x, 1, 0)) }

    /// Direction the fur lies in: towards the tail and slightly away from the spine.
    static func grain(x: Float, z: Float) -> SIMD2<Float> {
        simd_normalize(SIMD2(0.12 * x + 0.2 * sinf(z * 0.4), 1))
    }

    /// Places every hair. Takes a while for a dense coat, so call it off the main thread.
    /// Hairs come in random order: drawing only the first part thins the whole coat evenly.
    static func makeStrands(count target: Int) -> [FurStrand] {
        let width = 2 * halfWidth, depth = zMax - zMin
        let columns = max(1, Int((Float(target) * width / depth).squareRoot()))
        let rows = max(1, target / columns)
        let cell = SIMD2<Float>(width / Float(columns), depth / Float(rows))

        var random = SplitMix64(seed: 0xF00D_CA75)
        var strands = [FurStrand]()
        strands.reserveCapacity(columns * rows)

        for row in 0..<rows {
            for column in 0..<columns {
                let x = -halfWidth + (Float(column) + random.unit()) * cell.x
                let z = zMin + (Float(row) + random.unit()) * cell.y
                let n = normal(x: x)

                // Along the grain, give or take 10 degrees, and lifted a little off the skin.
                let g = grain(x: x, z: z)
                let angle = (random.unit() - 0.5) * 0.35
                let c = cosf(angle), s = sinf(angle)
                var flat = SIMD3<Float>(g.x * c - g.y * s, 0, g.x * s + g.y * c)
                flat = simd_normalize(flat - n * simd_dot(flat, n))
                let natural = simd_normalize(flat * 0.85 + n * (0.28 + random.unit() * 0.12))

                let length = hairLength * (0.75 + random.unit() * 0.4)
                let thickness = 0.7 + random.unit() * 0.6
                strands.append(FurStrand(rootPos: SIMD4(x, height(x: x), z, length),
                                         normal: SIMD4(n, random.unit()),
                                         groom: SIMD4(natural, 0),
                                         natural: SIMD4(natural, thickness)))
            }
        }
        for i in stride(from: strands.count - 1, to: 0, by: -1) {
            strands.swapAt(i, Int(random.next() % UInt64(i + 1)))
        }
        return strands
    }

    /// The skin under the hair: a grid a little larger than the patch.
    static func makeSkin() -> (vertices: [SIMD4<Float>], indices: [UInt32]) {
        let nx = 32, nz = 48
        let margin: Float = 1
        var vertices = [SIMD4<Float>](), indices = [UInt32]()
        for j in 0...nz {
            for i in 0...nx {
                let x = (halfWidth + margin) * (2 * Float(i) / Float(nx) - 1)
                let z = zMin - margin + (zMax - zMin + 2 * margin) * Float(j) / Float(nz)
                vertices.append(SIMD4(x, height(x: x) - 0.01, z, 1))
            }
        }
        for j in 0..<nz {
            for i in 0..<nx {
                let a = UInt32(j * (nx + 1) + i), c = a + UInt32(nx + 1)
                indices += [a, c, a + 1, a + 1, c, c + 1]
            }
        }
        return (vertices, indices)
    }
}

/// Looks down at the back, a little from the tail side.
struct FurCamera {
    private(set) var viewProjection = matrix_identity_float4x4
    private(set) var position = SIMD3<Float>(0, 20, 10)
    private var inverse = matrix_identity_float4x4
    let size: CGSize

    /// `size` in points. `zoom` > 1 moves closer.
    init(size: CGSize, zoom: Float = 1) {
        self.size = CGSize(width: max(size.width, 1), height: max(size.height, 1))
        let aspect = Float(self.size.width / self.size.height)
        let fieldOfView: Float = 40 * .pi / 180
        let tilt: Float = 0.42
        // 9.6 cm of fur across the screen.
        let distance = max(4.8 / (tanf(fieldOfView / 2) * aspect), 14) / zoom
        position = SIMD3(0, cosf(tilt), sinf(tilt)) * distance

        let view = float4x4.lookAt(eye: position, target: .zero, up: SIMD3(0, 1, 0))
        viewProjection = float4x4.perspective(fovyRadians: fieldOfView, aspect: aspect, near: 1, far: 100) * view
        inverse = viewProjection.inverse
    }

    /// Where a finger at `point` (view coordinates) touches the skin.
    func skinPoint(at point: CGPoint) -> SIMD3<Float>? {
        let x = Float(point.x / size.width) * 2 - 1
        let y = 1 - Float(point.y / size.height) * 2
        let near = inverse * SIMD4(x, y, 0, 1), far = inverse * SIMD4(x, y, 1, 1)
        let origin = near.xyz / near.w
        let direction = simd_normalize(far.xyz / far.w - origin)
        guard abs(direction.y) > 1e-4 else { return nil }
        var t = -origin.y / direction.y
        for _ in 0..<4 {
            t = (FurPatch.height(x: origin.x + direction.x * t) - origin.y) / direction.y
        }
        return t > 0 ? origin + direction * t : nil
    }

    /// Where a point of the fur is on screen (view coordinates).
    func screenPoint(of p: SIMD3<Float>) -> CGPoint? {
        let c = viewProjection * SIMD4(p, 1)
        guard c.w > 0 else { return nil }
        return CGPoint(x: CGFloat((c.x / c.w + 1) / 2) * size.width, y: CGFloat((1 - c.y / c.w) / 2) * size.height)
    }
}
