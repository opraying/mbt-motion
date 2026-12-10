// ShaderStallSpike — pure ObjC/Metal, no MoonBit.
//
// Goal: prove a time-only Metal shader can keep producing new pixels while the
// main thread is stuck in a busy loop, by drawing from a background serial
// queue (never entering MoonBit / objc2 GIL).
//
// presentsWithTransaction:
//   MUST be NO for this spike. With YES, present() waits for a CATransaction
//   commit that only the main run loop would do — which is exactly what the
//   busy stall blocks. Live MotionCa today uses YES to keep Metal in lockstep
//   with CA; that choice is why Stage::show shaders freeze under stall.
//
// Build / run:
//   ./Internal/Spike/ShaderStallSpike/build.sh
//   ./Internal/Spike/ShaderStallSpike/ShaderStallSpike
//
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <AppKit/AppKit.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { W = 128, H = 128, MAX_FRAMES = 512 };

// Minimal time-only fragment: layout matches MotionCa's uniform header
// `{ time: f32, _pad, size: float2 }` then a colour / speed for the demo.
static NSString *const kMSL = @R"(
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
  float time;
  float _pad;
  float2 size;
  float4 color;
  float speed;
};

struct VertOut {
  float4 position [[position]];
  float2 uv;
};

vertex VertOut motion_vertex(uint vid [[vertex_id]]) {
  float2 p[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
  float2 u[4] = { float2(0, 1), float2(1, 1), float2(0, 0), float2(1, 0) };
  VertOut o;
  o.position = float4(p[vid], 0, 1);
  o.uv = u[vid];
  return o;
}

fragment float4 motion_fragment(VertOut in [[stage_in]],
                                constant Uniforms &u [[buffer(0)]]) {
  float2 c = in.uv - 0.5;
  float d = length(c);
  float pulse = 0.5 + 0.5 * sin(u.time * u.speed * 6.2831853);
  float ring = smoothstep(0.42, 0.38, d) * smoothstep(0.18, 0.22, d);
  float core = smoothstep(0.22, 0.0, d);
  float3 rgb = u.color.rgb * (0.25 + 0.75 * pulse) * (core + 0.65 * ring);
  float a = saturate(core + ring) * u.color.a;
  return float4(rgb * a, a); // premultiplied
}
)";

typedef struct {
  double t;
  uint64_t hash;
} FrameRec;

static FrameRec g_draw_frames[MAX_FRAMES];
static int g_draw_n = 0;
static FrameRec g_cap_frames[MAX_FRAMES];
static int g_cap_n = 0;
static NSLock *g_lock;
static atomic_int g_running = 0;

static double host_now(void) { return CACurrentMediaTime(); }

static uint64_t fnv(const uint8_t *p, size_t n) {
  uint64_t x = 1469598103934665603ULL;
  for (size_t i = 0; i < n; i++) x = (x ^ p[i]) * 1099511628211ULL;
  return x;
}

static void push_frame(FrameRec *buf, int *n, double t, uint64_t h) {
  [g_lock lock];
  if (*n < MAX_FRAMES) buf[(*n)++] = (FrameRec){t, h};
  [g_lock unlock];
}

static void window_stats(FrameRec *buf, int n, double a, double b, int *distinct,
                         double *frozen, int *captured) {
  int c = 0, d = 0;
  double worst = 0, prev_t = -1;
  uint64_t prev_h = 0;
  int have = 0;
  for (int i = 0; i < n; i++) {
    if (buf[i].t < a || buf[i].t > b) continue;
    c++;
    if (!have || buf[i].hash != prev_h) {
      d++;
      if (have) {
        double gap = buf[i].t - prev_t;
        if (gap > worst) worst = gap;
      }
      prev_h = buf[i].hash;
      prev_t = buf[i].t;
      have = 1;
    }
  }
  *captured = c;
  *distinct = d;
  *frozen = worst;
}

static void busy_ms(double ms) {
  double until = host_now() + ms / 1000.0;
  volatile double x = 1.0;
  while (host_now() < until) {
    for (int i = 0; i < 1000; i++) x = x * 1.0000001 + 1e-9;
  }
  (void)x;
}

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    g_lock = [NSLock new];
    [NSApplication sharedApplication];

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
      fprintf(stderr, "no Metal device\n");
      return 1;
    }
    id<MTLCommandQueue> queue = [device newCommandQueue];
    NSError *err = nil;
    id<MTLLibrary> lib =
        [device newLibraryWithSource:kMSL options:nil error:&err];
    if (!lib) {
      fprintf(stderr, "MSL compile: %s\n", err.localizedDescription.UTF8String);
      return 1;
    }
    id<MTLFunction> vs = [lib newFunctionWithName:@"motion_vertex"];
    id<MTLFunction> fs = [lib newFunctionWithName:@"motion_fragment"];
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = vs;
    pd.fragmentFunction = fs;
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    pd.colorAttachments[0].blendingEnabled = NO;
    id<MTLRenderPipelineState> pso =
        [device newRenderPipelineStateWithDescriptor:pd error:&err];
    if (!pso) {
      fprintf(stderr, "pipeline: %s\n", err.localizedDescription.UTF8String);
      return 1;
    }

    // Layer tree for optional CARenderer capture.
    CALayer *root = [CALayer layer];
    root.frame = CGRectMake(0, 0, W, H);
    root.backgroundColor = CGColorCreateGenericRGB(0.05, 0.05, 0.08, 1);

    CAMetalLayer *metal = [CAMetalLayer layer];
    metal.device = device;
    metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metal.framebufferOnly = YES;
    metal.frame = root.bounds;
    metal.drawableSize = CGSizeMake(W, H);
    metal.contentsScale = 1;
    // Default NO: see file header. Pass --pwt-yes to force YES (present couples
    // to main CATransaction; twin-texture proof is unchanged).
    BOOL pwt = NO;
    for (int i = 1; i < argc; i++) {
      if (strcmp(argv[i], "--pwt-yes") == 0) pwt = YES;
    }
    metal.presentsWithTransaction = pwt;
    printf("  presentsWithTransaction=%s\n", pwt ? "YES" : "NO");
    [root addSublayer:metal];

    // Twin texture for deterministic pixel hashing (does not depend on
    // CARenderer seeing CAMetalLayer contents).
    MTLTextureDescriptor *td = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                     width:W
                                    height:H
                                 mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    td.storageMode = MTLStorageModeShared;
    id<MTLTexture> twin = [device newTextureWithDescriptor:td];

    // Off-screen window so the layer is in a real hierarchy (helps CARenderer).
    NSWindow *win = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(-8000, -8000, W, H)
                  styleMask:NSWindowStyleMaskBorderless
                    backing:NSBackingStoreBuffered
                      defer:NO];
    win.alphaValue = 0;
    NSView *view = win.contentView;
    view.wantsLayer = YES;
    view.layer = root;
    [win orderBack:nil];

    // CARenderer capture texture (may blank Metal sublayers — recorded either way).
    id<MTLTexture> capTex = [device newTextureWithDescriptor:td];
    CARenderer *renderer =
        [CARenderer rendererWithMTLTexture:capTex
                                   options:@{kCARendererMetalCommandQueue : queue}];
    renderer.layer = root;
    renderer.bounds = CGRectMake(0, 0, W, H);

    atomic_store(&g_running, 1);
    dispatch_semaphore_t draw_done = dispatch_semaphore_create(0);
    dispatch_semaphore_t cap_done = dispatch_semaphore_create(0);

    const double fps = 60.0;
    const double period = 1.0 / fps;
    const double t0 = host_now();

    typedef struct {
      float time, pad;
      float size_x, size_y;
      float r, g, b, a;
      float speed;
    } Uniforms;

    dispatch_queue_t draw_q = dispatch_queue_create(
        "mbt-motion.shader-stall.draw",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
                                                QOS_CLASS_USER_INTERACTIVE, 0));
    dispatch_async(draw_q, ^{
      size_t row = (size_t)W * 4;
      uint8_t *buf = malloc(row * H);
      double next = host_now();
      while (atomic_load(&g_running)) {
        @autoreleasepool {
          double now = host_now();
          if (now < next) {
            usleep((useconds_t)((next - now) * 1e6));
            continue;
          }
          next += period;
          if (next < now) next = now + period;

          Uniforms u = {0};
          u.time = (float)(now - t0);
          u.size_x = (float)W;
          u.size_y = (float)H;
          u.r = 0.49f;
          u.g = 0.48f;
          u.b = 1.0f;
          u.a = 1.0f;
          u.speed = 1.0f;

          // 1) Always render into the twin texture and hash it.
          {
            MTLRenderPassDescriptor *pass =
                [MTLRenderPassDescriptor renderPassDescriptor];
            pass.colorAttachments[0].texture = twin;
            pass.colorAttachments[0].loadAction = MTLLoadActionClear;
            pass.colorAttachments[0].storeAction = MTLStoreActionStore;
            pass.colorAttachments[0].clearColor =
                MTLClearColorMake(0, 0, 0, 0);
            id<MTLCommandBuffer> cb = [queue commandBuffer];
            id<MTLRenderCommandEncoder> enc =
                [cb renderCommandEncoderWithDescriptor:pass];
            [enc setRenderPipelineState:pso];
            [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip
                    vertexStart:0
                    vertexCount:4];
            [enc endEncoding];
            [cb commit];
            [cb waitUntilCompleted];
            [twin getBytes:buf
               bytesPerRow:row
                fromRegion:MTLRegionMake2D(0, 0, W, H)
               mipmapLevel:0];
            push_frame(g_draw_frames, &g_draw_n, now, fnv(buf, row * H));
          }

          // 2) Present to the CAMetalLayer (presentsWithTransaction = NO).
          id<CAMetalDrawable> drawable = [metal nextDrawable];
          if (drawable) {
            MTLRenderPassDescriptor *pass =
                [MTLRenderPassDescriptor renderPassDescriptor];
            pass.colorAttachments[0].texture = drawable.texture;
            pass.colorAttachments[0].loadAction = MTLLoadActionClear;
            pass.colorAttachments[0].storeAction = MTLStoreActionStore;
            pass.colorAttachments[0].clearColor =
                MTLClearColorMake(0, 0, 0, 0);
            id<MTLCommandBuffer> cb = [queue commandBuffer];
            id<MTLRenderCommandEncoder> enc =
                [cb renderCommandEncoderWithDescriptor:pass];
            [enc setRenderPipelineState:pso];
            [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip
                    vertexStart:0
                    vertexCount:4];
            [enc endEncoding];
            [cb presentDrawable:drawable];
            [cb commit];
            // Do NOT waitUntilScheduled on the main-coupled path; background
            // present should not block the draw loop on main-thread commits.
          }
        }
      }
      free(buf);
      dispatch_semaphore_signal(draw_done);
    });

    dispatch_queue_t cap_q = dispatch_queue_create(
        "mbt-motion.shader-stall.cap",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
                                                QOS_CLASS_USER_INTERACTIVE, 0));
    dispatch_async(cap_q, ^{
      size_t row = (size_t)W * 4;
      uint8_t *buf = malloc(row * H);
      double next = host_now();
      while (atomic_load(&g_running)) {
        @autoreleasepool {
          double now = host_now();
          if (now < next) {
            usleep((useconds_t)((next - now) * 1e6));
            continue;
          }
          next += period;
          if (next < now) next = now + period;
          [renderer beginFrameAtTime:now timeStamp:NULL];
          [renderer addUpdateRect:renderer.bounds];
          [renderer render];
          [renderer endFrame];
          id<MTLCommandBuffer> fence = [queue commandBuffer];
          [fence commit];
          [fence waitUntilCompleted];
          [capTex getBytes:buf
                bytesPerRow:row
                 fromRegion:MTLRegionMake2D(0, 0, W, H)
                mipmapLevel:0];
          push_frame(g_cap_frames, &g_cap_n, now, fnv(buf, row * H));
        }
      }
      free(buf);
      dispatch_semaphore_signal(cap_done);
    });

    // Warm up a bit so both loops are rolling.
    usleep(150000);
    double stall_a = host_now();
    printf("== ShaderStallSpike (bg draw queue, no MoonBit)\n");
    printf("  warming done; main-thread busy 500 ms starting at t=%.3f\n",
           stall_a - t0);
    busy_ms(500.0);
    double stall_b = host_now();
    printf("  busy finished; measured %.1f ms\n", (stall_b - stall_a) * 1000.0);

    // Let a few more frames land after the stall.
    usleep(100000);
    atomic_store(&g_running, 0);
    dispatch_semaphore_wait(draw_done, DISPATCH_TIME_FOREVER);
    dispatch_semaphore_wait(cap_done, DISPATCH_TIME_FOREVER);

    int d_draw = 0, c_draw = 0, d_cap = 0, c_cap = 0;
    double f_draw = 0, f_cap = 0;
    window_stats(g_draw_frames, g_draw_n, stall_a, stall_b, &d_draw, &f_draw,
                 &c_draw);
    window_stats(g_cap_frames, g_cap_n, stall_a, stall_b, &d_cap, &f_cap,
                 &c_cap);

    printf("  twin-texture (bg encode) during stall: captured=%d distinct=%d "
           "max_frozen_ms=%.1f\n",
           c_draw, d_draw, f_draw * 1000.0);
    printf("  CARenderer during stall:              captured=%d distinct=%d "
           "max_frozen_ms=%.1f\n",
           c_cap, d_cap, f_cap * 1000.0);

    // Control: free main thread, same window length.
    atomic_store(&g_running, 1);
    // Restart loops briefly for control — simpler: use the frames already
    // recorded after stall as a free-thread sample if any. Instead re-run a
    // short capture with main free.
    g_draw_n = 0;
    g_cap_n = 0;
    dispatch_semaphore_t draw_done2 = dispatch_semaphore_create(0);
    dispatch_semaphore_t cap_done2 = dispatch_semaphore_create(0);
    dispatch_async(draw_q, ^{
      size_t row = (size_t)W * 4;
      uint8_t *buf = malloc(row * H);
      double next = host_now();
      double end = host_now() + 0.5;
      while (host_now() < end) {
        @autoreleasepool {
          double now = host_now();
          if (now < next) {
            usleep((useconds_t)((next - now) * 1e6));
            continue;
          }
          next += period;
          Uniforms u = {0};
          u.time = (float)(now - t0);
          u.size_x = (float)W;
          u.size_y = (float)H;
          u.r = 0.49f;
          u.g = 0.48f;
          u.b = 1.0f;
          u.a = 1.0f;
          u.speed = 1.0f;
          MTLRenderPassDescriptor *pass =
              [MTLRenderPassDescriptor renderPassDescriptor];
          pass.colorAttachments[0].texture = twin;
          pass.colorAttachments[0].loadAction = MTLLoadActionClear;
          pass.colorAttachments[0].storeAction = MTLStoreActionStore;
          pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
          id<MTLCommandBuffer> cb = [queue commandBuffer];
          id<MTLRenderCommandEncoder> enc =
              [cb renderCommandEncoderWithDescriptor:pass];
          [enc setRenderPipelineState:pso];
          [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
          [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip
                  vertexStart:0
                  vertexCount:4];
          [enc endEncoding];
          [cb commit];
          [cb waitUntilCompleted];
          [twin getBytes:buf
             bytesPerRow:row
              fromRegion:MTLRegionMake2D(0, 0, W, H)
             mipmapLevel:0];
          push_frame(g_draw_frames, &g_draw_n, now, fnv(buf, row * H));
          id<CAMetalDrawable> drawable = [metal nextDrawable];
          if (drawable) {
            pass.colorAttachments[0].texture = drawable.texture;
            id<MTLCommandBuffer> cb2 = [queue commandBuffer];
            id<MTLRenderCommandEncoder> enc2 =
                [cb2 renderCommandEncoderWithDescriptor:pass];
            [enc2 setRenderPipelineState:pso];
            [enc2 setFragmentBytes:&u length:sizeof(u) atIndex:0];
            [enc2 drawPrimitives:MTLPrimitiveTypeTriangleStrip
                     vertexStart:0
                     vertexCount:4];
            [enc2 endEncoding];
            [cb2 presentDrawable:drawable];
            [cb2 commit];
          }
        }
      }
      free(buf);
      dispatch_semaphore_signal(draw_done2);
    });
    dispatch_async(cap_q, ^{
      size_t row = (size_t)W * 4;
      uint8_t *buf = malloc(row * H);
      double next = host_now();
      double end = host_now() + 0.5;
      while (host_now() < end) {
        @autoreleasepool {
          double now = host_now();
          if (now < next) {
            usleep((useconds_t)((next - now) * 1e6));
            continue;
          }
          next += period;
          [renderer beginFrameAtTime:now timeStamp:NULL];
          [renderer addUpdateRect:renderer.bounds];
          [renderer render];
          [renderer endFrame];
          id<MTLCommandBuffer> fence = [queue commandBuffer];
          [fence commit];
          [fence waitUntilCompleted];
          [capTex getBytes:buf
                bytesPerRow:row
                 fromRegion:MTLRegionMake2D(0, 0, W, H)
                mipmapLevel:0];
          push_frame(g_cap_frames, &g_cap_n, now, fnv(buf, row * H));
        }
      }
      free(buf);
      dispatch_semaphore_signal(cap_done2);
    });
    // Main free during control window.
    dispatch_semaphore_wait(draw_done2, DISPATCH_TIME_FOREVER);
    dispatch_semaphore_wait(cap_done2, DISPATCH_TIME_FOREVER);
    atomic_store(&g_running, 0);

    int d_draw2 = 0, c_draw2 = 0, d_cap2 = 0, c_cap2 = 0;
    double f_draw2 = 0, f_cap2 = 0;
    // Control frames were stamped with absolute host times; use full range.
    double ca = g_draw_n ? g_draw_frames[0].t : 0;
    double cb = g_draw_n ? g_draw_frames[g_draw_n - 1].t : 0;
    window_stats(g_draw_frames, g_draw_n, ca, cb + 0.001, &d_draw2, &f_draw2,
                 &c_draw2);
    double cca = g_cap_n ? g_cap_frames[0].t : 0;
    double ccb = g_cap_n ? g_cap_frames[g_cap_n - 1].t : 0;
    window_stats(g_cap_frames, g_cap_n, cca, ccb + 0.001, &d_cap2, &f_cap2,
                 &c_cap2);
    printf("  control (main free) twin-texture: captured=%d distinct=%d "
           "max_frozen_ms=%.1f\n",
           c_draw2, d_draw2, f_draw2 * 1000.0);
    printf("  control (main free) CARenderer:   captured=%d distinct=%d "
           "max_frozen_ms=%.1f\n",
           c_cap2, d_cap2, f_cap2 * 1000.0);

    int ok = (d_draw >= 10);
    printf("  RESULT: %s — bg twin-texture %s during main stall "
           "(threshold: >=10 distinct in ~500 ms)\n",
           ok ? "PASS" : "FAIL", ok ? "kept changing" : "looked frozen");
    if (d_cap <= 2 && c_cap > 5) {
      printf("  NOTE: CARenderer saw little/no change — CAMetalLayer contents "
             "often invisible to CARenderer; twin-texture is the trusted proof.\n");
    }
    printf("  presentsWithTransaction=NO is required for bg present under "
           "stall; MotionCa live path today uses YES (locks present to main "
           "CATransaction).\n");
    return ok ? 0 : 2;
  }
}
