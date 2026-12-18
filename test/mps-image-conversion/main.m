// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, (msg)); failures++; } } while (0)

@interface TestMockDevice : NSObject
@end
@implementation TestMockDevice
@end

@interface TestMockCommandBuffer : NSObject
@property (nonatomic, assign) id<MTLDevice> device;
@end
@implementation TestMockCommandBuffer
@end

@interface TestMockTexture : NSObject
@property (nonatomic, assign) id<MTLDevice> device;
@property (nonatomic) MTLTextureType textureType;
@property (nonatomic) NSUInteger width;
@property (nonatomic) NSUInteger height;
@end
@implementation TestMockTexture
@end

static int trackerDeallocCount = 0;
@interface TestConversionInfoTracker : NSObject
@end
@implementation TestConversionInfoTracker
- (void)dealloc {
    trackerDeallocCount++;
    [super dealloc];
}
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

int main(void) {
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
        TestConversionInfoTracker *tracker = [[TestConversionInfoTracker alloc] init];
        trackerDeallocCount = 0;
        MPSImageConversion *fullConv = [[cls alloc] initWithDevice:device
                                                          srcAlpha:MPSAlphaTypePremultiplied
                                                         destAlpha:MPSAlphaTypeAlphaIsOne
                                                   backgroundColor:bg
                                                    conversionInfo:(CGColorConversionInfoRef)tracker];
        free(bg);
        [tracker release];
        fullConv.clipRect = MTLRegionMake2D(0, 0, 8, 8);
        fullConv.offset = (MPSOffset){ -1, 2, 0 };
        fullConv.edgeMode = MPSImageEdgeModeClamp;
        fullConv.label = @"full-label";
        CHECK(fullConv && trackerDeallocCount == 0 &&
              fullConv.sourceAlpha == MPSAlphaTypePremultiplied &&
              fullConv.destinationAlpha == MPSAlphaTypeAlphaIsOne, "conversionInfo retained");

        MPSImageConversion *altCopy = [fullConv copyWithZone:NULL device:altDevice];
        CHECK(altCopy && altCopy != fullConv && altCopy.device == altDevice &&
              altCopy.sourceAlpha == MPSAlphaTypePremultiplied &&
              altCopy.destinationAlpha == MPSAlphaTypeAlphaIsOne &&
              altCopy.clipRect.size.width == 8 && altCopy.offset.x == -1 &&
              altCopy.edgeMode == MPSImageEdgeModeClamp &&
              [altCopy.label isEqualToString:@"full-label"] &&
              trackerDeallocCount == 0, "copyWithZone:device: preserves properties and retains conversionInfo");

        TestMockCommandBuffer *mockCmd = [[[TestMockCommandBuffer alloc] init] autorelease];
        mockCmd.device = device;
        TestMockTexture *mockSrc = [[[TestMockTexture alloc] init] autorelease];
        mockSrc.device = device; mockSrc.textureType = MTLTextureType2D; mockSrc.width = 4; mockSrc.height = 4;
        TestMockTexture *mockDst = [[[TestMockTexture alloc] init] autorelease];
        mockDst.device = device; mockDst.textureType = MTLTextureType2D; mockDst.width = 4; mockDst.height = 4;

        BOOL raisedSameTex = NO;
        @try {
            [fullConv encodeToCommandBuffer:(id<MTLCommandBuffer>)mockCmd
                              sourceTexture:(id<MTLTexture>)mockSrc
                         destinationTexture:(id<MTLTexture>)mockSrc];
        } @catch (NSException *e) {
            raisedSameTex = [[e name] isEqualToString:NSInvalidArgumentException];
        }
        CHECK(raisedSameTex, "src == dst raises NSInvalidArgumentException");

        BOOL raisedConvInfo = NO;
        @try {
            [fullConv encodeToCommandBuffer:(id<MTLCommandBuffer>)mockCmd
                              sourceTexture:(id<MTLTexture>)mockSrc
                         destinationTexture:(id<MTLTexture>)mockDst];
        } @catch (NSException *e) {
            raisedConvInfo = [[e name] isEqualToString:NSGenericException];
        }
        CHECK(raisedConvInfo, "non-NULL conversionInfo encode raises NSGenericException");

        [fullConv release];
        CHECK(trackerDeallocCount == 0, "copy keeps conversionInfo alive after original dealloc");
        [altCopy release];
        CHECK(trackerDeallocCount == 1, "dealloc releases conversionInfo");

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
        }
        [(id)altDevice release];
        if (createdMock) {
            [(id)device release];
        }
        printf("%s MPSImageConversion (%s device)\n", failures ? "FAIL" : "PASS",
               createdMock ? "mock" : "metal");
        return failures != 0;
    }
}
