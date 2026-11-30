// Metal benchmark for the Arc B580 (or any GPU): renders off screen at the main display's pixel
// size, the work a compositor does per frame (full-screen clear plus translucent layers), and
// reports GPU time per frame and the display's refresh rate. Run: swift metal-bench.swift
// Compare with Venera in the VM: 17.8 ms of GPU time per frame on this B580 (README.md).
// intel-gpu-macos-driver allow-lists Metal per process: run it with NVMTL_ENABLE=1.
import AppKit
import Metal

guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else {
    print("no Metal device for this process: run with NVMTL_ENABLE=1 (the driver's allow-list), or the driver is not accelerating")
    exit(1)
}
let screen = NSScreen.main
let size = screen.map { ($0.frame.width * $0.backingScaleFactor, $0.frame.height * $0.backingScaleFactor) } ?? (2560, 1440)
let (w, h) = (Int(size.0), Int(size.1))
print("device: \(dev.name)  (low power: \(dev.isLowPower), unified memory: \(dev.hasUnifiedMemory))")
print("display: \(w)x\(h) px, refresh \(screen?.maximumFramesPerSecond ?? 0) Hz")

let src = """
#include <metal_stdlib>
using namespace metal;
struct V { float4 p [[position]]; float4 c; };
vertex V vs(uint vid [[vertex_id]], constant float4 &rect [[buffer(0)]], constant float4 &col [[buffer(1)]]) {
    float2 q[4] = { float2(0,0), float2(1,0), float2(0,1), float2(1,1) };
    float2 xy = rect.xy + q[vid] * rect.zw;
    V o; o.p = float4(xy * 2 - 1, 0, 1); o.c = col; return o;
}
fragment float4 fs(V in [[stage_in]]) { return in.c; }
"""
let lib = try! dev.makeLibrary(source: src, options: nil)
let pd = MTLRenderPipelineDescriptor()
pd.vertexFunction = lib.makeFunction(name: "vs")
pd.fragmentFunction = lib.makeFunction(name: "fs")
pd.colorAttachments[0].pixelFormat = .bgra8Unorm
pd.colorAttachments[0].isBlendingEnabled = true
pd.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
pd.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
let pipe = try! dev.makeRenderPipelineState(descriptor: pd)

let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
td.usage = [.renderTarget]
td.storageMode = .private
let target = dev.makeTexture(descriptor: td)!

func frame(layers: Int) -> MTLCommandBuffer {
    let cb = queue.makeCommandBuffer()!
    let rp = MTLRenderPassDescriptor()
    rp.colorAttachments[0].texture = target
    rp.colorAttachments[0].loadAction = .clear
    rp.colorAttachments[0].clearColor = MTLClearColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1)
    rp.colorAttachments[0].storeAction = .store
    let enc = cb.makeRenderCommandEncoder(descriptor: rp)!
    enc.setRenderPipelineState(pipe)
    for i in 0..<layers {  // windows: large translucent quads, offset like a stack
        let f = Float(i) / Float(max(layers, 1))
        var rect = SIMD4<Float>(0.05 + f * 0.3, 0.05 + f * 0.2, 0.6, 0.7)
        var col = SIMD4<Float>(f, 0.5, 1 - f, 0.6)
        enc.setVertexBytes(&rect, length: 16, index: 0)
        enc.setVertexBytes(&col, length: 16, index: 1)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
    enc.endEncoding()
    cb.commit()
    return cb
}

for layers in [8, 32] {
    for _ in 0..<20 { frame(layers: layers).waitUntilCompleted() }  // warm up
    var gpu: [Double] = []
    let t0 = Date()
    for _ in 0..<300 {
        let cb = frame(layers: layers)
        cb.waitUntilCompleted()
        gpu.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
    }
    let wall = Date().timeIntervalSince(t0) * 1000 / 300
    gpu.sort()
    let med = gpu[gpu.count / 2], p95 = gpu[gpu.count * 95 / 100]
    print(String(format: "%2d layers: GPU %.2f ms/frame median, %.2f ms p95; wall %.2f ms/frame (%.0f fps cap)",
                 layers, med, p95, wall, 1000 / wall))
}
