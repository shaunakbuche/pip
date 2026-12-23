import AppKit
import MetalKit
let a = CommandLine.arguments
let source = """
#include <metal_stdlib>
using namespace metal;
struct V { float4 p [[position]]; float2 uv; };
vertex V vs(uint i [[vertex_id]]) { float2 q = float2((i << 1) & 2, i & 2); return { float4(q * float2(2, -2) + float2(-1, 1), 0, 1), q }; }
constexpr sampler s(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
constexpr sampler c(filter::linear, mip_filter::linear, address::clamp_to_edge);
float hash(float2 p) { return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453); }
float box(float2 p, float2 h) { float2 d = abs(p) - h; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
// The real frame around the picture at the Tate, straightened. Each rail is cut at its mitres.
float3 moulding(texture2d<float> gilt, float2 q, float2 half_, float wide) {
    const float2 I[4] = { float2(408, 396), float2(4166, 396), float2(4167, 3186), float2(410, 3188) };
    const float2 O[4] = { float2(55, 71), float2(4540, 73), float2(4540, 3523), float2(62, 3527) };
    float2 over = abs(q) - half_;
    int side = over.x > over.y ? (q.x > 0 ? 1 : 3) : (q.y > 0 ? 2 : 0);
    float t = saturate(max(over.x, over.y) / wide);
    float2 reach = half_ + t * wide;
    float along = side == 0 ? q.x / reach.x : side == 1 ? q.y / reach.y : side == 2 ? -q.x / reach.x : -q.y / reach.y;
    along = along * 0.5 + 0.5;
    int a = side, b = (side + 1) % 4;
    float2 at = mix(mix(I[a], I[b], along), mix(O[a], O[b], along), t);
    return gilt.sample(c, at / float2(4595, 3595), level(1.2)).rgb;
}
fragment float4 fs(V v [[stage_in]], texture2d<float> art [[texture(0)]], texture2d<float> nor [[texture(1)]], texture2d<float> dis [[texture(2)]], texture2d<float> occ [[texture(3)]], texture2d<float> gilt [[texture(4)]], constant float4 &crop [[buffer(0)]], constant float2 &half_ [[buffer(1)]]) {
    float2 size = float2(2940, 1912), px = v.uv * size;
    float2 mid = float2(0.5, 0.49) * size, q = px - mid;
    // Rough plaster, painted black, lit by one lamp above and to the left.
    float2 t = px / 2700 + float2(0.13, 0.31);
    float3 n = nor.sample(s, t).xyz * 2 - 1;
    float3 n2 = nor.sample(s, t.yx * 2.7 + 0.4).xyz * 2 - 1;
    float2 slope = n.xy * 2.3 + n2.xy * 0.7;
    n = normalize(float3(slope.x, slope.y, 1));
    float3 lamp = float3(mid.x - 260, mid.y - 1050, 620) - float3(px, 0);
    float3 l = normalize(float3(lamp.x, -lamp.y, lamp.z));
    float h = dis.sample(s, t).r, ao = occ.sample(s, t).r;
    float diffuse = max(dot(n, l), 0.0);
    float3 half3 = normalize(l + float3(0, 0, 1));
    float shine = pow(max(dot(n, half3), 0.0), 26.0);
    float pool = exp(-pow(length(q / float2(1500, 1080)), 2.0) * 1.1);
    float light = mix(0.32, 1.0, pool);
    float flat_ = l.z;
    float relief = 0.062 + (diffuse - flat_) * 0.27 + shine * 0.075 + (h - 0.5) * 0.03;
    float3 wall = max(relief, 0.004) * light * mix(0.6, 1.0, ao) * float3(1.0, 0.985, 0.96);
    // Shadow the canvas throws down and to the right.
    const float wide = 105;
    float2 outer = half_ + wide;
    float near = exp(-max(box(q - float2(6, 18), outer), 0.0) / 20), far = exp(-max(box(q - float2(18, 62), outer - 10), 0.0) / 80);
    wall *= (1 - 0.75 * near) * (1 - 0.6 * far);
    // The painting: a stretched canvas with a thin side that catches the lamp.
    float edge = box(q, half_);
    float2 u = q / (2 * half_) + 0.5;
    float3 paint = art.sample(c, mix(crop.xy, crop.zw, u)).rgb;
    float weave = dot(n2.xy, float2(-0.4, 0.8));
    paint = paint * (1 + weave * 0.35) + max(weave, 0.0) * 0.012;
    paint = paint * 1.06 + 0.006;
    if (crop.z <= 0) paint = float3(0.01);
    // The frame's shadow on the canvas, deepest under the top rail.
    paint *= 1 - 0.85 * exp(min(q.y < 0 ? -(q.y + half_.y) : -(half_.y - q.y) * 2.5, 0.0) / 13);
    paint *= 1 - 0.7 * exp(min(abs(q.x) - half_.x, 0.0) / 9);
    // Its gold turned to black lacquer, with a little warmth left where the edges are worn.
    float3 g = moulding(gilt, q, half_, wide);
    float shade = dot(g, float3(0.45, 0.5, 0.05));
    float black = 0.008 + pow(shade, 2.7) * 0.20, worn = smoothstep(0.72, 1.0, shade);
    black += pow(shade, 9.0) * 0.16;
    float3 frame = black * mix(float3(0.98, 0.99, 1.0), float3(1.08, 0.98, 0.82), worn);
    float3 col = mix(mix(paint, frame, smoothstep(-0.7, 0.7, edge)), wall, smoothstep(-0.7, 0.7, max(abs(q.x) - outer.x, abs(q.y) - outer.y)));
    col += (hash(px) - 0.5) * 0.006;
    return float4(saturate(col), 1);
}
"""
let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!
let lib = try! device.makeLibrary(source: source, options: nil), loader = MTKTextureLoader(device: device)
let d = MTLRenderPipelineDescriptor()
d.vertexFunction = lib.makeFunction(name: "vs"); d.fragmentFunction = lib.makeFunction(name: "fs"); d.colorAttachments[0].pixelFormat = .bgra8Unorm
let pipe = try! device.makeRenderPipelineState(descriptor: d)
// bake <out> <painting or -> <normal> <height> <shade> <frame> <crop l t r b> <area>
let n = a[7...].map { Float($0)! }
let maps = a[2...6].map { $0 == "-" ? a[5] : $0 }.map { try! loader.newTexture(URL: URL(fileURLWithPath: $0), options: [.SRGB: false, .generateMipmaps: true, .origin: MTKTextureLoader.Origin.topLeft]) }
let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 2940, height: 1912, mipmapped: false)
td.usage = [.renderTarget]; td.storageMode = .shared
let out = device.makeTexture(descriptor: td)!, pass = MTLRenderPassDescriptor()
pass.colorAttachments[0].texture = out; pass.colorAttachments[0].storeAction = .store
let buffer = queue.makeCommandBuffer()!, e = buffer.makeRenderCommandEncoder(descriptor: pass)!
e.setRenderPipelineState(pipe); for (i, m) in maps.enumerated() { e.setFragmentTexture(m, index: i) }
let blank = a[2] == "-"
var crop = SIMD4<Float>(n[0], n[1], n[2], n[3])
let aspect = blank ? 1 : Float(maps[0].width) * (n[2] - n[0]) / (Float(maps[0].height) * (n[3] - n[1]))
var half = SIMD2<Float>((n[4] * aspect).squareRoot(), (n[4] / aspect).squareRoot()) / 2
print(a[1], "half", half.x / 2940, half.y / 1912)
e.setFragmentBytes(&crop, length: 16, index: 0); e.setFragmentBytes(&half, length: 8, index: 1)
e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding(); buffer.commit(); buffer.waitUntilCompleted()
var bytes = [UInt8](repeating: 0, count: 2940 * 1912 * 4)
out.getBytes(&bytes, bytesPerRow: 2940 * 4, from: MTLRegionMake2D(0, 0, 2940, 1912), mipmapLevel: 0)
let image = CGImage(width: 2940, height: 1912, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 2940 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
try! NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.97])!.write(to: URL(fileURLWithPath: a[1]))
