import AppKit
import MetalKit

/// Draws a framed painting on a black plaster wall. `shown` goes from 0 (lid shut) to 1 (fully open).
final class Painting: NSObject, MTKViewDelegate {
    static let shared = Painting()

    /// Where things are in each picture, so the sea moves and the boats and buildings don't.
    struct Scene {
        var name: String, half: SIMD2<Float>, horizon: Float, sun: SIMD2<Float>, lamp: SIMD2<Float> = .init(-9, -9), album: Float = 0
    }
    static let scenes: [Scene] = [
        Scene(name: "night", half: .init(0.18488, 0.21169), horizon: 0.585, sun: .init(0.385, 0.33), lamp: .init(0.342, 0.72)),
        Scene(name: "dawn", half: .init(0.18118, 0.21601), horizon: 0.53, sun: .init(0.607, 0.31)),
        Scene(name: "day", half: .init(0.20172, 0.19402), horizon: 0.72, sun: .init(-9, -9)),
        Scene(name: "sunset", half: .init(0.18512, 0.21141), horizon: 0.76, sun: .init(0.75, 0.5)),
        Scene(name: "album", half: .init(0.14826, 0.22798), horizon: 9, sun: .init(-9, -9), album: 1),
    ]

    private struct Hung { var scene: Scene, texture: MTLTexture, art: MTLTexture?, key: String }
    private let device = MTLCreateSystemDefaultDevice()
    private let loading = DispatchQueue(label: "pip.painting", qos: .userInitiated)
    private var queue: MTLCommandQueue?, pipe: MTLRenderPipelineState?, blank: MTLTexture?
    private var now: Hung?, next: Hung?, wanted = "", changed = 0.0
    private let born = CACurrentMediaTime()
    /// What's falling outside.
    var air: (kind: Sky.Fall, amount: Double) = (.none, 0)
    /// The brass plaque, drawn over the wall.
    var dressing: MTLTexture?
    /// Set by `--check`.
    var pretend: (beat: Double, moon: Double)?

    private override init() {
        super.init()
        guard let device, let library = try? device.makeLibrary(source: Self.source, options: nil) else { return }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "corner")
        d.fragmentFunction = library.makeFunction(name: "colour")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipe = try? device.makeRenderPipelineState(descriptor: d)
        queue = device.makeCommandQueue()
        let one = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        blank = device.makeTexture(descriptor: one)
        now = load("night", nil, "night")
        wanted = "night"
    }

    var ready: Bool { pipe != nil && now != nil }
    var name: String { (next ?? now)?.scene.name ?? "" }

    private func load(_ name: String, _ art: CGImage?, _ key: String) -> Hung? {
        let folder = option("--paintings").map { URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL
        guard let device, let scene = Self.scenes.first(where: { $0.name == name }), let file = folder?.appendingPathComponent(name + ".jpg"),
              let texture = try? MTKTextureLoader(device: device).newTexture(URL: file, options: Self.crisp) else { return nil }
        return Hung(scene: scene, texture: texture, art: art.flatMap(texture(of:)), key: key)
    }

    private static let crisp: [MTKTextureLoader.Option: Any] = [.SRGB: false, .generateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft]

    /// Turns a picture into sRGB first, so its colours match what's on screen.
    func texture(of image: CGImage) -> MTLTexture? {
        guard let device, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.clear(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return c.makeImage().flatMap { try? MTKTextureLoader(device: device).newTexture(cgImage: $0, options: Self.crisp) }
    }

    /// Fades to another picture. An album cover brings its own.
    func want(_ name: String, _ art: NSImage? = nil) {
        let key = name + (art.map { "\(ObjectIdentifier($0).hashValue)" } ?? "")
        guard key != wanted else { return }
        wanted = key
        let image = art?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        loading.async {
            let new = self.load(name, image, key)
            DispatchQueue.main.async {
                guard let new, self.wanted == key else { return }
                if let next = self.next { self.now = next }
                self.next = new
                self.changed = CACurrentMediaTime()
                Wallpaper.shared.refresh()
            }
        }
    }

    /// Puts a picture up at once, for `--check`.
    func swap(_ name: String, _ art: NSImage?) {
        next = nil
        now = load(name, art?.cgImage(forProposedRect: nil, context: nil, hints: nil), name) ?? now
    }

    /// 0 to 1 while one picture turns into the next.
    private var turning: Float {
        guard let next else { return 0 }
        let t = (CACurrentMediaTime() - changed) / 1.8
        if t >= 1 { now = next; self.next = nil; return 0 }
        return Float(t * t * (3 - 2 * t))
    }

    func view(_ size: CGSize, fps: Int) -> PaintingView {
        let v = PaintingView(frame: CGRect(origin: .zero, size: size), device: device)
        v.colorPixelFormat = .bgra8Unorm
        v.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        v.preferredFramesPerSecond = fps
        v.autoresizingMask = [.width, .height]
        v.delegate = self
        return v
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let view = view as? PaintingView else { return }
        view.step?()
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = queue?.makeCommandBuffer() else { return }
        encode(buffer, pass, view.drawableSize, view.shown, view.desktop)
        buffer.present(drawable)
        buffer.commit()
    }

    private func encode(_ buffer: MTLCommandBuffer, _ pass: MTLRenderPassDescriptor, _ size: CGSize, _ shown: Double, _ desktop: MTLTexture?) {
        let mix = turning
        guard let pipe, let now, let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let b = next ?? now
        func look(_ s: Scene) -> [SIMD4<Float>] { [.init(s.half.x, s.half.y, s.horizon, s.album), .init(s.sun.x, s.sun.y, s.lamp.x, s.lamp.y)] }
        // The loop repeats every 24 minutes, so the numbers stay small.
        let time = Float((CACurrentMediaTime() - born).truncatingRemainder(dividingBy: 1440))
        var values = [SIMD4<Float>(Float(size.width / size.height), time, Float(shown), mix),
                      SIMD4<Float>(Float(air.kind.rawValue), Float(air.amount), desktop == nil ? 0 : 1, 0)] + look(now.scene) + look(b.scene)
        let beat = pretend?.beat ?? Beat.shared.light, moon = pretend?.moon ?? (Settings.shared.moon ? Moon.phase(Date()) : -1)
        values.append(SIMD4<Float>(Float(beat), Float(moon), dressing == nil ? 0 : 1, 0))
        e.setRenderPipelineState(pipe)
        let textures: [MTLTexture?] = [now.texture, b.texture, now.art ?? blank, b.art ?? blank, desktop ?? blank, dressing ?? blank]
        for (i, t) in textures.enumerated() { e.setFragmentTexture(t, index: i) }
        e.setFragmentBytes(&values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
    }

    /// One frame as a picture, for the menu strip and `--check`.
    func still(_ shown: Double, _ w: Int = 1470, _ h: Int = 956, desktop: MTLTexture? = nil) -> CGImage? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget]
        d.storageMode = .shared
        guard ready, let out = device?.makeTexture(descriptor: d), let buffer = queue?.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = out
        pass.colorAttachments[0].storeAction = .store
        encode(buffer, pass, CGSize(width: w, height: h), shown, desktop)
        buffer.commit()
        buffer.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        out.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Corner { float4 at [[position]]; float2 uv; };
    vertex Corner corner(uint i [[vertex_id]]) {
        float2 q = float2((i << 1) & 2, i & 2);
        return { float4(q * float2(2, -2) + float2(-1, 1), 0, 1), q };
    }
    constexpr sampler smooth_(filter::linear, mip_filter::linear, address::clamp_to_edge);
    constant float2 middle = float2(0.5, 0.49);
    constant float own = 2940.0 / 1912.0;

    float chance(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }

    float rain(float2 p, float t, float amount) {
        float sum = 0;
        for (int i = 0; i < 3; i++) {
            float z = 1 + i * 0.55;
            float2 q = float2((p.x + p.y * 0.10) * 62 * z, p.y * 3.6 * z);
            float column = floor(q.x), h = chance(float2(column, i * 7.0));
            q.y -= t * (4.2 + h * 1.6) + h * 40;
            float2 f = fract(q);
            float on = step(1 - 0.42 * amount, chance(float2(column, floor(q.y) + i * 31.0)));
            sum += on * smoothstep(0.16, 0.0, abs(f.x - 0.5)) * smoothstep(0.0, 0.45, f.y) * smoothstep(0.62, 0.5, f.y) * (0.9 / z);
        }
        return sum;
    }

    float snow(float2 p, float t, float amount) {
        float sum = 0;
        for (int i = 0; i < 4; i++) {
            float z = 9.0 + i * 5.5;
            float2 q = p * z;
            q.y -= t * (1.25 + i * 0.3);
            q.x += sin(t * 0.5 + i * 2.1 + p.y * 3) * 0.55 + i * 3.7;
            float2 cell = floor(q);
            float a = chance(cell + i * 13.0), b = chance(cell.yx + i * 29.0);
            float2 at = 0.5 + 0.28 * float2(sin(a * 40 + t * 0.7), cos(b * 40));
            float size = 0.055 + 0.075 * b;
            sum += step(1 - 0.62 * amount, a) * smoothstep(size, size * 0.25, length(fract(q) - at)) * (0.95 - i * 0.14);
        }
        return min(sum, 1.0);
    }

    // The wall with a picture on it, at rest.
    float3 room(texture2d<float> scene, texture2d<float> art, float4 a, float4 b, float2 uv, float time, float4 air, float phase) {
        float2 half_ = a.xy, u = (uv - middle) / (2 * half_) + 0.5, d = min(u, 1 - u);
        if (min(d.x, d.y) <= 0) return scene.sample(smooth_, uv).rgb;
        float2 size = float2(half_.x * own, half_.y) * 2;   // In screen heights, so drops aren't stretched.
        if (a.w > 0.5) {
            float3 c = art.sample(smooth_, u).rgb * 0.94;
            // The frame's shadow on the cover.
            c *= (1 - 0.8 * exp(-u.y * size.y * 1912 / 14)) * (1 - 0.6 * exp(-d.x * size.x * 1912 / 9)) * (1 - 0.6 * exp(-(1 - u.y) * size.y * 1912 / 6));
            return c;
        }
        // The sea swells, the clouds drift, the sun, moon and lantern breathe.
        float inside = smoothstep(0.0, 0.07, min(d.x, d.y));
        float sea = smoothstep(a.z + 0.015, a.z + 0.21, u.y) * inside, sky = (1 - smoothstep(a.z - 0.18, a.z - 0.02, u.y)) * inside;
        float2 swell = float2(sin(u.y * 19 - time * 0.9 + u.x * 4) * 0.0011 + sin(u.x * 27 + time * 0.6) * 0.0005,
                              sin(u.x * 11 - time * 0.8) * 0.0021 + sin(u.x * 23 + u.y * 9 + time * 1.1) * 0.0008);
        float2 drift = float2(sin(time * 0.11 + u.y * 5) * 0.0030, sin(time * 0.09 + u.x * 6) * 0.0011);
        float2 from = uv + swell * sea + drift * sky * 0.8;
        float3 c = scene.sample(smooth_, from).rgb;
        if (b.z > -5 && phase >= 0) {
            // Shades the painted moon to tonight's phase. It's lit from the right while it grows.
            float2 m = (from - float2(0.45728, 0.39389)) * float2(2940, 1912) / 13.0;
            float turn = cos(phase * 6.28318), bend = turn * sqrt(max((turn < 0 ? 1 - 0.5 * turn : 1.0) - m.y * m.y, 0.0));
            float lit = phase < 0.5 ? smoothstep(-0.14, 0.14, m.x - bend) : smoothstep(-0.14, 0.14, -bend - m.x);
            float3 behind = scene.sample(smooth_, float2(0.4570, 0.4085), level(3)).rgb * 0.84;   // The sky just below it.
            c = mix(c, min(c, behind), (1 - lit) * smoothstep(1.1, 0.9, length(m)));
            c *= mix(0.74, 1.0, 0.5 - 0.5 * cos(phase * 6.28318));   // A thin moon gives less light.
        }
        float bright = dot(c, float3(0.3, 0.6, 0.1));
        float glint = sin(u.x * 90 + time * 1.7) * sin(u.y * 140 - time * 1.3 + u.x * 30);
        c *= 1 + sea * smoothstep(0.12, 0.45, bright) * glint * (b.z > -5 ? 0.14 : 0.03);
        float2 s = (u - b.xy) * float2(1.35, 1), l = u - b.zw;
        c *= 1 + exp(-dot(s, s) * 14) * (0.05 * sin(time * 0.43) + 0.03 * sin(time * 0.97));
        c *= 1 + exp(-dot(l, l) * 2600) * (0.22 * sin(time * 6.1) * sin(time * 2.3) + 0.12 * sin(time * 11.0));
        if (air.x > 0.5) {
            float2 p = u * size * 2.4;
            float edge = smoothstep(0.0, 0.02, min(d.x, d.y));
            float grey = dot(c, float3(0.3, 0.6, 0.1));
            c = mix(c, float3(grey) * float3(0.92, 0.97, 1.05), 0.28 * air.y) * (1 - 0.14 * air.y);
            if (air.x < 1.5) c += rain(p, time, air.y) * edge * (0.10 + 0.30 * grey) * float3(0.85, 0.93, 1.0);
            else c = mix(c, float3(0.86, 0.89, 0.93) * (0.55 + 0.5 * grey), snow(p, time, air.y) * edge * 0.85);
        }
        return c;
    }

    float3 blurred(texture2d<float> t, float2 uv, float2 radius, float lod) {
        float3 sum = 0; float weight = 0;
        for (int i = 0; i < 28; i++) {
            float r = sqrt((i + 0.5) / 28), a = i * 2.39996;
            float w = exp(-r * r * 1.6);
            sum += t.sample(smooth_, uv + float2(cos(a), sin(a)) * r * radius, level(lod)).rgb * w;
            weight += w;
        }
        return sum / weight;
    }

    fragment float4 colour(Corner in [[stage_in]], texture2d<float> first [[texture(0)]], texture2d<float> second [[texture(1)]],
                           texture2d<float> firstArt [[texture(2)]], texture2d<float> secondArt [[texture(3)]], texture2d<float> desktop [[texture(4)]], texture2d<float> dressing [[texture(5)]],
                           constant float4 *v [[buffer(0)]]) {
        float aspect = v[0].x, time = v[0].y, shown = v[0].z, turn = v[0].w;
        bool whole = v[1].z > 0.5;
        float2 uv = in.uv, fit = aspect > own ? float2(1, own / aspect) : float2(aspect / own, 1);

        if (shown > 0.9995) {
            if (whole) return float4(desktop.sample(smooth_, uv).rgb, 1);
            uv = (uv - 0.5) * fit + 0.5;
            float3 c = room(first, firstArt, v[2], v[3], uv, time, v[1], v[6].y);
            if (turn > 0) c = mix(c, room(second, secondArt, v[4], v[5], uv, time, v[1], v[6].y), turn);
            if (v[6].x > 0.002) {
                // The lamp over the picture swells with the drums and spills onto the plaster.
                float2 edge = abs(uv - middle) - mix(v[2].xy, v[4].xy, turn) - float2(0.036, 0.055);
                float away = length(max(edge * float2(own, 1), 0.0));
                c *= 1 + v[6].x * (away > 0 ? 1.5 * exp(-away * 6.5) : 0.24);
            }
            if (v[6].z > 0.5) { float4 o = dressing.sample(smooth_, uv); c = c * (1 - o.a) + o.rgb * (1 + 0.22 * v[6].x); }
            return float4(c, 1);
        }

        // Opening: the picture stands up from the hinge, squashed and soft, under a glow of its own colours.
        bool late = turn > 0.5, cover_ = (late ? v[4].w : v[2].w) > 0.5;
        float2 half_ = late ? v[4].xy : v[2].xy;
        float shut = 1 - shown, height = mix(0.08, 1.0, shown), top = 1 - height;
        float soft = 0.09 * smoothstep(0.0, 0.12, shut);
        float2 at = float2(uv.x, saturate((uv.y - top) / height));
        float haze = pow(shut, 0.85);
        float2 spread = float2(0.022, 0.034 / height) * haze;
        float3 picture;
        if (whole) picture = blurred(desktop, at, spread, 4.2 * haze);
        else {
            at = (at - 0.5) * fit + 0.5;
            picture = late ? blurred(second, at, spread, 4.2 * haze) : blurred(first, at, spread, 4.2 * haze);
            float2 u = (at - middle) / (2 * half_) + 0.5;
            if (cover_) {
                float2 d = min(u, 1 - u), edge = float2(0.06, 0.05 / height) * haze + 0.002;
                float in_ = smoothstep(-edge.x, edge.x, d.x) * smoothstep(-edge.y, edge.y, d.y);
                if (in_ > 0) picture = mix(picture, late ? blurred(secondArt, u, spread * 2, 2.6 * haze) : blurred(firstArt, u, spread * 2, 2.6 * haze), in_);
            }
        }
        if (!whole && v[6].z > 0.5) {
            float4 o = 0; float weight = 0;
            for (int i = 0; i < 16; i++) {
                float r = sqrt((i + 0.5) / 16), a = i * 2.39996, w = exp(-r * r * 1.6);
                o += dressing.sample(smooth_, at + float2(cos(a), sin(a)) * r * spread, level(4.2 * haze)) * w; weight += w;
            }
            o /= weight; picture = picture * (1 - o.a) + o.rgb;
        }
        picture *= mix(0.45, 1.0, shown) + 0.5 * shut * shown;
        float2 wide = (uv - 0.5) * float2(1.7, 1.5) + float2(-0.1, -0.14), glowAt = middle + wide * half_, reach = half_ * float2(0.55, 0.6);
        float3 glow = cover_ ? (late ? blurred(secondArt, uv, float2(0.3), 4.5) : blurred(firstArt, uv, float2(0.3), 4.5))
                             : (late ? blurred(second, glowAt, reach, 5.5) : blurred(first, glowAt, reach, 5.5));
        float grey = dot(glow, float3(0.3, 0.6, 0.1));
        glow = max(mix(float3(grey), glow, 1.1), 0.0) * float3(1.22, 1.12, 1.1) * smoothstep(0.0, 0.18, shown) * smoothstep(0.0, 0.4, shut);
        glow *= min(1.0, 0.24 / max(grey, 0.01));   // Daylight pictures would glare otherwise.
        float cover = mix(1.0, smoothstep(top - soft, top + soft * 0.6, uv.y), smoothstep(0.0, 0.05, shut));
        float3 c = mix(glow, picture + glow * 0.35 * shut, cover) * smoothstep(0.0, 0.12, shown);
        return float4(saturate(c + (chance(in.at.xy) - 0.5) * 0.008), 1);
    }
    """
}

final class PaintingView: MTKView {
    var shown = 1.0
    var step: (() -> Void)?
    /// A picture of the whole desktop, when the opening moves that instead of the wall.
    var desktop: MTLTexture?
}

/// Hangs the painting over the desktop picture and under the icons. The real wallpaper isn't changed.
final class Wallpaper: NSObject {
    static let shared = Wallpaper()
    private var walls: [(window: NSWindow, view: PaintingView)] = []

    func start() {
        guard walls.isEmpty, Painting.shared.ready else { return }
        for screen in NSScreen.screens {
            let window = GlassPanel(frame: screen.frame, level: .init(Int(CGWindowLevelForKey(.desktopWindow))),
                                    behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle])
            window.ignoresMouseEvents = true
            window.isOpaque = true
            window.backgroundColor = .black
            let view = Painting.shared.view(screen.frame.size, fps: 20)
            window.contentView = view
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            walls.append((window, view))
            NotificationCenter.default.addObserver(self, selector: #selector(pace), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(pace), name: .NSProcessInfoPowerStateDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(pace), name: NSWorkspace.didWakeNotification, object: nil)
        pace()
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        walls.forEach { $0.view.isPaused = true; $0.window.orderOut(nil) }
        walls = []
    }

    /// Some of the wall is in view and moving.
    var seen: Bool { walls.contains { !$0.view.isPaused } }

    /// Holds still when apps cover the desktop and in Low Power Mode.
    @objc private func pace() {
        DispatchQueue.main.async {
            for (window, view) in self.walls {
                view.isPaused = !window.occlusionState.contains(.visible) || ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    /// Shows a new picture or new weather, also while holding still.
    func refresh() {
        for (_, view) in walls {
            view.preferredFramesPerSecond = Beat.shared.on ? 40 : Painting.shared.air.kind == .none ? 20 : 30
            if view.isPaused { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if view.isPaused { view.draw() } } }
        }
    }
}

/// Follows the lid: as it opens, the wallpaper rises from the hinge and comes into focus over everything,
/// then steps aside for the desktop. Never takes a click, and never stays once the lid is still.
final class Opening: NSObject {
    static let shared = Opening()
    private var window: NSWindow?, view: PaintingView?
    private var angle = 180.0, rest = 180.0, movedAt = 0.0, drawnAt = 0.0, sleptAt: Double?
    private var leaving = false, looking = false

    /// Where the picture stands for a lid angle.
    static func stand(_ angle: Double) -> Double { min(1, max(0, (angle - 12) / 66)) }

    /// A real opening or closing, not a small tilt while working.
    static func starts(from rest: Double, to now: Double) -> Bool { abs(now - rest) >= 14 && stand(now) < 0.9 }

    func start() {
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in self.sleep() }
        c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            if self.sleptAt != nil { self.sleptAt = 0 }
        }
    }

    /// Covers the desktop before the Mac sleeps, so the first thing after unlocking is the opening.
    private func sleep() {
        guard Lid.shared.running, show(at: 0) else { return }
        view?.shown = 0
        view?.isPaused = true
        sleptAt = ProcessInfo.processInfo.systemUptime
    }

    /// Called about eight times a second with the lid's angle.
    func lid(_ now: Double) {
        if movedAt == 0 { angle = now; rest = now; movedAt = 1 }   // First reading.
        let time = CACurrentMediaTime(), change = now - angle
        if let slept = sleptAt {
            angle = now
            rest = now
            // 0 means the Mac has woken. The half minute is a way out if that message never comes.
            guard slept == 0 || ProcessInfo.processInfo.systemUptime - slept > 30, !locked else { return }
            sleptAt = nil
            play()
        } else if abs(change) >= 2 {
            angle = now
            movedAt = time
            if window == nil, Self.starts(from: rest, to: now) { open(at: 1) }
        } else if time - movedAt > 1.2 {
            rest = now
        }
    }

    func play() {
        guard show(at: 0) else { return }
        view?.shown = 0
        // Black until the desktop behind it has been photographed.
        view?.desktop = nil
        view?.isPaused = true
        photograph { self.view?.desktop = $0; self.view?.isPaused = false; self.drawnAt = CACurrentMediaTime() }
    }

    private func open(at shown: Double) {
        guard !looking else { return }
        looking = true
        photograph { picture in
            self.looking = false
            guard self.sleptAt == nil, self.window == nil, self.show(at: shown) else { return }
            self.view?.desktop = picture
        }
    }

    /// The desktop as it looks now, windows, Dock and all. It stays in memory and is dropped after the opening.
    /// Without Screen Recording permission there's no picture and the wall opens on its own.
    private func photograph(_ done: @escaping (MTLTexture?) -> Void) {
        guard Settings.shared.desktop, CGPreflightScreenCaptureAccess(), let screen = NSScreen.home,
              let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID else { return done(nil) }
        let cover = window.map { CGWindowID($0.windowNumber) }
        DispatchQueue.global(qos: .userInteractive).async {
            let image = CGWindowListCreateImage(CGDisplayBounds(id), cover == nil ? .optionOnScreenOnly : .optionOnScreenBelowWindow, cover ?? kCGNullWindowID, .bestResolution)
            let texture = image.flatMap(Painting.shared.texture(of:))
            DispatchQueue.main.async { done(texture) }
        }
    }

    private var locked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private func show(at shown: Double) -> Bool {
        guard Settings.shared.wallpaper, Painting.shared.ready, let screen = NSScreen.home,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        if let window, !leaving {
            window.setFrame(screen.frame, display: true)
            return true
        }
        window?.orderOut(nil)
        let window = GlassPanel(frame: screen.frame, level: .screenSaver, behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary])
        window.ignoresMouseEvents = true
        window.isOpaque = false
        let view = Painting.shared.view(screen.frame.size, fps: 60)
        view.shown = shown
        view.step = { [weak self] in self?.step() }
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        window.alphaValue = shown > 0.5 ? 0 : 1
        window.orderFrontRegardless()
        if shown > 0.5 { NSAnimationContext.runAnimationGroup { $0.duration = 0.2; window.animator().alphaValue = 1 } }
        self.window = window
        self.view = view
        leaving = false
        drawnAt = CACurrentMediaTime()
        return true
    }

    /// Runs before each frame.
    private func step() {
        guard let view, !leaving else { return }
        let time = CACurrentMediaTime(), gap = min(time - drawnAt, 0.05)
        drawnAt = time
        if let fresh = Lid.shared.read(), abs(fresh - angle) >= 2 { angle = fresh; movedAt = time }
        // With the lid still, the picture finishes opening by itself.
        let moving = time - movedAt < 1.2, goal = moving ? Self.stand(angle) : 1
        view.shown = Self.next(view.shown, goal, gap)
        if view.shown > 0.9995, goal == 1 { leave() }
    }

    /// Eases towards the goal, at most fully open in about a second.
    static func next(_ shown: Double, _ goal: Double, _ gap: Double) -> Double {
        if abs(goal - shown) < 0.002 { return goal }
        return shown + max(-2.5 * gap, min(1.1 * gap, (goal - shown) * (1 - exp(-gap * 7))))
    }

    private func leave() {
        leaving = true
        let old = window
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; old?.animator().alphaValue = 0 }, completionHandler: {
            old?.orderOut(nil)
            if self.window === old { self.window = nil; self.view = nil; self.leaving = false }
        })
    }
}
