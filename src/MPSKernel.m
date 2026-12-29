// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <Metal/stubs.h>
#import <Metal/MTLDeviceStorageCapabilities.h>
#import "MPSImageInternal.h"
#import <objc/runtime.h>

#if __OBJC2__
// Why the kernels cannot run on a device, or nil when they can
static NSString *missingDeviceFeature(id<MTLDevice> device) {
    id<MTLDeviceStorageCapabilities> capabilities = (id<MTLDeviceStorageCapabilities>)device;
    if ([(id)device respondsToSelector:@selector(_supportsShaderByteAddressing)] && ![capabilities _supportsShaderByteAddressing]) {
        NSString *feature = [(id)device respondsToSelector:@selector(_missingMPSShaderFeature)] ? [capabilities _missingMPSShaderFeature] : nil;
        return feature ?: @"shader byte addressing";
    }
    if ([(id)device respondsToSelector:@selector(_missingMPSShaderFeature)]) {
        NSString *feature = [capabilities _missingMPSShaderFeature];
        if (feature) {
            return feature;
        }
    }
    if ([(id)device respondsToSelector:@selector(_supportsReadWritePixelFormat:)]) {
        const MTLPixelFormat formats[] = {
            MTLPixelFormatR8Unorm, MTLPixelFormatRG8Unorm, MTLPixelFormatRGBA8Unorm,
            MTLPixelFormatR16Unorm, MTLPixelFormatRG16Unorm, MTLPixelFormatRGBA16Unorm,
            MTLPixelFormatR16Float, MTLPixelFormatRG16Float, MTLPixelFormatRGBA16Float,
            MTLPixelFormatR32Float, MTLPixelFormatRG32Float, MTLPixelFormatRGBA32Float,
        };
        for (NSUInteger i = 0; i < sizeof(formats) / sizeof(*formats); ++i) {
            if (![capabilities _supportsReadWritePixelFormat:formats[i]]) {
                return [NSString stringWithFormat:@"read-write access to textures of pixel format %lu", (unsigned long)formats[i]];
            }
        }
    }
    return nil;
}

// The answer does not change during the device's life, and every new kernel asks.
static NSString *cachedMissingDeviceFeature(id<MTLDevice> device) {
    static const char key;
    id result = objc_getAssociatedObject(device, &key);
    if (!result) {
        result = missingDeviceFeature(device) ?: (id)[NSNull null];
        objc_setAssociatedObject(device, &key, result, OBJC_ASSOCIATION_RETAIN);
    }
    return result == [NSNull null] ? nil : result;
}
#endif

BOOL MPSSupportsMTLDevice(id<MTLDevice> device) {
#if __OBJC2__
    return device && !cachedMissingDeviceFeature(device);
#else
    return NO;
#endif
}

id<MTLDevice> MPSGetPreferredDevice(MPSDeviceOptions options) {
    if (!options) {
        id<MTLDevice> defaultDevice = [(id)MTLCreateSystemDefaultDevice() autorelease];
        if (MPSSupportsMTLDevice(defaultDevice)) {
            return defaultDevice;
        }
    }
    NSArray *devices = MTLCopyAllDevices();
    id<MTLDevice> selected = nil;
    for (id<MTLDevice> device in devices) {
        if (!MPSSupportsMTLDevice(device) || ((options & MPSDeviceOptionsSkipRemovable) && device.removable)) {
            continue;
        }
        if (!selected || ((options & MPSDeviceOptionsLowPower) && device.lowPower && !selected.lowPower)) {
            selected = device;
        }
    }
    [selected retain];
    [devices release];
    return [selected autorelease];
}

@implementation MPSKernel

+ (BOOL)supportsSecureCoding {
    return YES;
}

#if __OBJC2__
- (instancetype)initWithDevice: (id<MTLDevice>)device {
    if (!MPSSupportsMTLDevice(device)) {
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        _device = [device retain];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)decoder {
    id<MTLDevice> device = [decoder conformsToProtocol:@protocol(MPSDeviceProvider)] ?
        [(id<MPSDeviceProvider>)decoder mpsMTLDevice] : [(id)MTLCreateSystemDefaultDevice() autorelease];
    if (!device) {
        [decoder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderValueNotFoundError
                                               userInfo:@{NSLocalizedDescriptionKey:@"MPS decoding requires a Metal device"}]];
        [self release];
        return nil;
    }
    return [self initWithCoder:decoder device:device];
}

- (instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device {
    if (!MPSSupportsMTLDevice(device)) {
        NSString *feature = device ? cachedMissingDeviceFeature(device) : @"a Metal device";
        [decoder failWithError:[NSError errorWithDomain:NSCocoaErrorDomain code:NSCoderValueNotFoundError
            userInfo:@{NSLocalizedDescriptionKey:[NSString stringWithFormat:@"MPS decoding requires %@", feature]}]];
        [self release];
        return nil;
    }
    if ((self = [super init])) {
        if (!decoder.allowsKeyedCoding || !device) {
            [self release];
            [NSException raise:NSInvalidArgumentException format:@"MPS kernels require keyed coding and a Metal device"];
        }
        _device = [device retain];
        // These keys define Darling's archive format.
        _options = (MPSKernelOptions)[decoder decodeInt64ForKey:@"options"];
        _label = [[decoder decodeObjectOfClass:[NSString class] forKey:@"label"] copy];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) {
        [NSException raise:NSInvalidArgumentException format:@"MPS kernels require keyed coding"];
    }
    [coder encodeInt64:(int64_t)self.options forKey:@"options"];
    [coder encodeObject:self.label forKey:@"label"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSKernel *copy = [[[self class] allocWithZone:zone] initWithDevice:device ?: self.device];
    if (copy) {
        copy.label = self.label;
        copy.options = self.options;
    }
    return copy;
}

- (id)copyWithZone:(NSZone *)zone {
    return [self copyWithZone:zone device:self.device];
}

- (void)dealloc {
    [_device release];
    [_label release];
    [super dealloc];
}
#else
MTL_UNSUPPORTED_CLASS

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    [self release];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)decoder {
    [self release];
    return nil;
}

- (instancetype)initWithCoder:(NSCoder *)decoder device:(id<MTLDevice>)device {
    [self release];
    return nil;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [NSException raise:NSGenericException format:@"MPS kernels require a 64-bit Metal device"];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [self retain];
}

- (id)copyWithZone:(NSZone *)zone {
    return [self retain];
}
#endif
@end

@implementation MPSUnaryImageKernel
MTL_UNSUPPORTED_CLASS

#if __OBJC2__
- (instancetype)initWithDevice: (id<MTLDevice>)device {
    if ((self = [super initWithDevice:device])) {
        _clipRect = MPSRectNoClip;
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder device:(id<MTLDevice>)device {
    if ((self = [super initWithCoder:coder device:device])) {
        _clipRect = MPSImageDecodeClip(coder);
        _offset = MPSImageDecodeOffset(coder, @"offset");
        _edgeMode = (MPSImageEdgeMode)[coder decodeInt64ForKey:@"edgeMode"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    MPSImageEncodeClip(coder, _clipRect);
    MPSImageEncodeOffset(coder, _offset, @"offset");
    [coder encodeInt64:(int64_t)_edgeMode forKey:@"edgeMode"];
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceTexture:(id<MTLTexture>)sourceTexture
           destinationTexture:(id<MTLTexture>)destinationTexture {
    [NSException raise:NSGenericException format:@"%@ requires a concrete unary image kernel", self.class];
}

- (MPSRegion)sourceRegionForDestinationSize:(MTLSize)destinationSize {
    return MPSImageSourceRegion(_clipRect, destinationSize, _offset);
}

- (void)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer sourceImage:(MPSImage *)sourceImage
            destinationImage:(MPSImage *)destinationImage {
    if (_offset.z) {
        [NSException raise:NSGenericException format:@"This MPS texture kernel does not sample across feature slices"];
    }
    if (!sourceImage || !destinationImage) {
        [NSException raise:NSInvalidArgumentException format:@"The MPS unary image kernel requires two images"];
    }
    MPSUnaryImageKernel *planeKernel = self;
    if (_clipRect.origin.z) {
        planeKernel = [[self copy] autorelease];
        planeKernel.clipRect = MTLRegionMake2D(_clipRect.origin.x, _clipRect.origin.y, _clipRect.size.width, _clipRect.size.height);
    }
    BOOL debugGroup = (self.options & MPSKernelOptionsInsertDebugGroups) != 0;
    if (debugGroup) {
        [commandBuffer pushDebugGroup:self.label ?: NSStringFromClass(self.class)];
    }
    @try {
        MPSImageEncodePlanes(self, commandBuffer, @[sourceImage], destinationImage, _clipRect,
            ^(NSArray *inputs, id<MTLTexture> output) {
                [planeKernel encodeToCommandBuffer:commandBuffer sourceTexture:[inputs objectAtIndex:0] destinationTexture:output];
            });
    } @finally {
        if (debugGroup) {
            [commandBuffer popDebugGroup];
        }
    }
}

- (instancetype)newKernelWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    return [[[self class] allocWithZone:zone] initWithDevice:device];
}

- (instancetype)copyWithZone:(NSZone *)zone device:(id<MTLDevice>)device {
    MPSUnaryImageKernel *copy = [self newKernelWithZone:zone device:device ?: self.device];
    copy.clipRect = self.clipRect;
    copy.offset = self.offset;
    copy.edgeMode = self.edgeMode;
    copy.label = self.label;
    copy.options = self.options;
    return copy;
}

// In place only through the copy allocator, which hands over a retained replacement texture.
- (BOOL)encodeToCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
               inPlaceTexture:(id<MTLTexture> *)texture
        fallbackCopyAllocator:(MPSCopyAllocator)copyAllocator {
    if (!texture || !*texture || !copyAllocator) {
        return NO;
    }
    id<MTLTexture> original = *texture;
    id<MTLTexture> result = copyAllocator(self, commandBuffer, original);
    if (!result) {
        return NO;
    }
    @try {
        [self encodeToCommandBuffer:commandBuffer sourceTexture:original destinationTexture:result];
    } @catch (id exception) {
        [result release];
        @throw;
    }
    MPSImageKeepAlive(commandBuffer, @[original]);
    [original release];
    *texture = result;
    return YES;
}
#endif
@end
