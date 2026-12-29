// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import "MPSCNNInternal.h"
#import "MPSCNNImageOperationTypes.h"

#if __OBJC2__
static inline MTLRegion CNNIntersectImage(MTLRegion r, MPSImage *image) {
    r.origin.x = MIN(r.origin.x, image.width);
    r.origin.y = MIN(r.origin.y, image.height);
    r.origin.z = MIN(r.origin.z, image.numberOfImages);
    r.size.width = MIN(r.size.width, image.width - r.origin.x);
    r.size.height = MIN(r.size.height, image.height - r.origin.y);
    r.size.depth = MIN(r.size.depth, image.numberOfImages - r.origin.z);
    return r;
}

static inline MPSImageDescriptor *CNNImageShape(MPSImage *source, NSUInteger width, NSUInteger height,
                                               NSUInteger channels, NSUInteger count) {
    return [MPSImageDescriptor imageDescriptorWithChannelFormat:source.featureChannelFormat
        width:width height:height featureChannels:channels numberOfImages:count
        usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
}

static inline id<MTLBuffer> CNNSharedBuffer(id<MTLDevice> device, NSUInteger length) {
    id<MTLBuffer> buffer = [[device newBufferWithLength:length options:MTLResourceStorageModeShared] autorelease];
    CNNRequire(buffer != nil, @"Could not allocate a CNN buffer");
    return buffer;
}

#define CNN_INIT_DEVICE \
- (instancetype)initWithDevice:(id<MTLDevice>)device { return [super initWithDevice:device]; }

#define CNN_INIT_DECODER \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    return [super initWithCoder:coder device:device]; \
}
#define CNN_INHERIT_INITIALIZERS CNN_INIT_DEVICE CNN_INIT_DECODER

// The public base preserves the inherited geometry after constructing the copy.
#define CNN_COPY_CONFIG(type, field) \
- (instancetype)mpsNewCopyWithZone:(NSZone *)zone device:(id<MTLDevice>)device { \
    type *copy = [[[self class] allocWithZone:zone] initWithDevice:device]; \
    if (copy) copy->field = field; \
    return copy; \
}

#define CNN_CODER_CONFIG(field, key) \
- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device { \
    if ((self = [super initWithCoder:coder device:device])) { \
        NSData *bytes = [coder decodeObjectOfClass:[NSData class] forKey:key]; \
        CNNRequire(bytes.length == sizeof(field), @"Invalid CNN kernel archive"); \
        [bytes getBytes:&field length:sizeof(field)]; \
    } \
    return self; \
} \
- (void)encodeWithCoder:(NSCoder *)coder { \
    [super encodeWithCoder:coder]; \
    [coder encodeObject:[NSData dataWithBytes:&field length:sizeof(field)] forKey:key]; \
}
#endif
