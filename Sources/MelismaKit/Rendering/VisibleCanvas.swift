import CoreGraphics

/// Integer region of the full-view pixel grid, top-left origin.
struct PixelRect: Equatable {
    var minX: Int
    var minY: Int
    var maxX: Int
    var maxY: Int

    var width: Int { maxX - minX }
    var height: Int { maxY - minY }
    var size: CGSize { CGSize(width: width, height: height) }

    func contains(_ other: PixelRect) -> Bool {
        minX <= other.minX && minY <= other.minY && maxX >= other.maxX && maxY >= other.maxY
    }

    func clamped(width: Int, height: Int) -> PixelRect {
        PixelRect(minX: min(minX, width), minY: min(minY, height),
                  maxX: min(maxX, width), maxY: min(maxY, height))
    }

    /// This region in the points of a view whose full grid is `pixels`.
    func points(in size: CGSize, pixels: CGSize) -> CGRect {
        let sx = size.width / pixels.width, sy = size.height / pixels.height
        return CGRect(x: CGFloat(minX) * sx, y: CGFloat(minY) * sy,
                      width: CGFloat(width) * sx, height: CGFloat(height) * sy)
    }
}

/// Chooses the drawable region for a host-supplied visible rect.
///
/// The region always covers the request. While the request keeps changing it
/// grows in steps and never shrinks, so an animated rect does not reallocate
/// the swapchain on every frame. It fits the request again once that settles.
struct VisibleCanvas {
    static let settleDelay = 0.5
    static let growthStep = 256
    /// Apple GPUs evaluate interpolants per 32×32 tile and derivatives per 2×2
    /// quad, so the origin moves by whole tiles. A rect that starts at the top
    /// left of the view is bit-identical to the full canvas.
    static let originAlignment = 32

    private(set) var region: PixelRect?
    private var requested: PixelRect?
    private var scale: CGFloat = 0
    private var lastChange = -Double.infinity

    /// The region is larger than requested and still has to be trimmed.
    var isSettling: Bool { region != requested }

    mutating func reset() { self = VisibleCanvas() }

    mutating func resolve(rect: CGRect, size: CGSize, pixels: CGSize, scale: CGFloat, now: Double) -> PixelRect {
        let need = Self.pixelRect(covering: rect, size: size, pixels: pixels)
        let width = Int(pixels.width), height = Int(pixels.height)
        guard let held = region?.clamped(width: width, height: height), scale == self.scale else {
            self.scale = scale
            lastChange = -.infinity
            requested = need
            region = need
            return need
        }
        // Replays can step their clock backwards; treat that as settled.
        let elapsed = now - lastChange
        let moving = elapsed >= 0 && elapsed < Self.settleDelay
        var next = held
        if need != requested {
            requested = need
            lastChange = now
            if !held.contains(need) {
                next = moving ? Self.grow(held, toCover: need).clamped(width: width, height: height) : need
            }
        } else if !moving {
            next = need
        }
        region = next
        return next
    }

    private static func grow(_ held: PixelRect, toCover need: PixelRect) -> PixelRect {
        PixelRect(
            minX: need.minX < held.minX ? max(0, need.minX - growthStep) : held.minX,
            minY: need.minY < held.minY ? max(0, need.minY - growthStep) : held.minY,
            maxX: need.maxX > held.maxX ? need.maxX + growthStep : held.maxX,
            maxY: need.maxY > held.maxY ? need.maxY + growthStep : held.maxY
        )
    }

    /// Rounds outwards, with the origin on a tile boundary.
    static func pixelRect(covering rect: CGRect, size: CGSize, pixels: CGSize) -> PixelRect {
        let width = Int(pixels.width), height = Int(pixels.height)
        func span(_ low: CGFloat, _ high: CGFloat, _ length: CGFloat, _ count: Int) -> (Int, Int) {
            // Ignore binary rounding noise on edges that sit on the grid.
            let ratio = CGFloat(count) / length
            let start = Int((min(max(0, low), length) * ratio + 0.001).rounded(.down))
            let end = Int((min(max(0, high), length) * ratio - 0.001).rounded(.up))
            let origin = min(start, count - 1) / originAlignment * originAlignment
            return (origin, min(count, max(end, origin + 1)))
        }
        let x = span(rect.minX, rect.maxX, size.width, width)
        let y = span(rect.minY, rect.maxY, size.height, height)
        return PixelRect(minX: x.0, minY: y.0, maxX: x.1, maxY: y.1)
    }
}
