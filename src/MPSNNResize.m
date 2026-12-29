// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNImageOperations.h"

#if __OBJC2__
static NSString *const shader = @
#include "mps/cnn-image.metal.inc"
#include "mps/cnn-output.metal.inc"
#include "mps/cnn-geometry.metal.inc"
;

typedef struct {
    uint32_t width, height, corners;
} ResizeShape;

static ResizeShape checkedShape(NSUInteger width, NSUInteger height, BOOL corners) {
    CNNRequire(width && height, @"Resize dimensions must be positive");
    return (ResizeShape){CNNSize(width), CNNSize(height), corners};
}

static void resize(MPSCNNKernel *kernel, id<MTLCommandBuffer> cb, NSArray<MPSImage *> *images, MPSImage *dst,
                   ResizeShape shape, NSData *boxes) {
    MPSImage *src = images[0];
    CNNGeometryPass p = {0};
    p.dst = CNNOutput(kernel, dst, [kernel mpsOutputChannels:images]);
    p.dst.width = MIN(p.dst.width, shape.width);
    p.dst.height = MIN(p.dst.height, shape.height);
    CNNSource geometry = *[kernel mpsSourceAtIndex:0];
    geometry.edge = MPSImageEdgeModeClamp;
    p.width = shape.width;
    p.height = shape.height;
    p.corners = shape.corners;
    id<MTLBuffer> data = nil;
    if (boxes) {
        p.regions = CNNSize(boxes.length / (4 * sizeof(float)));
        p.imageBase = p.dst.image;
        NSUInteger count = MPSCheckedMultiply(src.numberOfImages, p.regions);
        p.dst.count = MIN(p.dst.count, count > p.dst.image ? count - p.dst.image : 0);
        if (!p.dst.count) return;
        p.src = CNNImage(src, geometry, 1 + (p.dst.image + p.dst.count - 1) / p.regions);
        p.operation = 4;
        data = CNNSharedBuffer(kernel.device, boxes.length);
        memcpy(data.contents, boxes.bytes, boxes.length);
    } else {
        p.src = CNNImage(src, geometry, p.dst.count);
        p.operation = 3;
        data = CNNSharedBuffer(kernel.device, sizeof(float));
    }
    CNNDispatch(kernel, cb, shader, @"cnnGeometry", images, dst, &p, sizeof(p), @[data], NULL, CNNGrid(p.dst));
}

#define RESIZE_SHAPE \
- (NSUInteger)resizeWidth { return _shape.width; } \
- (NSUInteger)resizeHeight { return _shape.height; } \
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states { \
    MPSImage *src = images[0]; \
    self.offset = (MPSOffset){0, 0, 0}; \
    return CNNImageShape(src, _shape.width, _shape.height, \
        MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:images]), \
        MPSCheckedMultiply(src.numberOfImages, self.mpsRegionCount)); \
}
#endif

@implementation MPSNNResizeBilinear {
#if __OBJC2__
    ResizeShape _shape;
#endif
}
#if __OBJC2__
RESIZE_SHAPE
- (NSUInteger)mpsRegionCount { return 1; }
- (BOOL)alignCorners { return _shape.corners != 0; }
- (instancetype)initWithDevice:(id<MTLDevice>)device resizeWidth:(NSUInteger)width resizeHeight:(NSUInteger)height alignCorners:(BOOL)corners {
    if ((self = [super initWithDevice:device])) _shape = checkedShape(width, height, corners);
    return self;
}
CNN_CODER_CONFIG(_shape, @"resizeShape")
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device resizeWidth:self.resizeWidth
        resizeHeight:self.resizeHeight alignCorners:self.alignCorners];
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    resize(self, cb, images, dst, _shape, nil);
}
#endif
@end

@implementation MPSNNCropAndResizeBilinear {
#if __OBJC2__
    ResizeShape _shape;
    NSData *_regions, *_boxes;
#endif
}
#if __OBJC2__
RESIZE_SHAPE
- (NSUInteger)mpsRegionCount { return self.numberOfRegions; }
- (NSUInteger)numberOfRegions { return _regions.length / sizeof(MPSRegion); }
- (const MPSRegion *)regions { return _regions.bytes; }
- (void)mpsSetRegions:(NSData *)regions {
    CNNRequire(regions.length && regions.length % sizeof(MPSRegion) == 0, @"Crop requires at least one valid region");
    const MPSRegion *r = regions.bytes;
    NSUInteger count = regions.length / sizeof(MPSRegion);
    NSMutableData *boxes = [NSMutableData dataWithLength:MPSCheckedMultiply(count, 4 * sizeof(float))];
    float *coordinates = boxes.mutableBytes;
    for (NSUInteger i = 0; i < count; ++i) {
        coordinates[4 * i] = r[i].origin.x;
        coordinates[4 * i + 1] = r[i].origin.y;
        coordinates[4 * i + 2] = r[i].size.width;
        coordinates[4 * i + 3] = r[i].size.height;
    }
    _regions = [regions copy];
    _boxes = [boxes copy];
}
- (instancetype)initWithDevice:(id<MTLDevice>)device resizeWidth:(NSUInteger)width resizeHeight:(NSUInteger)height
    numberOfRegions:(NSUInteger)count regions:(const MPSRegion *)regions {
    if ((self = [super initWithDevice:device])) {
        _shape = checkedShape(width, height, YES);
        CNNRequire(regions != NULL, @"Crop requires a region array");
        [self mpsSetRegions:[NSData dataWithBytes:regions length:MPSCheckedMultiply(count, sizeof(*regions))]];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _shape = checkedShape([coder decodeIntegerForKey:@"resizeWidth"], [coder decodeIntegerForKey:@"resizeHeight"], YES);
        [self mpsSetRegions:[coder decodeObjectOfClass:[NSData class] forKey:@"resizeRegions"]];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:self.resizeWidth forKey:@"resizeWidth"];
    [coder encodeInteger:self.resizeHeight forKey:@"resizeHeight"];
    [coder encodeObject:_regions forKey:@"resizeRegions"];
}
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device resizeWidth:self.resizeWidth
        resizeHeight:self.resizeHeight numberOfRegions:self.numberOfRegions regions:self.regions];
}
- (void)dealloc {
    [_regions release];
    [_boxes release];
    [super dealloc];
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    resize(self, cb, images, dst, _shape, _boxes);
}
#endif
@end

@implementation MPSNNGridSample
#if __OBJC2__
@synthesize useGridValueAsInputCoordinate = _useGridValueAsInputCoordinate;
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) _useGridValueAsInputCoordinate = YES;
    return self;
}
CNN_CODER_CONFIG(_useGridValueAsInputCoordinate, @"gridInputCoordinate")
CNN_COPY_CONFIG(MPSNNGridSample, _useGridValueAsInputCoordinate)
- (MPSImageDescriptor *)destinationImageDescriptorForSourceImages:(NSArray<MPSImage *> *)images sourceStates:(NSArray *)states {
    MPSImage *grid = images[1];
    self.primaryOffset = (MPSOffset){0, 0, 0};
    self.secondaryOffset = (MPSOffset){0, 0, 0};
    return CNNImageShape(images[0], grid.width, grid.height,
        MPSCheckedAdd(self.destinationFeatureChannelOffset, [self mpsOutputChannels:images]),
        MIN(images[0].numberOfImages, grid.numberOfImages));
}
- (void)mpsEncode:(id<MTLCommandBuffer>)cb images:(NSArray<MPSImage *> *)images state:(MPSState *)state destination:(MPSImage *)dst {
    CNNGeometryPass p = {0};
    p.dst = CNNOutput(self, dst, [self mpsOutputChannels:images]);
    p.src = CNNImage(images[0], *[self mpsSourceAtIndex:0], p.dst.count);
    p.other = CNNImage(images[1], *[self mpsSourceAtIndex:1], p.dst.count);
    CNNRequire(p.other.channels >= 2, @"Grid sampling requires x and y channels");
    p.corners = self.useGridValueAsInputCoordinate;
    CNNDispatch(self, cb, shader, @"cnnGridSample", images, dst, &p, sizeof(p), nil, NULL, CNNGrid(p.dst));
}
#endif
@end
