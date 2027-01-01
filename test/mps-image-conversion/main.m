// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, (msg)); failures++; } } while (0)

@interface TestMockDevice : NSObject
@end
@implementation TestMockDevice
@end

@interface TestMockCommandBuffer : NSObject { id<MTLDevice> _device; }
@property (nonatomic, assign) id<MTLDevice> device;
@end
@implementation TestMockCommandBuffer
@synthesize device = _device;
@end

@interface TestMockTexture : NSObject {
    id<MTLDevice> _device;
    MTLTextureType _textureType;
    NSUInteger _width, _height;
}
@property (nonatomic, assign) id<MTLDevice> device;
@property (nonatomic) MTLTextureType textureType;
@property (nonatomic) NSUInteger width;
@property (nonatomic) NSUInteger height;
@end
@implementation TestMockTexture
@synthesize device = _device, textureType = _textureType, width = _width, height = _height;
@end

static void testGPUEncode(id<MTLDevice> device) {
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    if (!queue) {
        return;
    }
    MTLTextureDescriptor *desc = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:2 height:1 mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> src = [[device newTextureWithDescriptor:desc] autorelease];
    id<MTLTexture> dst = [[device newTextureWithDescriptor:desc] autorelease];
    if (!src || !dst) {
        return;
    }
    const uint8_t pixels[8] = { 200, 100, 50, 128, 0, 255, 0, 128 };
    [src replaceRegion:MTLRegionMake2D(0, 0, 2, 1) mipmapLevel:0 withBytes:pixels bytesPerRow:8];

    CGFloat *bg = malloc(3 * sizeof(CGFloat));
    bg[0] = 1.0; bg[1] = 0.0; bg[2] = 0.0;
    MPSImageConversion *conv = [[[MPSImageConversion alloc]
        initWithDevice:device srcAlpha:MPSAlphaTypeNonPremultiplied
        destAlpha:MPSAlphaTypeAlphaIsOne backgroundColor:bg conversionInfo:NULL] autorelease];
    free(bg);
    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    [conv encodeToCommandBuffer:cmd sourceTexture:src destinationTexture:dst];
    [cmd commit];
    [cmd waitUntilCompleted];
    CHECK(cmd.status == MTLCommandBufferStatusCompleted, "GPU conversion command completed");

    uint8_t out[8] = {0};
    [dst getBytes:out bytesPerRow:8 fromRegion:MTLRegionMake2D(0, 0, 2, 1) mipmapLevel:0];
    CHECK(abs((int)out[4] - 127) <= 2 && abs((int)out[5] - 128) <= 2 && out[6] == 0 && out[7] == 255,
          "GPU alpha flattening matches backgroundColor");

    conv.edgeMode = MPSImageEdgeModeClamp;
    conv.offset = (MPSOffset){ 1, 0, 0 };
    cmd = [queue commandBuffer];
    [conv encodeToCommandBuffer:cmd sourceTexture:src destinationTexture:dst];
    [cmd commit];
    [cmd waitUntilCompleted];
    CHECK(cmd.status == MTLCommandBufferStatusCompleted, "GPU offset+clamp command completed");
    [dst getBytes:out bytesPerRow:8 fromRegion:MTLRegionMake2D(0, 0, 2, 1) mipmapLevel:0];
    CHECK(abs((int)out[0] - 127) <= 2 && abs((int)out[4] - 127) <= 2, "GPU offset+clamp reads edge pixel");
}

static float sRGBToLinear(float x) {
    return x <= 0.04045f ? x / 12.92f : powf((x + 0.055f) / 1.055f, 2.4f);
}

static id<MTLTexture> testTexture(id<MTLDevice> device, MTLPixelFormat format, NSUInteger width) {
    MTLTextureDescriptor *desc = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:format width:width height:1 mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    return [[device newTextureWithDescriptor:desc] autorelease];
}

static void checkProfilePixels(MPSImageConversion *kernel, id<MTLCommandQueue> queue,
                               id<MTLTexture> src, id<MTLTexture> dst,
                               const void *input, size_t inBytes, void *output, size_t outBytes) {
    CHECK(kernel && src && dst && queue, "profile conversion resources");
    if (!kernel || !src || !dst || !queue)
        return;
    MTLRegion region = MTLRegionMake2D(0, 0, src.width, 1);
    [src replaceRegion:region mipmapLevel:0 withBytes:input bytesPerRow:inBytes];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    [kernel encodeToCommandBuffer:command sourceTexture:src destinationTexture:dst];
    [command commit];
    [command waitUntilCompleted];
    CHECK(command.status == MTLCommandBufferStatusCompleted, "profile conversion command completed");
    [dst getBytes:output bytesPerRow:outBytes fromRegion:region mipmapLevel:0];
}

static void testProfilePixels(id<MTLDevice> device, CGColorSpaceRef srgb, CGColorSpaceRef linear) {
    CGColorConversionInfoRef info = CGColorConversionInfoCreate(srgb, linear);
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    id<MTLTexture> src = testTexture(device, MTLPixelFormatRGBA32Float, 3);
    id<MTLTexture> dst = testTexture(device, MTLPixelFormatRGBA32Float, 3);
    CGFloat background[] = {0.1, 0.3, 0.7};
    const float color[] = {0.5f, 0.25f, 0.75f};
    const float alpha[] = {0, 0.25f, 1};
    for (MPSAlphaType from = 0; from <= 2; from++) {
        for (MPSAlphaType to = 0; to <= 2; to++) {
            for (int withBackground = 0; withBackground <= 1; withBackground++) {
                CGFloat *bg = withBackground ? background : NULL;
                MPSImageConversion *kernel = [[MPSImageConversion alloc] initWithDevice:device srcAlpha:from
                    destAlpha:to backgroundColor:bg conversionInfo:info];
                float in[3][4], out[3][4] = {{0}};
                for (int pixel = 0; pixel < 3; pixel++) {
                    in[pixel][3] = alpha[pixel];
                    for (int j = 0; j < 3; j++)
                        in[pixel][j] = color[j] * (from == MPSAlphaTypePremultiplied ? alpha[pixel] : 1);
                }
                checkProfilePixels(kernel, queue, src, dst, in, sizeof(in), out, sizeof(out));
                for (int pixel = 0; pixel < 3; pixel++) {
                    float a = from == MPSAlphaTypeAlphaIsOne ? 1 : alpha[pixel];
                    float wantAlpha = to == MPSAlphaTypeAlphaIsOne ? 1 : a;
                    CHECK(fabsf(out[pixel][3] - wantAlpha) < 1e-6f, "converted alpha");
                    for (int j = 0; j < 3; j++) {
                        float want = from == MPSAlphaTypePremultiplied && a == 0 ? 0 : sRGBToLinear(color[j]);
                        if (to == MPSAlphaTypePremultiplied)
                            want *= a;
                        if (to == MPSAlphaTypeAlphaIsOne)
                            want = want * a + (withBackground ? (float)background[j] : 0) * (1 - a);
                        CHECK(fabsf(out[pixel][j] - want) < 2e-5f, "unpremultiply, match, blend, premultiply order");
                    }
                }
                [kernel release];
            }
        }
    }

    MPSImageConversion *kernel = [[MPSImageConversion alloc] initWithDevice:device srcAlpha:MPSAlphaTypeAlphaIsOne
        destAlpha:MPSAlphaTypeAlphaIsOne backgroundColor:NULL conversionInfo:info];
    MPSImageConversion *copy = [kernel copy];
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:copy requiringSecureCoding:YES error:NULL];
    MPSImageConversion *decoded = [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSImageConversion class]
        fromData:archive device:device error:NULL];
    [copy release];
    [kernel release];
    CFRelease(info);
    const uint8_t encoded[] = {128, 96, 32, 255};
    float out[4] = {0};
    checkProfilePixels(decoded, queue, testTexture(device, MTLPixelFormatRGBA8Unorm_sRGB, 1),
                       testTexture(device, MTLPixelFormatRGBA32Float, 1), encoded, sizeof(encoded), out, sizeof(out));
    CHECK(fabsf(out[0] - sRGBToLinear(128.0f / 255)) < 0.002f, "copied and archived profile uses the sRGB read curve once");

    CGColorSpaceRef deviceRGB = CGColorSpaceCreateDeviceRGB();
    info = CGColorConversionInfoCreate(deviceRGB, linear);
    kernel = [[MPSImageConversion alloc] initWithDevice:device srcAlpha:MPSAlphaTypeAlphaIsOne
        destAlpha:MPSAlphaTypeAlphaIsOne backgroundColor:NULL conversionInfo:info];
    const float devicePixel[] = {0.53f, 0.2f, 0.8f, 1};
    checkProfilePixels(kernel, queue, testTexture(device, MTLPixelFormatRGBA32Float, 1),
                       testTexture(device, MTLPixelFormatRGBA32Float, 1), devicePixel, sizeof(devicePixel), out, sizeof(out));
    CHECK(fabsf(out[0] - sRGBToLinear(devicePixel[0])) < 0.001f, "device-color table interpolates between samples");
    [kernel release];
    CFRelease(info);
    CGColorSpaceRelease(deviceRGB);

    CGColorSpaceRef gray = CGColorSpaceCreateWithName(kCGColorSpaceGenericGray);
    info = CGColorConversionInfoCreate(gray, linear);
    kernel = [[MPSImageConversion alloc] initWithDevice:device srcAlpha:MPSAlphaTypeNonPremultiplied
        destAlpha:MPSAlphaTypeNonPremultiplied backgroundColor:NULL conversionInfo:info];
    const float grayAlpha[] = {0.5f, 0.25f};
    checkProfilePixels(kernel, queue, testTexture(device, MTLPixelFormatRG32Float, 1),
                       testTexture(device, MTLPixelFormatRGBA32Float, 1), grayAlpha, sizeof(grayAlpha), out, sizeof(out));
    CHECK(fabsf(out[0] - powf(0.5f, 1.8f)) < 1e-5f && fabsf(out[0] - out[2]) < 1e-5f && out[3] == 0.25f,
          "gray and alpha come from R and G");
    [kernel release];
    CFRelease(info);

    info = CGColorConversionInfoCreate(linear, gray);
    CGFloat grayBackground = 0.75;
    kernel = [[MPSImageConversion alloc] initWithDevice:device srcAlpha:MPSAlphaTypeNonPremultiplied
        destAlpha:MPSAlphaTypeAlphaIsOne backgroundColor:&grayBackground conversionInfo:info];
    const float transparent[] = {0.5f, 0.25f, 0.75f, 0};
    checkProfilePixels(kernel, queue, testTexture(device, MTLPixelFormatRGBA32Float, 1),
                       testTexture(device, MTLPixelFormatRG32Float, 1), transparent, sizeof(transparent), out, 2 * sizeof(float));
    CHECK(out[0] == 0.75f && out[1] == 1, "gray destination reads a one-component background and writes alpha to G");
    [kernel release];
    CFRelease(info);
    CGColorSpaceRelease(gray);
}

int main(void) {
#if !__OBJC2__
    // MetalPerformanceShaders has no kernels without the modern runtime: its classes refuse every message there.
    puts("SKIP: no MetalPerformanceShaders kernels on this architecture");
    return 77;
#endif
    @autoreleasepool {
        if (!dlopen("/System/Library/Frameworks/MetalPerformanceShaders.framework/Versions/A/MetalPerformanceShaders", RTLD_NOW)) {
            puts("FAIL load MetalPerformanceShaders");
            return 2;
        }
        Class cls = NSClassFromString(@"MPSImageConversion");
        Class unaryCls = NSClassFromString(@"MPSUnaryImageKernel");
        CHECK(cls != Nil && unaryCls != Nil && class_getSuperclass(cls) == unaryCls, "MPSImageConversion superclass");

        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        BOOL createdMock = NO;
        if (!device) {
            device = (id<MTLDevice>)[[TestMockDevice alloc] init];
            createdMock = YES;
        }
        id<MTLDevice> altDevice = (id<MTLDevice>)[[TestMockDevice alloc] init];

        id<MTLDevice> nilDevice = nil;
        CHECK([[cls alloc] initWithDevice:nilDevice srcAlpha:MPSAlphaTypeNonPremultiplied
                                destAlpha:MPSAlphaTypePremultiplied backgroundColor:NULL conversionInfo:NULL] == nil,
              "nil device returns nil");

        MPSImageConversion *defConv = [[cls alloc] initWithDevice:device];
        CHECK(defConv && defConv.sourceAlpha == MPSAlphaTypeAlphaIsOne &&
              defConv.destinationAlpha == MPSAlphaTypeAlphaIsOne && defConv.device == device,
              "default initWithDevice: defaults");
        [defConv release];

        MPSImageConversion *nilConv = [[cls alloc] initWithDevice:device
                                                         srcAlpha:MPSAlphaTypeNonPremultiplied
                                                        destAlpha:MPSAlphaTypePremultiplied
                                                  backgroundColor:NULL conversionInfo:NULL];
        nilConv.clipRect = MTLRegionMake2D(1, 2, 3, 4);
        nilConv.offset = (MPSOffset){ 5, 6, 0 };
        nilConv.edgeMode = MPSImageEdgeModeClamp;
        nilConv.label = @"conv-label";
        MPSImageConversion *nilCopy = [nilConv copy];
        CHECK(nilCopy && nilCopy != nilConv && nilCopy.device == device &&
              nilCopy.sourceAlpha == MPSAlphaTypeNonPremultiplied &&
              nilCopy.destinationAlpha == MPSAlphaTypePremultiplied &&
              nilCopy.clipRect.origin.x == 1 && nilCopy.clipRect.size.height == 4 &&
              nilCopy.offset.x == 5 && nilCopy.offset.y == 6 &&
              nilCopy.edgeMode == MPSImageEdgeModeClamp &&
              [nilCopy.label isEqualToString:@"conv-label"], "copyWithZone: preserves properties");
        nilConv.label = @"mutated";
        CHECK([nilCopy.label isEqualToString:@"conv-label"], "copyWithZone: independent label");
        [nilCopy release];
        [nilConv release];

        CGFloat *bg = malloc(3 * sizeof(CGFloat));
        bg[0] = 0.25; bg[1] = 0.5; bg[2] = 0.75;
        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGColorSpaceRef linear = CGColorSpaceCreateWithName(kCGColorSpaceLinearSRGB);
        NSUInteger sourceBaseline = [(id)srgb retainCount], destBaseline = [(id)linear retainCount];
        CGColorConversionInfoRef info = CGColorConversionInfoCreate(srgb, linear);
        CHECK(info != NULL, "color conversion info created");
        MPSImageConversion *fullConv = [[cls alloc] initWithDevice:device
                                                          srcAlpha:MPSAlphaTypePremultiplied
                                                         destAlpha:MPSAlphaTypeAlphaIsOne
                                                   backgroundColor:bg
                                                    conversionInfo:info];
        free(bg);
        fullConv.clipRect = MTLRegionMake2D(0, 0, 8, 8);
        fullConv.offset = (MPSOffset){ -1, 2, 0 };
        fullConv.edgeMode = MPSImageEdgeModeClamp;
        fullConv.label = @"full-label";
        CHECK(fullConv && CFGetRetainCount(info) == 2 &&
              fullConv.sourceAlpha == MPSAlphaTypePremultiplied &&
              fullConv.destinationAlpha == MPSAlphaTypeAlphaIsOne, "conversionInfo retained");

        MPSImageConversion *altCopy = [fullConv copyWithZone:NULL device:altDevice];
        CHECK(altCopy && altCopy != fullConv && altCopy.device == altDevice &&
              altCopy.sourceAlpha == MPSAlphaTypePremultiplied &&
              altCopy.destinationAlpha == MPSAlphaTypeAlphaIsOne &&
              altCopy.clipRect.size.width == 8 && altCopy.offset.x == -1 &&
              altCopy.edgeMode == MPSImageEdgeModeClamp &&
              [altCopy.label isEqualToString:@"full-label"] &&
              CFGetRetainCount(info) == 3, "copyWithZone:device: preserves properties and retains conversionInfo");

        TestMockCommandBuffer *mockCmd = [[[TestMockCommandBuffer alloc] init] autorelease];
        mockCmd.device = device;
        TestMockTexture *mockSrc = [[[TestMockTexture alloc] init] autorelease];
        mockSrc.device = device; mockSrc.textureType = MTLTextureType2D; mockSrc.width = 4; mockSrc.height = 4;

        BOOL raisedSameTex = NO;
        @try {
            [fullConv encodeToCommandBuffer:(id<MTLCommandBuffer>)mockCmd
                              sourceTexture:(id<MTLTexture>)mockSrc
                         destinationTexture:(id<MTLTexture>)mockSrc];
        } @catch (NSException *e) {
            raisedSameTex = [[e name] isEqualToString:NSInvalidArgumentException];
        }
        CHECK(raisedSameTex, "src == dst raises NSInvalidArgumentException");

        [fullConv release];
        CHECK(CFGetRetainCount(info) == 2, "copy keeps conversionInfo alive after original dealloc");
        [altCopy release];
        CHECK(CFGetRetainCount(info) == 1, "dealloc releases conversionInfo");
        CFRelease(info);
        CHECK([(id)srgb retainCount] == sourceBaseline && [(id)linear retainCount] == destBaseline,
              "last info release balances both spaces");

        info = CGColorConversionInfoCreate(srgb, NULL);
        MPSImageConversion *incomplete = [[cls alloc] initWithDevice:device srcAlpha:MPSAlphaTypeAlphaIsOne
            destAlpha:MPSAlphaTypeAlphaIsOne backgroundColor:NULL conversionInfo:info];
        CHECK(incomplete == nil && CFGetRetainCount(info) == 1, "missing destination returns nil without retaining the info");
        [incomplete release];
        CFRelease(info);
        CHECK([(id)srgb retainCount] == sourceBaseline, "failed init balances space ownership");

        BOOL raisedInvalid = NO;
        @try {
            [[cls alloc] initWithDevice:device srcAlpha:(MPSAlphaType)99 destAlpha:MPSAlphaTypeAlphaIsOne
                        backgroundColor:NULL conversionInfo:NULL];
        } @catch (NSException *e) {
            raisedInvalid = [[e name] isEqualToString:NSInvalidArgumentException];
        }
        CHECK(raisedInvalid, "invalid MPSAlphaType raises");

        BOOL raisedEncode = NO;
        @try {
            id<MTLCommandBuffer> nilCmd = nil;
            id<MTLTexture> nilTex = nil;
            MPSImageConversion *encConv = [[[cls alloc] initWithDevice:device] autorelease];
            [encConv encodeToCommandBuffer:nilCmd sourceTexture:nilTex destinationTexture:nilTex];
        } @catch (NSException *e) {
            raisedEncode = [[e name] isEqualToString:NSInvalidArgumentException];
        }
        CHECK(raisedEncode, "nil encodeToCommandBuffer: raises");

        if (!createdMock) {
            testGPUEncode(device);
            testProfilePixels(device, srgb, linear);
        }
        CGColorSpaceRelease(linear);
        CGColorSpaceRelease(srgb);
        [(id)altDevice release];
        if (createdMock) {
            [(id)device release];
        }
        printf("%s MPSImageConversion (%s device)\n", failures ? "FAIL" : "PASS",
               createdMock ? "mock" : "metal");
        return failures != 0;
    }
}
