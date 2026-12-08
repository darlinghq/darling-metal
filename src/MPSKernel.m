// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>

@implementation MPSKernel
- (id)copyWithZone:(NSZone *)zone {
    return [self retain];
}
@end

@implementation MPSUnaryImageKernel
MTL_UNSUPPORTED_CLASS
@end

// No image kernel here has an implementation, and a blur that quietly leaves its destination
// texture untouched is indistinguishable from a working one, so refuse any use of it.
@implementation MPSImageGaussianBlur
MTL_UNSUPPORTED_CLASS
@end

// MPSImageHistogram is public API (initWithDevice:histogramInfo:, histogramSizeForSourceFormat:,
// encodeToCommandBuffer:sourceTexture:histogram:histogramOffset:). Applications such as GoPro Player
// link it without necessarily calling it, so the class has to exist; there is no histogram kernel behind
// it, and returning an all-zero histogram would pass for a dark image. Every entry point raises, and the
// selectors that are not declared here fall through to MTL_UNSUPPORTED_CLASS.
@interface MPSImageHistogram : MPSKernel
- (instancetype)initWithDevice:(id)device histogramInfo:(const void*)histogramInfo;
- (size_t)histogramSizeForSourceFormat:(NSUInteger)sourceFormat;
- (void)encodeToCommandBuffer:(id)commandBuffer sourceTexture:(id)source histogram:(id)histogram histogramOffset:(NSUInteger)histogramOffset;
@end

static void MPSImageHistogramUnsupported(const char* selector) {
    [NSException raise: NSGenericException
                format: @"MPSImageHistogram -%s is not implemented in Darling (no histogram kernel); "
                         "refusing to return an empty histogram", selector];
}

@implementation MPSImageHistogram
MTL_UNSUPPORTED_CLASS

- (instancetype)initWithDevice:(id)device histogramInfo:(const void*)histogramInfo {
    MPSImageHistogramUnsupported("initWithDevice:histogramInfo:");
    return nil;
}

- (size_t)histogramSizeForSourceFormat:(NSUInteger)sourceFormat {
    MPSImageHistogramUnsupported("histogramSizeForSourceFormat:");
    return 0;
}

- (void)encodeToCommandBuffer:(id)commandBuffer sourceTexture:(id)source histogram:(id)histogram histogramOffset:(NSUInteger)histogramOffset {
    MPSImageHistogramUnsupported("encodeToCommandBuffer:sourceTexture:histogram:histogramOffset:");
}
@end

@interface MPSImage : NSObject
@end

@implementation MPSImage
@end

@interface MPSMatrix : NSObject
@end

@implementation MPSMatrix
@end

@interface MPSGraph : NSObject
+ (instancetype)graph;
@end

@implementation MPSGraph
+ (instancetype)graph {
    return [[[self alloc] init] autorelease];
}
@end

BOOL MPSSupportsMTLDevice(id device) {
    return NO;
}
