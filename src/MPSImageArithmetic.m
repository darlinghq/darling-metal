// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#include <float.h>
#include <stdint.h>
#import "MPSImageInternal.h"

#if __OBJC2__

// Keep the members scalar so the Objective-C and MSL layouts agree.
typedef struct {
    float primaryScale, secondaryScale, bias, minimum, maximum;
    int32_t primaryX, primaryY, secondaryX, secondaryY;
    uint32_t primaryStrideX, primaryStrideY, secondaryStrideX, secondaryStrideY;
    uint32_t width, height, originX, originY;
    uint32_t primaryClamp, secondaryClamp;
} MPSArithmeticPass;

static NSString *const arithmeticShader =
    @"#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct ArithmeticPass {\n"
    "    float primaryScale, secondaryScale, bias, minimum, maximum;\n"
    "    int primaryX, primaryY, secondaryX, secondaryY;\n"
    "    uint primaryStrideX, primaryStrideY, secondaryStrideX, secondaryStrideY;\n"
    "    uint width, height, originX, originY, primaryClamp, secondaryClamp;\n"
    "};\n"
    "static float4 fetch(texture2d<float, access::read> src, int x, int y, uint clampEdge) {\n"
    "    int lastX = int(src.get_width()) - 1, lastY = int(src.get_height()) - 1;\n"
    "    if (!clampEdge && (x < 0 || y < 0 || x > lastX || y > lastY)) return float4(0.0f);\n"
    "    return src.read(uint2(uint(clamp(x, 0, lastX)), uint(clamp(y, 0, lastY))));\n"
    "}\n"
    "kernel void addImages(texture2d<float, access::read> primary [[texture(0)]],\n"
    "                      texture2d<float, access::read> secondary [[texture(1)]],\n"
    "                      texture2d<float, access::write> dst [[texture(2)]],\n"
    "                      constant ArithmeticPass& p [[buffer(0)]],\n"
    "                      uint2 gid [[thread_position_in_grid]]) {\n"
    "    if (gid.x >= p.width || gid.y >= p.height) return;\n"
    "    float4 a = fetch(primary, p.primaryX + int(gid.x * p.primaryStrideX),\n"
    "                     p.primaryY + int(gid.y * p.primaryStrideY), p.primaryClamp);\n"
    "    float4 b = fetch(secondary, p.secondaryX + int(gid.x * p.secondaryStrideX),\n"
    "                     p.secondaryY + int(gid.y * p.secondaryStrideY), p.secondaryClamp);\n"
    "    float4 sum = p.primaryScale * a + p.secondaryScale * b + float4(p.bias);\n"
    "    dst.write(clamp(sum, float4(p.minimum), float4(p.maximum)), gid + uint2(p.originX, p.originY));\n"
    "}\n";

// The source pixels read for the clip rectangle of a destination of the given size, stepping by the stride.
static MPSRegion sourceRegion(MTLRegion clip, MTLSize destination, MPSOffset offset, MTLSize stride) {
    const NSUInteger width = clip.origin.x < destination.width ? MIN(clip.size.width, destination.width - clip.origin.x) : 0;
    const NSUInteger height = clip.origin.y < destination.height ? MIN(clip.size.height, destination.height - clip.origin.y) : 0;
    const BOOL empty = !width || !height;
    return (MPSRegion){
        .origin = { (double)offset.x, (double)offset.y, (double)offset.z },
        .size = {
            empty ? 0 : (double)((width - 1) * stride.width + 1),
            empty ? 0 : (double)((height - 1) * stride.height + 1),
            empty ? 0 : 1,
        },
    };
}

@implementation MPSBinaryImageKernel

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _clipRect = MPSRectNoClip;
    }
    return self;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSBinaryImageKernel *copy = [super copyWithZone:zone device:device];
    copy.primaryOffset = _primaryOffset;
    copy.secondaryOffset = _secondaryOffset;
    copy.primaryEdgeMode = _primaryEdgeMode;
    copy.secondaryEdgeMode = _secondaryEdgeMode;
    copy.clipRect = _clipRect;
    return copy;
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    [self doesNotRecognizeSelector:_cmd];
}

- (MPSRegion)primarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(_clipRect, destinationSize, _primaryOffset, MTLSizeMake(1, 1, 1));
}

- (MPSRegion)secondarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(_clipRect, destinationSize, _secondaryOffset, MTLSizeMake(1, 1, 1));
}

// The kernels do not work within one texture, so they are in place only through the copy allocator,
// which hands over a retained texture that replaces the original one.
- (BOOL)encodeInPlace:(id<MTLTexture> *)texture other:(id<MTLTexture>)other primary:(BOOL)primary
        commandBuffer:(id<MTLCommandBuffer>)commandBuffer allocator:(MPSCopyAllocator)copyAllocator {
    if (!texture || !*texture || !copyAllocator) {
        return NO;
    }
    id<MTLTexture> original = *texture;
    id<MTLTexture> result = copyAllocator(self, commandBuffer, original);
    if (!result) {
        return NO;
    }
    @try {
        [self encodeToCommandBuffer:commandBuffer primaryTexture:primary ? original : other
                   secondaryTexture:primary ? other : original destinationTexture:result];
    } @catch (id exception) {
        [result release];
        @throw;
    }
    MPSImageKeepAlive(commandBuffer, @[original]);
    [original release];
    *texture = result;
    return YES;
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
        inPlacePrimaryTexture:(id<MTLTexture> *)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    return [self encodeInPlace:primaryTexture other:secondaryTexture primary:YES
                 commandBuffer:commandBuffer allocator:copyAllocator];
}

- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
      inPlaceSecondaryTexture:(id<MTLTexture> *)secondaryTexture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    return [self encodeInPlace:secondaryTexture other:primaryTexture primary:NO
                 commandBuffer:commandBuffer allocator:copyAllocator];
}

@end

@implementation MPSImageArithmetic

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        // GUESS: the documentation gives no defaults; these leave a plain sum unchanged.
        _primaryScale = 1.0f;
        _secondaryScale = 1.0f;
        _minimumValue = -FLT_MAX;
        _maximumValue = FLT_MAX;
        _primaryStrideInPixels = MTLSizeMake(1, 1, 1);
        _secondaryStrideInPixels = MTLSizeMake(1, 1, 1);
    }
    return self;
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSImageArithmetic *copy = [super copyWithZone:zone device:device];
    copy.primaryScale = _primaryScale;
    copy.secondaryScale = _secondaryScale;
    copy.bias = _bias;
    copy.minimumValue = _minimumValue;
    copy.maximumValue = _maximumValue;
    copy.primaryStrideInPixels = _primaryStrideInPixels;
    copy.secondaryStrideInPixels = _secondaryStrideInPixels;
    return copy;
}

- (MPSRegion)primarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(self.clipRect, destinationSize, self.primaryOffset, _primaryStrideInPixels);
}

- (MPSRegion)secondarySourceRegionForDestinationSize:(MTLSize)destinationSize {
    return sourceRegion(self.clipRect, destinationSize, self.secondaryOffset, _secondaryStrideInPixels);
}

@end

@implementation MPSImageAdd {
    id<MTLComputePipelineState> _pipeline;
}

- (void)dealloc {
    [_pipeline release];
    [super dealloc];
}

- (id<MTLComputePipelineState>)pipeline {
    @synchronized (self) {
        if (!_pipeline) {
            _pipeline = MPSImageNewPipeline(self.device, arithmeticShader, @"addImages");
        }
        return _pipeline;
    }
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               primaryTexture:(id<MTLTexture>)primaryTexture
             secondaryTexture:(id<MTLTexture>)secondaryTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    const id<MTLTexture> textures[] = { primaryTexture, secondaryTexture, destinationTexture };
    MPSImageCheckTextures(self, commandBuffer, textures, 2, 3);
    MTLRegion clip;
    if (!MPSImageClip(self.clipRect, destinationTexture, &clip)) {
        return;
    }
    // GUESS: a stride is the step through the source per destination pixel, and 0 repeats one row or column.
    const MTLSize first = self.primaryStrideInPixels, second = self.secondaryStrideInPixels;
    const MPSArithmeticPass pass = {
        .primaryScale = self.primaryScale,
        .secondaryScale = self.secondaryScale,
        .bias = self.bias,
        .minimum = self.minimumValue,
        .maximum = self.maximumValue,
        .primaryX = MPSImageShaderOffset(self.primaryOffset.x),
        .primaryY = MPSImageShaderOffset(self.primaryOffset.y),
        .secondaryX = MPSImageShaderOffset(self.secondaryOffset.x),
        .secondaryY = MPSImageShaderOffset(self.secondaryOffset.y),
        .primaryStrideX = (uint32_t)MIN(first.width, 1 << 15),
        .primaryStrideY = (uint32_t)MIN(first.height, 1 << 15),
        .secondaryStrideX = (uint32_t)MIN(second.width, 1 << 15),
        .secondaryStrideY = (uint32_t)MIN(second.height, 1 << 15),
        .width = (uint32_t)clip.size.width,
        .height = (uint32_t)clip.size.height,
        .originX = (uint32_t)clip.origin.x,
        .originY = (uint32_t)clip.origin.y,
        .primaryClamp = self.primaryEdgeMode == MPSImageEdgeModeClamp,
        .secondaryClamp = self.secondaryEdgeMode == MPSImageEdgeModeClamp,
    };
    MPSImageDispatch(commandBuffer, [self pipeline], textures, 3, &pass, sizeof(pass), nil,
                     clip.size.width, clip.size.height);
}

@end

#else

@implementation MPSBinaryImageKernel
MTL_UNSUPPORTED_CLASS
@dynamic primaryOffset, secondaryOffset, primaryEdgeMode, secondaryEdgeMode, clipRect;
@end

@implementation MPSImageArithmetic
MTL_UNSUPPORTED_CLASS
@dynamic primaryScale, secondaryScale, bias, minimumValue, maximumValue;
@dynamic primaryStrideInPixels, secondaryStrideInPixels;
@end

@implementation MPSImageAdd
MTL_UNSUPPORTED_CLASS
@end

#endif
