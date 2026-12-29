// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void requireResult(BOOL condition, NSString *message) {
    if (!condition) {
        fprintf(stderr, "%s\n", message.UTF8String);
        exit(1);
    }
}

static id<MTLTexture> texture(id<MTLDevice> device, NSUInteger width, NSUInteger height) {
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:width height:height mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    id<MTLTexture> result = [[device newTextureWithDescriptor:descriptor] autorelease];
    requireResult(result != nil, @"Couldn't allocate the test texture");
    return result;
}

static void scale(MPSImageScale *filter, id<MTLCommandQueue> queue, id<MTLTexture> source,
                  id<MTLTexture> destination, const uint8_t *expected) {
    uint8_t bytes[64];
    memset(bytes, 77, sizeof(bytes));
    MTLRegion region = MTLRegionMake2D(0, 0, destination.width, destination.height);
    [destination replaceRegion:region mipmapLevel:0 withBytes:bytes bytesPerRow:destination.width * 4];
    id<MTLCommandBuffer> command = [queue commandBufferWithUnretainedReferences];
    requireResult(command != nil, @"Couldn't create the test command buffer");
    [filter encodeToCommandBuffer:command sourceTexture:source destinationTexture:destination];
    [command commit];
    [command waitUntilCompleted];
    requireResult(command.status == MTLCommandBufferStatusCompleted,
          [NSString stringWithFormat:@"Scaling failed: %@", command.error]);
    [destination getBytes:bytes bytesPerRow:destination.width * 4 fromRegion:region mipmapLevel:0];
    for (NSUInteger i = 0; i < destination.width * destination.height; ++i) {
        requireResult(abs((int)bytes[4 * i] - expected[i]) <= 1,
              [NSString stringWithFormat:@"%@ pixel %lu: expected %u, got %u",
                                         filter.class, (unsigned long)i, expected[i], bytes[4 * i]]);
    }
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            fprintf(stderr, "No Metal device\n");
            return 77;
        }
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        id<MTLTexture> source = texture(device, 2, 2);
        id<MTLTexture> destination = texture(device, 4, 4);
        id<MTLTexture> small = texture(device, 1, 1);
        const uint8_t pixels[] = {16,16,16,255, 80,80,80,255, 144,144,144,255, 208,208,208,255};
        [source replaceRegion:MTLRegionMake2D(0, 0, 2, 2) mipmapLevel:0 withBytes:pixels bytesPerRow:8];

        MPSImageBilinearScale *bilinear = [[[MPSImageBilinearScale alloc] initWithDevice:device] autorelease];
        requireResult(bilinear.device == device && bilinear.scaleTransform == NULL, @"Invalid initial scaling state");
        bilinear.edgeMode = MPSImageEdgeModeClamp;
        const uint8_t upscaled[] = {16,32,64,80, 48,64,96,112, 112,128,160,176, 144,160,192,208};
        scale(bilinear, queue, source, destination, upscaled);
        const uint8_t average[] = {112};
        scale(bilinear, queue, source, small, average);

        // A clip that extends past the texture still uses the original clip origin.
        bilinear.clipRect = MTLRegionMake2D(2, 2, 4, 3);
        MPSScaleTransform transform = {1, 1, -1, 0};
        bilinear.scaleTransform = &transform;
        transform.translateX = 0;
        MPSImageScale *copy = [[bilinear copy] autorelease];
        bilinear.scaleTransform = NULL;
        requireResult(copy != bilinear && copy.scaleTransform && copy.scaleTransform->translateX == -1, @"Scaling transform was not copied");
        const uint8_t clipped[] = {77,77,77,77, 77,77,77,77, 77,77,80,80, 77,77,208,208};
        scale(copy, queue, source, destination, clipped);
        MPSImageScale *onDevice = [[copy copyWithZone:nil device:device] autorelease];
        requireResult(onDevice.scaleTransform && onDevice.scaleTransform->translateX == -1 &&
                      onDevice.edgeMode == MPSImageEdgeModeClamp && onDevice.clipRect.origin.x == 2 &&
                      onDevice.clipRect.size.height == 3 && onDevice.offset.x == copy.offset.x,
                      @"A copy for a device lost a property");
        copy.edgeMode = MPSImageEdgeModeZero;
        const uint8_t zeroPadded[] = {77,77,77,77, 77,77,77,77, 77,77,80,0, 77,77,208,0};
        scale(copy, queue, source, destination, zeroPadded);

        MPSImageLanczosScale *lanczos = [[[MPSImageLanczosScale alloc] initWithDevice:device] autorelease];
        lanczos.edgeMode = MPSImageEdgeModeClamp;
        scale(lanczos, queue, source, small, average);
        // Radius-three Lanczos overshoots near this image's edges. Bilinear never does.
        const uint8_t lanczosUpscaled[] = {0,16,53,73, 36,56,93,114, 110,131,168,188, 151,171,208,228};
        scale(lanczos, queue, source, destination, lanczosUpscaled);
        id<MTLTexture> sameSize = texture(device, 2, 2);
        const uint8_t identity[] = {16,80,144,208};
        scale(lanczos, queue, source, sameSize, identity);
    }
    puts("MPS image scaling passed");
    return 0;
}
