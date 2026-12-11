// Saturates the GPU from its own process, for the drawable-backpressure measurement (`FP-X`, record 499).
//
// Run:  swiftc -O docs/probes/gpu-load.swift -o /tmp/gpu-load && /tmp/gpu-load 40   # seconds, default 30
// Stop: it exits by itself after the seconds given; or kill the one process you started.
// It keeps two command buffers of about `ms` milliseconds each (default 40, an argument after the seconds) queued at
// all times, so the machine's GPU reads 97 to 100 % busy, the condition under which a MetalUI window's `nextDrawable()`
// blocked for 10 to 300 ms. Used by `Tests/MetalUITests/DrawableBackpressureTests.swift` when `METALUI_BACKPRESSURE_PERF=1`.
import Foundation
import Metal

let seconds = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) ?? 30 : 30
var iterations: UInt32 = CommandLine.arguments.count > 2 ? UInt32(CommandLine.arguments[2]) ?? 40_000 : 40_000
guard let device = MTLCreateSystemDefaultDevice() else { fatalError("no Metal device") }
let source = """
#include <metal_stdlib>
using namespace metal;
kernel void spin(device float *out [[buffer(0)]], constant uint &n [[buffer(1)]], uint id [[thread_position_in_grid]]) {
    float x = float(id) * 0.001f + 1.0f;
    for (uint i = 0; i < n; i++) { x = fma(x, 1.0000001f, sin(x) * 0.0000001f); }
    out[id] = x;
}
"""
let library = try device.makeLibrary(source: source, options: nil)
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "spin")!)
let queue = device.makeCommandQueue()!
let threads = 1 << 18
let out = device.makeBuffer(length: threads * 4, options: .storageModePrivate)!
let deadline = Date(timeIntervalSinceNow: seconds)
let inFlight = DispatchSemaphore(value: 2)
var submitted = 0
while Date() < deadline {
    inFlight.wait()
    let buffer = queue.makeCommandBuffer()!
    let encoder = buffer.makeComputeCommandEncoder()!
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(out, offset: 0, index: 0)
    encoder.setBytes(&iterations, length: 4, index: 1)
    encoder.dispatchThreads(MTLSize(width: threads, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
    encoder.endEncoding()
    buffer.addCompletedHandler { _ in inFlight.signal() }
    buffer.commit()
    submitted += 1
}
print("gpu-load: \(submitted) command buffers")
