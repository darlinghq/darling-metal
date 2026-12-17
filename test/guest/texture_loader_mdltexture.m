// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MTKTextureLoader loads an MDLTexture: a 2D texture and a cube texture (six faces one under the other, as MDLTexture
// stores them), in shared and in private storage, with the top left or the bottom left origin, with generated mipmaps,
// three channels widened to four with an opaque alpha, and the texture it cannot load refused with an error. The
// expectations follow Apple's public documentation of MTKTextureLoader and MDLTexture.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalKit/MetalKit.h>
#import <ModelIO/ModelIO.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

enum { kFace = 4 };

// A cube of 4x4 faces: texel (x, y) of face f is (10 * (f + 1), y * 20 + x, 7, 255)
static MDLTexture *makeCube(void) {
    uint8_t texels[6 * kFace * kFace * 4];
    for (int f = 0; f < 6; f++) {
        for (int y = 0; y < kFace; y++) {
            for (int x = 0; x < kFace; x++) {
                uint8_t *p = texels + ((f * kFace + y) * kFace + x) * 4;
                p[0] = 10 * (f + 1);
                p[1] = y * 20 + x;
                p[2] = 7;
                p[3] = 255;
            }
        }
    }
    return [[[MDLTexture alloc] initWithData:[NSData dataWithBytes:texels length:sizeof texels] topLeftOrigin:YES name:@"cube"
        dimensions:(vector_int2){ kFace, kFace * 6 } rowStride:kFace * 4 channelCount:4 channelEncoding:MDLTextureChannelEncodingUInt8 isCube:YES] autorelease];
}

// The bytes of one face of a texture at level 0, through a blit into a shared buffer
static NSData *readFace(id<MTLDevice> device, id<MTLTexture> texture, NSUInteger slice, NSUInteger level, NSUInteger size) {
    const size_t bytesPerRow = size * 4;
    id<MTLBuffer> buffer = [device newBufferWithLength:bytesPerRow * size options:MTLResourceStorageModeShared];
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLCommandBuffer> commands = [queue commandBuffer];
    id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
    [blit copyFromTexture:texture sourceSlice:slice sourceLevel:level sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(size, size, 1)
                 toBuffer:buffer destinationOffset:0 destinationBytesPerRow:bytesPerRow destinationBytesPerImage:bytesPerRow * size];
    [blit endEncoding];
    [commands commit];
    [commands waitUntilCompleted];
    NSData *data = commands.status == MTLCommandBufferStatusCompleted ? [NSData dataWithBytes:buffer.contents length:bytesPerRow * size] : nil;
    [queue release];
    [buffer release];
    return data;
}

static void checkCube(id<MTLDevice> device, MTKTextureLoader *loader, MTLStorageMode storage) {
    NSError *error = nil;
    NSDictionary *options = @{
        MTKTextureLoaderOptionSRGB: @NO,
        MTKTextureLoaderOptionTextureStorageMode: @(storage),
    };
    id<MTLTexture> texture = [loader newTextureWithMDLTexture:makeCube() options:options error:&error];
    CHECK(texture != nil, "a cube loads in storage mode %lu: %s", (unsigned long) storage, error.description.UTF8String);
    if (texture == nil)
        return;
    CHECK(texture.textureType == MTLTextureTypeCube && texture.width == kFace && texture.height == kFace, "a cube of 4x4 faces");
    CHECK(texture.pixelFormat == MTLPixelFormatRGBA8Unorm && texture.storageMode == storage, "RGBA8Unorm in the storage asked for");
    BOOL facesOk = YES;
    for (NSUInteger face = 0; face < 6; face++) {
        const uint8_t *p = readFace(device, texture, face, 0, kFace).bytes;
        // texel (x=1, y=2) is (10 * (f + 1), 41, 7, 255)
        facesOk = facesOk && p != NULL && p[(2 * kFace + 1) * 4] == 10 * (face + 1) && p[(2 * kFace + 1) * 4 + 1] == 41 && p[(2 * kFace + 1) * 4 + 2] == 7 && p[(2 * kFace + 1) * 4 + 3] == 255;
    }
    CHECK(facesOk, "every face holds its own texels");
    [texture release];

    // the bottom left origin turns each face over: row 0 of the texture is the last row of the image
    options = @{
        MTKTextureLoaderOptionSRGB: @NO,
        MTKTextureLoaderOptionOrigin: MTKTextureLoaderOriginBottomLeft,
        MTKTextureLoaderOptionTextureStorageMode: @(storage),
    };
    texture = [loader newTextureWithMDLTexture:makeCube() options:options error:&error];
    const uint8_t *p = readFace(device, texture, 3, 0, kFace).bytes;
    CHECK(texture != nil && p != NULL && p[1] == 3 * 20 && p[0] == 40, "with the bottom left origin the first row is the last of the image");
    [texture release];
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("no Metal device\n");
            return 77;
        }
        MTKTextureLoader *loader = [[[MTKTextureLoader alloc] initWithDevice:device] autorelease];

        checkCube(device, loader, MTLStorageModeShared);
        checkCube(device, loader, MTLStorageModePrivate);

        // a cube with generated mipmaps has the whole chain (4, 2, 1)
        NSError *error = nil;
        id<MTLTexture> mipped = [loader newTextureWithMDLTexture:makeCube() options:@{ MTKTextureLoaderOptionGenerateMipmaps: @YES, MTKTextureLoaderOptionSRGB: @NO } error:&error];
        CHECK(mipped != nil && mipped.mipmapLevelCount == 3, "a cube with generated mipmaps has 3 levels");
        const uint8_t *last = readFace(device, mipped, 1, 2, 1).bytes;
        CHECK(last != NULL && last[0] == 20 && last[2] == 7, "the last level of a face keeps the face's constant channels");
        [mipped release];

        // three channels get an opaque alpha; the default is sRGB
        uint8_t rgb[2 * 2 * 3] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 };
        MDLTexture *image = [[[MDLTexture alloc] initWithData:[NSData dataWithBytes:rgb length:sizeof rgb] topLeftOrigin:YES name:@"rgb"
            dimensions:(vector_int2){ 2, 2 } rowStride:6 channelCount:3 channelEncoding:MDLTextureChannelEncodingUInt8 isCube:NO] autorelease];
        id<MTLTexture> wide = [loader newTextureWithMDLTexture:image options:nil error:&error];
        CHECK(wide != nil && wide.textureType == MTLTextureType2D && wide.pixelFormat == MTLPixelFormatRGBA8Unorm_sRGB && wide.width == 2, "a 2D texture, sRGB by default");
        uint8_t bytes[16];
        [wide getBytes:bytes bytesPerRow:8 fromRegion:MTLRegionMake2D(0, 0, 2, 2) mipmapLevel:0];
        CHECK(bytes[0] == 1 && bytes[2] == 3 && bytes[3] == 255 && bytes[12] == 10 && bytes[15] == 255, "three channels are widened to four with an opaque alpha");
        [wide release];

        // what cannot be loaded
        error = nil;
        CHECK([loader newTextureWithMDLTexture:nil options:nil error:&error] == nil && error != nil, "no texture is an error");
        uint16_t shorts[2 * 2] = { 1, 2, 3, 4 };
        MDLTexture *sixteen = [[[MDLTexture alloc] initWithData:[NSData dataWithBytes:shorts length:sizeof shorts] topLeftOrigin:YES name:@"u16"
            dimensions:(vector_int2){ 2, 2 } rowStride:4 channelCount:1 channelEncoding:MDLTextureChannelEncodingUInt16 isCube:NO] autorelease];
        error = nil;
        CHECK([loader newTextureWithMDLTexture:sixteen options:nil error:&error] == nil && error != nil, "an encoding without a Metal format is an error");

        // the completion handler form
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block id<MTLTexture> loaded = nil;
        [loader newTextureWithMDLTexture:makeCube() options:@{ MTKTextureLoaderOptionSRGB: @NO } completionHandler:^(id<MTLTexture> texture, NSError *failure) {
            loaded = [texture retain];
            dispatch_semaphore_signal(done);
        }];
        CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC)) == 0 && loaded != nil && loaded.textureType == MTLTextureTypeCube, "the handler gets the cube");
        [loaded release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
