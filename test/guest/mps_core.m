// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

static int failures;

static void check(const char *name, BOOL passed) {
    printf("%s %s\n", passed ? "PASS" : "FAIL", name);
    fflush(stdout);
    failures += !passed;
}

static void timedOut(int signalNumber) {
    static const char message[] = "FAIL MPS core timed out\n";
    write(STDERR_FILENO, message, sizeof(message) - 1);
    _exit(124);
}

static BOOL rejects(void (^action)(void)) {
    @try {
        action();
    } @catch (NSException *exception) {
        return [exception.name isEqualToString:NSInvalidArgumentException];
    }
    return NO;
}

static void testSurface(void) {
    const struct { const char *name, *parent; const char **selectors; } cases[] = {
#include "mps_core_api.inc"
    };
    for (NSUInteger index = 0; index < sizeof(cases) / sizeof(*cases); index++) {
        const char *name = cases[index].name;
        const char *parent = cases[index].parent;
        BOOL protocolCase = strcmp(parent, "protocol") == 0;
        Class cls = protocolCase ? Nil : NSClassFromString([NSString stringWithUTF8String:name]);
        Protocol *protocol = protocolCase ? objc_getProtocol(name) : nil;
        char label[256];
        snprintf(label, sizeof(label), "%s %s", name, protocolCase ? "protocol" : "superclass");
        BOOL present = protocolCase ? protocol != nil : cls != Nil && class_getSuperclass(cls) == objc_getClass(parent);
        check(label, present);
        if (!present) {
            continue;
        }
#if !__OBJC2__
        // macOS has no 32-bit MetalPerformanceShaders, so only the names exist here
        if (!protocolCase) {
            printf("SKIP %s methods: no 32-bit implementation\n", name);
            continue;
        }
#endif
        for (const char **item = cases[index].selectors; *item; item++) {
            BOOL instanceMethod = **item == '-';
            SEL selector = sel_registerName(*item + 1);
            BOOL present;
            if (protocolCase) {
                present = protocol_getMethodDescription(protocol, selector, YES, instanceMethod).name != NULL ||
                          protocol_getMethodDescription(protocol, selector, NO, instanceMethod).name != NULL;
            } else {
                present = instanceMethod ? class_getInstanceMethod(cls, selector) != NULL : class_getClassMethod(cls, selector) != NULL;
            }
            snprintf(label, sizeof(label), "%s %s", name, *item);
            check(label, present);
        }
    }
}

static void testImage(id<MTLDevice> device) {
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    check("Image command queue", queue != nil);
    if (!queue) {
        return;
    }
    MPSImageDescriptor *defaults = [[[MPSImageDescriptor alloc] init] autorelease];
    check("image descriptor dimensions default to one", defaults.width == 1 && defaults.height == 1 &&
        defaults.featureChannels == 1 && defaults.numberOfImages == 1);
    check("desktop image storage and CPU cache defaults", defaults.storageMode == MTLStorageModeManaged &&
        defaults.cpuCacheMode == MTLCPUCacheModeDefaultCache);
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:3 height:2 featureChannels:5 numberOfImages:2 usage:MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite];
    MPSImageDescriptor *copy = [[descriptor copy] autorelease];
    check("image descriptor copy", copy.width == 3 && copy.numberOfImages == 2 && copy.pixelFormat == MTLPixelFormatRGBA32Float);
    MPSImage *image = [[[MPSImage alloc] initWithDevice:device imageDescriptor:descriptor] autorelease];
    check("deferred image ignores purge requests",
        [image setPurgeableState:MPSPurgeableStateVolatile] == MPSPurgeableStateAllocationDeferred);
    [image synchronizeOnCommandBuffer:[queue commandBuffer]];
    check("synchronization does not allocate a deferred image",
        [image setPurgeableState:MPSPurgeableStateKeepCurrent] == MPSPurgeableStateAllocationDeferred);
    check("five channel array texture", image.textureType == MTLTextureType2DArray && image.texture.arrayLength == 4);
    MPSImage *wrapped = [[[MPSImage alloc] initWithTexture:image.texture featureChannels:5] autorelease];
    check("wrapped image resource size", wrapped.resourceSize == 0);
    check("Float32 image precision and padded pixel size", image.precision == 24 && image.pixelSize == 16);
    if (device.supportsBCTextureCompression) {
        MTLTextureDescriptor *compressed = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBC1_RGBA
            width:4 height:4 mipmapped:NO];
        compressed.storageMode = MTLStorageModePrivate;
        compressed.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> texture = [[device newTextureWithDescriptor:compressed] autorelease];
        MPSImage *blockImage = texture ? [[[MPSImage alloc] initWithTexture:texture featureChannels:4] autorelease] : nil;
        check("compressed image precision", blockImage != nil && blockImage.precision == 0);
    }
    MPSImage *halfImage = [[[MPSImage alloc] initWithDevice:device imageDescriptor:
        [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat16
            width:1 height:1 featureChannels:3]] autorelease];
    check("Float16 RGB image precision and padded pixel size", halfImage.precision == 11 && halfImage.pixelSize == 8);
    float packed[30], planar[30];
    for (NSUInteger index = 0; index < 30; index++) {
        packed[index] = (float)index;
        planar[index] = -1;
    }
    [image writeBytes:packed dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:1];
    [image readBytes:planar dataLayout:MPSDataLayoutFeatureChannelsxHeightxWidth imageIndex:1];
    for (NSUInteger pixel = 0; pixel < 6; pixel++) {
        for (NSUInteger channel = 0; channel < 5; channel++) {
            check("image planar byte order", planar[channel * 6 + pixel] == packed[pixel * 5 + channel]);
        }
    }
    check("unaligned feature channel view rejected", rejects(^{
        (void)[image subImageWithFeatureChannelRange:NSMakeRange(3, 2)];
    }));
    MPSImage *view = [image subImageWithFeatureChannelRange:NSMakeRange(4, 4)];
    check("feature channel view clamps the aligned request", view.parent == image && view.featureChannels == 1);
    check("feature channel view resource size", view.resourceSize == 0);
    float subset[4] = {82.0f, -1.0f, -1.0f, -1.0f};
    const float *subsetPointer = subset;
    MTLRegion region = MTLRegionMake2D(1, 0, 1, 1);
    [view writeBytes:subset dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels bytesPerRow:sizeof(subset)
              region:region featureChannelInfo:(MPSImageReadWriteParams){0, 1} imageIndex:1];
    [image readBytes:packed dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels imageIndex:1];
    check("image region upload preserves adjacent channel", packed[7] == 7.0f && packed[8] == 8.0f && packed[9] == 82.0f);
    check("unaligned image transfer channels rejected", rejects(^{
        [image writeBytes:subsetPointer dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels bytesPerRow:0
                   region:region featureChannelInfo:(MPSImageReadWriteParams){3, 2} imageIndex:1];
    }));
    check("zero image transfer channels rejected", rejects(^{
        [image writeBytes:subsetPointer dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels bytesPerRow:0
                   region:region featureChannelInfo:(MPSImageReadWriteParams){0, 0} imageIndex:1];
    }));
    MTLRegion twoImages = MTLRegionMake3D(1, 0, 0, 1, 1, 2);
    float twoPixels[10] = {20, 21, 22, 23, 24, 30, 31, 32, 33, 34}, pixelsRead[10] = {0};
    [image writeBytes:twoPixels dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels bytesPerRow:0
               region:twoImages featureChannelInfo:(MPSImageReadWriteParams){0, 5} imageIndex:0];
    [image readBytes:pixelsRead dataLayout:MPSDataLayoutHeightxWidthxFeatureChannels bytesPerRow:0
              region:twoImages featureChannelInfo:(MPSImageReadWriteParams){0, 5} imageIndex:0];
    check("region depth transfers consecutive images", memcmp(twoPixels, pixelsRead, sizeof(twoPixels)) == 0);
    float texturePixel[4] = {-1, -1, -1, -1};
    [image.texture getBytes:texturePixel bytesPerRow:sizeof(texturePixel) bytesPerImage:sizeof(texturePixel)
                 fromRegion:region mipmapLevel:0 slice:3];
    check("image writes initialize padding lanes",
        texturePixel[0] == 34 && texturePixel[1] == 0 && texturePixel[2] == 0 && texturePixel[3] == 0);
    __block NSUInteger visits = 0;
    NSInteger iteration = MPSImageBatchIterate(@[image, image, view, wrapped], ^NSInteger(MPSImage *current, NSUInteger index) {
        visits++;
        if (current == view && index == 2) {
            return 0;
        }
        return NSIntegerMin;
    });
    check("batch iterator skips duplicates and stops at zero", visits == 2 && iteration == 0);
    check("batch resource size uses distinct image identities",
        MPSImageBatchResourceSize(@[view, view, image]) == image.resourceSize);
    check("image batch ranges", image.batchRepresentation.count == 2 && [image batchRepresentationWithSubRange:NSMakeRange(1, 1)].count == 1);

    id<MTLCommandBuffer> command = [queue commandBuffer];
    [MPSTemporaryImage prefetchStorageWithCommandBuffer:command imageDescriptorList:@[descriptor, descriptor]];
    MPSTemporaryImage *temporary = [MPSTemporaryImage temporaryImageWithCommandBuffer:command imageDescriptor:descriptor];
    check("temporary image initial read count", temporary.readCount == 1);
    MPSImageBatch *batchViews = temporary.batchRepresentation;
    check("a temporary batch holds one parent read", temporary.readCount == 2);
    check("batch read helpers count views separately", MPSImageBatchIncrementReadCount(batchViews, -1) == 2 && temporary.readCount == 1);
    check("image batch adjusts distinct live temporaries once",
        MPSImageBatchIncrementReadCount(@[temporary, image, temporary], -1) == 2 && temporary.readCount == 0);
    check("image batch skips expired temporaries",
        MPSImageBatchIncrementReadCount(@[temporary, temporary, image], 2) == 2 && temporary.readCount == 0);
    MTLTextureDescriptor *invalid = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA32Float
        width:3 height:2 mipmapped:NO];
    invalid.storageMode = MTLStorageModeShared;
    invalid.usage = MTLTextureUsageShaderRead;
    check("temporary image rejects a nonprivate texture descriptor", rejects(^{
        (void)[MPSTemporaryImage temporaryImageWithCommandBuffer:command textureDescriptor:invalid];
    }));
    id<MPSImageAllocator> allocator = [MPSImage defaultAllocator];
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:allocator requiringSecureCoding:YES error:&error];
    check("default image allocator supports secure coding", [(id)allocator conformsToProtocol:@protocol(NSSecureCoding)] && archive && !error);
    BOOL expired = NO;
    @try {
        (void)temporary.texture;
    } @catch (NSException *exception) {
        expired = exception != nil;
    }
    check("temporary image storage expires at zero reads", expired);
    [command commit];
    [command waitUntilCompleted];
    id<MTLCommandBuffer> allocatorCommand = [queue commandBuffer];
    NSHashTable *allocated = [NSHashTable weakObjectsHashTable];
    MPSKernel *kernel = [[[MPSKernel alloc] initWithDevice:device] autorelease];
    @autoreleasepool {
        [allocated addObject:[allocator imageForCommandBuffer:allocatorCommand imageDescriptor:descriptor kernel:kernel]];
    }
    // counting a weak table may autorelease what it holds
    @autoreleasepool {
        check("default image allocator holds its result until completion", allocated.allObjects.count == 1);
    }
    [allocatorCommand commit];
    [allocatorCommand waitUntilCompleted];
    // the completion handlers may still be running when the wait returns
    NSUInteger held = 1;
    for (int attempt = 0; held && attempt < 200; attempt++) {
        usleep(10000);
        @autoreleasepool {
            held = allocated.allObjects.count;
        }
    }
    check("default image allocator releases its hold on completion", held == 0);
}

@interface CoreHeapProvider : NSObject <MPSHeapProvider> {
    id<MTLDevice> _device;
    NSUInteger _heapCount;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device;
@property (nonatomic, readonly) NSUInteger heapCount;
@end

@implementation CoreHeapProvider
@synthesize heapCount = _heapCount;

- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super init])) {
        _device = [(id)device retain];
    }
    return self;
}

- (id<MTLHeap>)newHeapWithDescriptor:(MTLHeapDescriptor *)descriptor {
    id<MTLHeap> heap = [_device newHeapWithDescriptor:descriptor];
    _heapCount += heap != nil;
    return heap;
}

- (void)dealloc {
    [(id)_device release];
    [super dealloc];
}
@end

static void testCommandAndState(id<MTLDevice> device) {
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    check("CommandAndState command queue", queue != nil);
    if (!queue) {
        return;
    }
    MPSCommandBuffer *command = [MPSCommandBuffer commandBufferFromCommandQueue:queue];
    id<MTLCommandBuffer> root = command.rootCommandBuffer;
    CoreHeapProvider *provider = [[[CoreHeapProvider alloc] initWithDevice:device] autorelease];
    MPSCommandBuffer *other = [MPSCommandBuffer commandBufferWithCommandBuffer:root];
    other.heapProvider = provider;
    check("wrappers of one Metal command buffer share the provider", command.heapProvider == provider);
    [command prefetchHeapForWorkloadSize:65536];
    check("heap provider prefetch", provider.heapCount != 0);

    uint32_t values[] = {99, 0};
    id<MTLBuffer> condition = [[device newBufferWithBytes:values length:sizeof(values) options:MTLResourceStorageModeShared] autorelease];
    command.predicate = [MPSPredicate predicateWithBuffer:condition offset:sizeof(uint32_t)];
    check("predicate buffer and offset", command.predicate.predicateBuffer == condition && command.predicate.predicateOffset == sizeof(uint32_t));
    MPSStateResourceList *list = [MPSStateResourceList resourceList];
    [list appendBuffer:256];
    MTLTextureDescriptor *textureDescriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
        width:3 height:5 mipmapped:NO];
    textureDescriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    [list appendTexture:textureDescriptor];
    MPSState *empty = [MPSState temporaryStateWithCommandBuffer:command];
    check("state without resources is persistent", !empty.isTemporary && empty.resourceCount == 0 && empty.readCount == 0);
    MPSState *state = [MPSState temporaryStateWithCommandBuffer:command resourceList:list];
    check("state metadata lookup leaves resources unallocated",
        [state resourceAtIndex:0 allocateMemory:NO] == nil && [state resourceAtIndex:1 allocateMemory:NO] == nil);
    check("state batch adjusts each distinct object once",
        MPSStateBatchIncrementReadCount(@[empty, state, state], 1) == 2 && state.readCount == 2);
    check("state batch decrements only a live temporary",
        MPSStateBatchIncrementReadCount(@[empty, state, state], -1) == 2 && state.readCount == 1);
    check("temporary state resource and read counts", state.resourceCount == 2 && state.isTemporary && state.readCount == 1);
    check("state buffer metadata", [state resourceTypeAtIndex:1] == MPSStateResourceTypeBuffer && [state bufferSizeAtIndex:1] == 256);
    check("state texture type", [state resourceTypeAtIndex:0] == MPSStateResourceTypeTexture);
    MPSStateTextureInfo info = [state textureInfoAtIndex:0];
    check("state texture dimensions", info.width == 3 && info.height == 5 && info.depth == 1 && info.arrayLength == 1);
    check("state texture format, type and usage",
        info.pixelFormat == MTLPixelFormatRGBA16Float && info.textureType == MTLTextureType2D && info.usage == textureDescriptor.usage);
    check("state texture reserved words", info._reserved[0] == 0 && info._reserved[1] == 0 &&
        info._reserved[2] == 0 && info._reserved[3] == 0);
    check("state buffer allocation", [[state resourceAtIndex:1 allocateMemory:YES] conformsToProtocol:@protocol(MTLBuffer)]);
    check("state texture allocation", [[state resourceAtIndex:0 allocateMemory:YES] conformsToProtocol:@protocol(MTLTexture)]);
    id<MTLResource> oldStateBuffer = [state resourceAtIndex:1 allocateMemory:NO];
    MPSState *lazyState = [MPSState temporaryStateWithCommandBuffer:root bufferSize:64];
    __block BOOL rootHandler = NO;
    [command addCompletedHandler:^(id<MTLCommandBuffer> finished) {
        rootHandler = finished == root;
    }];

    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@3]];
    MPSNDArray *array = [[[MPSNDArray alloc] initWithDevice:device descriptor:descriptor] autorelease];
    float input[] = {1, 2, 3};
    float sentinel[] = {9, 9, 9};
    [array writeBytes:input strideBytes:NULL];
    id<MTLBuffer> output = [[device newBufferWithBytes:sentinel length:sizeof(sentinel) options:MTLResourceStorageModeShared] autorelease];
    check("predicate result buffer", output.contents != NULL);
    if (!output.contents || !condition.contents) {
        return;
    }
    [array exportDataWithCommandBuffer:command toBuffer:output destinationDataType:MPSDataTypeFloat32 offset:0 rowStrides:NULL];
    [command commitAndContinue];
    [root waitUntilCompleted];
    check("commit and continue root and status",
        root != command.commandBuffer && command.rootCommandBuffer == command.commandBuffer &&
        root.status == MTLCommandBufferStatusCompleted);
    check("heap provider carries into continuation", command.heapProvider == provider);
    check("old completion handler still identifies the root", rootHandler);
    check("temporary state retains allocated resource across continuation", [state resourceAtIndex:1 allocateMemory:NO] == oldStateBuffer);
    check("unallocated raw-buffer state allocates in the continuation", [lazyState resourceAtIndex:0 allocateMemory:YES] != nil);
    state.readCount = 0;
    lazyState.readCount = 0;
    check("state batch skips expired temporaries",
        MPSStateBatchIncrementReadCount(@[state, state, empty], 2) == 2 && state.readCount == 0);
    check("false predicate preserves output", memcmp(output.contents, sentinel, sizeof(sentinel)) == 0);
    ((uint32_t *)condition.contents)[1] = 1;
    [array exportDataWithCommandBuffer:command toBuffer:output destinationDataType:MPSDataTypeFloat32 offset:0 rowStrides:NULL];
    [command commit];
    [command waitUntilCompleted];
    check("continued command buffer completes", command.status == MTLCommandBufferStatusCompleted);
    check("true predicate writes output", memcmp(output.contents, input, sizeof(input)) == 0);
}

@interface CoreAllocationDevice : NSObject {
    id<MTLDevice> _device;
    NSUInteger _allocations;
}
- (instancetype)initWithDevice:(id<MTLDevice>)device;
@property (nonatomic, readonly) NSUInteger allocations;
@end

@implementation CoreAllocationDevice
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    if ((self = [super init])) {
        _device = [device retain];
    }
    return self;
}

- (id<MTLBuffer>)newBufferWithLength:(NSUInteger)length options:(MTLResourceOptions)options {
    _allocations++;
    return [_device newBufferWithLength:length options:options];
}

- (void)dealloc {
    [_device release];
    [super dealloc];
}
@end

static BOOL becomesEmpty(NSHashTable *objects) {
    for (int attempt = 0; attempt < 200; attempt++) {
        @autoreleasepool {
            if (!objects.allObjects.count) {
                return YES;
            }
        }
        usleep(10000);
    }
    return NO;
}

// temporaries outlive the caller's autorelease pool, and nothing keeps them or the command buffer afterwards
static void testLifetimes(id<MTLDevice> device) {
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    NSHashTable *buffers = [NSHashTable weakObjectsHashTable];
    NSHashTable *temporaries = [NSHashTable weakObjectsHashTable];
    NSHashTable *autoreleased = [NSHashTable weakObjectsHashTable];
    MPSImageDescriptor *descriptor = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
        width:4 height:4 featureChannels:4];
    for (int i = 0; i < 20; i++) {
        @autoreleasepool {
            id<MTLCommandBuffer> command = [queue commandBuffer];
            [buffers addObject:command];
            MPSTemporaryImage *image;
            MPSTemporaryMatrix *matrix;
            MPSTemporaryVector *vector;
            MPSTemporaryNDArray *array;
            MPSState *state;
            @autoreleasepool {
                image = [MPSTemporaryImage temporaryImageWithCommandBuffer:command imageDescriptor:descriptor];
                matrix = [MPSTemporaryMatrix temporaryMatrixWithCommandBuffer:command matrixDescriptor:
                    [MPSMatrixDescriptor matrixDescriptorWithRows:4 columns:4 rowBytes:16 dataType:MPSDataTypeFloat32]];
                vector = [MPSTemporaryVector temporaryVectorWithCommandBuffer:command descriptor:
                    [MPSVectorDescriptor vectorDescriptorWithLength:4 dataType:MPSDataTypeFloat32]];
                array = [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:command descriptor:
                    [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@4, @4]]];
                state = [MPSState temporaryStateWithCommandBuffer:command bufferSize:64];
            }
            [temporaries addObject:image];
            [temporaries addObject:matrix];
            [temporaries addObject:vector];
            [temporaries addObject:array];
            [temporaries addObject:state];
            check("temporary image survives the caller's pool", image.texture != nil);
            check("temporary matrix and vector survive the caller's pool", matrix.data != nil && vector.data != nil);
            check("temporary array survives the caller's pool", array.descriptor != nil);
            check("temporary state survives the caller's pool", [state resourceAtIndex:0 allocateMemory:YES] != nil);
            image.readCount = 0;
            matrix.readCount = 0;
            vector.readCount = 0;
            array.readCount = 0;
            state.readCount = 0;
            [command addCompletedHandler:^(id<MTLCommandBuffer> completed) {
                NSObject *object = [[[NSObject alloc] init] autorelease];
                @synchronized (autoreleased) {
                    [autoreleased addObject:object];
                }
            }];
            [command commit];
            [command waitUntilCompleted];
        }
    }
    check("what a completion handler autoreleases is released", becomesEmpty(autoreleased));
    check("temporaries are released after completion", becomesEmpty(temporaries));
    check("command buffers with temporaries are released", becomesEmpty(buffers));
}

static void testContinue(id<MTLDevice> device) {
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    check("Continue command queue", queue != nil);
    if (!queue) {
        return;
    }
    MPSCommandBuffer *inner = [MPSCommandBuffer commandBufferFromCommandQueue:queue];
    MPSCommandBuffer *outer = [MPSCommandBuffer commandBufferWithCommandBuffer:inner];
    CoreHeapProvider *provider = [[[CoreHeapProvider alloc] initWithDevice:device] autorelease];
    outer.heapProvider = provider;
    check("wrappers of one command buffer share the heap provider", inner.heapProvider == provider);
    check("root of nested wrappers", outer.rootCommandBuffer == inner.commandBuffer);

    float values[] = {1, 2, 3, 4}, result[4] = {0};
    id<MTLBuffer> input = [[device newBufferWithBytes:values length:sizeof(values) options:MTLResourceStorageModeShared] autorelease];
    id<MTLBuffer> output = [[device newBufferWithLength:sizeof(result) options:MTLResourceStorageModeShared] autorelease];
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@4]];
    MPSTemporaryNDArray *array = [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:outer descriptor:descriptor];
    MPSState *state = [MPSState temporaryStateWithCommandBuffer:outer bufferSize:64];
    [array importDataWithCommandBuffer:outer fromBuffer:input sourceDataType:MPSDataTypeFloat32 offset:0 rowStrides:NULL];
    array.readCount = 1;
    id<MTLCommandBuffer> first = outer.rootCommandBuffer;
    [outer commitAndContinue];
    check("nested commitAndContinue is forwarded", outer.commandBuffer == inner && inner.commandBuffer != first &&
        outer.rootCommandBuffer == inner.commandBuffer);
    [first waitUntilCompleted];
    check("heap provider after commitAndContinue", outer.heapProvider == provider);
    @try {
        [array exportDataWithCommandBuffer:outer toBuffer:output destinationDataType:MPSDataTypeFloat32 offset:0 rowStrides:NULL];
        check("temporary state after commitAndContinue", [state resourceAtIndex:0 allocateMemory:YES] != nil);
        state.readCount = 0;
        [outer commit];
        [outer waitUntilCompleted];
        check("temporary NDArray after commitAndContinue", memcmp(output.contents, values, sizeof(values)) == 0);
    } @catch (NSException *exception) {
        check("temporaries after commitAndContinue", NO);
    }
}

static void testBufferTypes(id<MTLDevice> device) {
    id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
    check("BufferTypes command queue", queue != nil);
    if (!queue) {
        return;
    }
    MPSMatrixDescriptor *shape = [MPSMatrixDescriptor matrixDescriptorWithRows:3 columns:5 matrices:2
        rowBytes:32 matrixBytes:128 dataType:MPSDataTypeFloat32];
    id<MTLBuffer> buffer = [[device newBufferWithLength:512 options:MTLResourceStorageModeShared] autorelease];
    MPSMatrix *matrix = [[[MPSMatrix alloc] initWithBuffer:buffer offset:64 descriptor:shape] autorelease];
    id<MTLBuffer> shortMatrix = [[device newBufferWithLength:212 options:MTLResourceStorageModeShared] autorelease];
    MPSMatrix *minimalMatrix = [[[MPSMatrix alloc] initWithBuffer:shortMatrix descriptor:shape] autorelease];
    check("matrix span omits trailing padding", minimalMatrix.data == shortMatrix);
    check("matrix batch stride must be a multiple of row stride", rejects(^{
        MPSMatrixDescriptor *invalid = [MPSMatrixDescriptor matrixDescriptorWithRows:3 columns:5 matrices:2
            rowBytes:32 matrixBytes:100 dataType:MPSDataTypeFloat32];
        [[[MPSMatrix alloc] initWithBuffer:buffer descriptor:invalid] release];
    }));
    shape.rows = 7;
    check("matrix buffer and descriptor snapshot", matrix.device == device && matrix.data == buffer && matrix.offset == 64 && matrix.rows == 3);
    check("matrix batch and row strides", matrix.matrices == 2 && matrix.matrixBytes == 128 && matrix.rowBytes == 32);
    MPSVectorDescriptor *vectorShape = [MPSVectorDescriptor vectorDescriptorWithLength:5 vectors:3
        vectorBytes:32 dataType:MPSDataTypeFloat32];
    MPSVector *vector = [[[MPSVector alloc] initWithBuffer:buffer offset:16 descriptor:vectorShape] autorelease];
    check("vector buffer layout", vector.offset == 16 && vector.vectors == 3 && vector.length == 5 && vector.vectorBytes == 32);
    id<MTLBuffer> shortVector = [[device newBufferWithLength:84 options:MTLResourceStorageModeShared] autorelease];
    MPSVector *minimalVector = [[[MPSVector alloc] initWithBuffer:shortVector descriptor:vectorShape] autorelease];
    check("vector span omits trailing padding", minimalVector.data == shortVector);
    CoreAllocationDevice *counter = [[[CoreAllocationDevice alloc] initWithDevice:device] autorelease];
    id<MTLDevice> countingDevice = (id<MTLDevice>)counter;
    shape.rows = 3;
    MPSMatrix *lazyMatrix = [[[MPSMatrix alloc] initWithDevice:countingDevice descriptor:shape] autorelease];
    MPSVector *lazyVector = [[[MPSVector alloc] initWithDevice:countingDevice descriptor:vectorShape] autorelease];
    check("matrix and vector defer device allocation", counter.allocations == 0 &&
        lazyMatrix.resourceSize >= 212 && lazyVector.resourceSize >= 84);
    check("matrix and vector allocate on first data access", lazyMatrix.data && lazyVector.data && counter.allocations == 2);
    id<MTLCommandBuffer> command = [queue commandBuffer];
    MPSTemporaryMatrix *temporaryMatrix = [MPSTemporaryMatrix temporaryMatrixWithCommandBuffer:command matrixDescriptor:
        [MPSMatrixDescriptor matrixDescriptorWithRows:2 columns:3 rowBytes:16 dataType:MPSDataTypeFloat32]];
    MPSTemporaryVector *temporaryVector = [MPSTemporaryVector temporaryVectorWithCommandBuffer:command descriptor:vectorShape];
    check("temporary matrix and vector read counts", temporaryMatrix.readCount == 1 && temporaryVector.readCount == 1);
    temporaryMatrix.readCount = 0;
    temporaryVector.readCount = 0;

    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@2, @3]];
    MPSNDArray *array = [[[MPSNDArray alloc] initWithDevice:device descriptor:descriptor] autorelease];
    float values[] = {1, 2, 3, 4, 5, 6}, readback[6] = {0};
    MPSDimensionSlice missing = [descriptor sliceRangeForDimension:2];
    check("dimensions beyond rank have one unsliced element", [descriptor lengthOfDimension:2] == 1 &&
        missing.start == 0 && missing.length == 1);
    check("NDArray element limit is exclusive", rejects(^{
        NSUInteger dimensions[] = {65536, 32768};
        (void)[MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 dimensionCount:2 dimensionSizes:dimensions];
    }));
    MPSNDArrayDescriptor *permuted = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@5, @3, @2]];
    NSUInteger order[] = {1, 2, 0};
    [permuted permuteWithDimensionOrder:order];
    check("permutation entries give the new position of each original axis",
        [[permuted getShape] isEqual:@[@3, @2, @5]]);
    [permuted permuteWithDimensionOrder:order];
    check("permutations compose", [[permuted getShape] isEqual:@[@2, @5, @3]]);
    MPSNDArrayDescriptor *packedShape = [descriptor copy];
    packedShape.preferPackedRows = YES;
    MPSNDArray *packedArray = [[[MPSNDArray alloc] initWithDevice:device descriptor:packedShape] autorelease];
    [packedShape release];
    check("default NDArray rows have alignment padding", [array arrayViewWithShape:@[@6] strides:@[@1]] == nil &&
        [packedArray arrayViewWithShape:@[@6] strides:@[@1]] != nil);
    check("scalar descriptor from empty shape has rank zero",
        [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[]].numberOfDimensions == 0);
    [array writeBytes:values strideBytes:NULL];
    [descriptor transposeDimension:0 withDimension:1];
    MPSNDArray *view = [array arrayViewWithCommandBuffer:command descriptor:descriptor aliasing:MPSAliasingStrategyShallAlias];
    check("NDArray transposed alias", view.parent == array && [view lengthOfDimension:0] == 2);
    check("shape views require contiguous source", [view arrayViewWithShape:@[@3, @2] strides:@[@2, @1]] == nil);
    NSUInteger wrongStrides[] = {2, 1}, viewSizes[] = {2, 3};
    check("explicit view strides start at one and increase", [array arrayViewWithDimensionCount:2
        dimensionSizes:viewSizes strides:wrongStrides] == nil);
    [view readBytes:readback strideBytes:NULL];
    check("NDArray transposed readback", readback[0] == 1 && readback[1] == 4 && readback[4] == 3 && readback[5] == 6);
    MPSTemporaryNDArray *temporary = [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:command descriptor:descriptor];
    memcpy(buffer.contents, values, sizeof(values));
    [temporary importDataWithCommandBuffer:command fromBuffer:buffer sourceDataType:MPSDataTypeFloat32 offset:0 rowStrides:NULL];
    [temporary exportDataWithCommandBuffer:command toBuffer:buffer destinationDataType:MPSDataTypeFloat32 offset:32 rowStrides:NULL];
    check("temporary NDArray read consumed", temporary.readCount == 0);
    MPSNDArrayDescriptor *flatDescriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@6]];
    check("descriptor-only reshape refuses when aliasing is impossible", [array arrayViewWithDescriptor:flatDescriptor] == nil);
    MPSNDArray *flattened = [array arrayViewWithCommandBuffer:command descriptor:flatDescriptor
                                                   aliasing:MPSAliasingStrategyDefault];
    check("default aliasing copies a padded array for a packed reshape", flattened && flattened.parent == nil);
    MPSImage *unalignedImage = [[[MPSImage alloc] initWithDevice:device imageDescriptor:
        [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat32
            width:2 height:1 featureChannels:4]] autorelease];
    check("NDArray image transfer rejects unaligned channel offsets", rejects(^{
        [array importDataWithCommandBuffer:command fromImages:@[unalignedImage] offset:(MPSImageCoordinate){0, 0, 1}];
    }));
    NSInteger rowBytes = 20;
    MPSNDArrayDescriptor *transferShape = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@2, @3]];
    MPSNDArray *restored = [[[MPSNDArray alloc] initWithDevice:device descriptor:transferShape] autorelease];
    float *metalBytes = buffer.contents;
    metalBytes[16 + 3] = 77;
    metalBytes[16 + 4] = 78;
    [array exportDataWithCommandBuffer:command toBuffer:buffer destinationDataType:MPSDataTypeFloat32
                                offset:64 rowStrides:&rowBytes];
    [restored importDataWithCommandBuffer:command fromBuffer:buffer sourceDataType:MPSDataTypeFloat32
                                   offset:64 rowStrides:&rowBytes];
    [command commit];
    [command waitUntilCompleted];
    check("NDArray command completion", command.status == MTLCommandBufferStatusCompleted);
    check("NDArray transfer at buffer offset", memcmp((const char *)buffer.contents + 32, values, sizeof(values)) == 0);
    check("NDArray export interprets a single row stride in bytes", metalBytes[16 + 3] == 77 &&
        metalBytes[16 + 4] == 78 && metalBytes[16 + 5] == 4 && metalBytes[16 + 7] == 6);
    [restored readBytes:readback strideBytes:NULL];
    check("NDArray import interprets a single row stride in bytes", memcmp(values, readback, sizeof(values)) == 0);
    [flattened readBytes:readback strideBytes:NULL];
    check("default-aliasing copy preserves element order", memcmp(values, readback, sizeof(values)) == 0);
}

static void testCoding(id<MTLDevice> device) {
    check("MPS kernel initialization returns nil without a supported device",
        ![[[MPSKernel alloc] initWithDevice:(id<MTLDevice>)(id)nil] autorelease]);
    MPSUnaryImageKernel *kernel = [[[MPSUnaryImageKernel alloc] initWithDevice:device] autorelease];
    kernel.label = @"core coding";
    kernel.offset = (MPSOffset){-3, 7, 0};
    kernel.clipRect = MTLRegionMake2D(1, 2, 3, 4);
    kernel.options = MPSKernelOptionsAllowReducedPrecision;
    MPSUnaryImageKernel *copy = [[kernel copyWithZone:NULL device:device] autorelease];
    check("kernel copied to device", copy != kernel && copy.options == kernel.options && copy.offset.y == 7);
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:kernel requiringSecureCoding:YES error:&error];
    check("kernel secure archive", archive != nil && error == nil);
    MPSUnaryImageKernel *decoded = [MPSKeyedUnarchiver unarchivedObjectOfClass:[MPSUnaryImageKernel class]
        fromData:archive device:device error:&error];
    check("kernel decoded device and geometry", error == nil && decoded.device == device && decoded.offset.x == -3 && decoded.clipRect.size.height == 4);
    check("kernel decoded label and options", [decoded.label isEqualToString:kernel.label] && decoded.options == kernel.options);
    check("explicit padding flags round trip", [MPSNNDefaultPadding paddingWithMethod:MPSNNPaddingMethodSizeSame].paddingMethod == MPSNNPaddingMethodSizeSame);
    MPSNNDefaultPadding *same = [MPSNNDefaultPadding paddingForTensorflowAveragePooling];
    MPSNNDefaultPadding *valid = [MPSNNDefaultPadding paddingForTensorflowAveragePoolingValidOnly];
    check("average pooling same padding flags", same.paddingMethod == 0x401c);
    MPSImageDescriptor *suggestion = [[[MPSImageDescriptor alloc] init] autorelease];
    kernel.edgeMode = MPSImageEdgeModeZero;
    MPSImageDescriptor *chosen = [same destinationImageDescriptorForSourceImages:@[] sourceStates:nil
        forKernel:kernel suggestedDescriptor:suggestion];
    check("average pooling callback clamps and preserves the descriptor",
        chosen == suggestion && kernel.edgeMode == MPSImageEdgeModeClamp);
    check("average pooling valid padding flags", valid.paddingMethod == 0x400d);
    check("padding labels distinguish policies", same.label.length && valid.label.length && ![same.label isEqualToString:valid.label]);
    MPSMatrixUnaryKernel *matrixKernel = [[[MPSMatrixUnaryKernel alloc] initWithDevice:device] autorelease];
    check("matrix kernel defaults to the full batch at origin zero", matrixKernel.batchSize == NSUIntegerMax &&
        matrixKernel.batchStart == 0 && matrixKernel.sourceMatrixOrigin.x == 0 && matrixKernel.sourceMatrixOrigin.y == 0);
    matrixKernel.sourceMatrixOrigin = MTLOriginMake(2, 5, 0);
    matrixKernel.resultMatrixOrigin = MTLOriginMake(3, 7, 0);
    MPSMatrixUnaryKernel *matrixCopy = [[matrixKernel copyWithZone:NULL device:device] autorelease];
    check("matrix kernel copy keeps the asymmetric row and column origins", matrixCopy.sourceMatrixOrigin.x == 2 &&
        matrixCopy.sourceMatrixOrigin.y == 5 && matrixCopy.resultMatrixOrigin.x == 3 && matrixCopy.resultMatrixOrigin.y == 7);
}

static id roundTrip(id<MTLDevice> device, MPSKernel *kernel) {
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:kernel requiringSecureCoding:YES error:&error];
    return [MPSKeyedUnarchiver unarchivedObjectOfClass:[kernel class] fromData:data device:device error:&error];
}

// what the initializer and the properties set survives archiving and copying
static void testKernelCoding(id<MTLDevice> device) {
    MPSImageGaussianBlur *blur = [[[MPSImageGaussianBlur alloc] initWithDevice:device sigma:1.5f] autorelease];
    check("Gaussian blur archive", [(MPSImageGaussianBlur *)roundTrip(device, blur) sigma] == 1.5f);
    MPSImageBox *box = [[[MPSImageBox alloc] initWithDevice:device kernelWidth:3 kernelHeight:5] autorelease];
    MPSImageBox *decodedBox = roundTrip(device, box);
    check("box archive", decodedBox.kernelWidth == 3 && decodedBox.kernelHeight == 5);
    MPSImageAreaMax *max = [[[MPSImageAreaMax alloc] initWithDevice:device kernelWidth:5 kernelHeight:3] autorelease];
    MPSImageAreaMax *decodedMax = roundTrip(device, max);
    check("area max archive", decodedMax.kernelWidth == 5 && decodedMax.kernelHeight == 3);
    MPSImageGuidedFilter *guided = [[[MPSImageGuidedFilter alloc] initWithDevice:device kernelDiameter:7] autorelease];
    guided.epsilon = 0.5f;
    guided.reconstructOffset = 0.25f;
    MPSImageGuidedFilter *decodedGuided = roundTrip(device, guided);
    check("guided filter archive", decodedGuided.kernelDiameter == 7 && decodedGuided.epsilon == 0.5f &&
        decodedGuided.reconstructOffset == 0.25f && decodedGuided.reconstructScale == 1);
    MPSImageAdd *add = [[[MPSImageAdd alloc] initWithDevice:device] autorelease];
    add.primaryScale = 3;
    add.bias = 7;
    add.primaryStrideInPixels = MTLSizeMake(2, 1, 1);
    MPSImageAdd *decodedAdd = roundTrip(device, add);
    check("add archive", decodedAdd.primaryScale == 3 && decodedAdd.secondaryScale == 1 && decodedAdd.bias == 7 &&
        decodedAdd.primaryStrideInPixels.width == 2 && decodedAdd.secondaryStrideInPixels.width == 1);
    MPSImageBilinearScale *scale = [[[MPSImageBilinearScale alloc] initWithDevice:device] autorelease];
    check("scale without a transform archive", [(MPSImageScale *)roundTrip(device, scale) scaleTransform] == NULL);
    MPSScaleTransform transform = {2, 3, 4, 5};
    scale.scaleTransform = &transform;
    const MPSScaleTransform *decodedTransform = [(MPSImageScale *)roundTrip(device, scale) scaleTransform];
    check("scale archive", decodedTransform && !memcmp(decodedTransform, &transform, sizeof(transform)));
    float weights[9] = {0, 1, 0, 1, 4, 1, 0, 1, 0};
    MPSImageGaussianPyramid *pyramid = [[[MPSImageGaussianPyramid alloc] initWithDevice:device kernelWidth:3
        kernelHeight:3 weights:weights] autorelease];
    MPSImageGaussianPyramid *decodedPyramid = roundTrip(device, pyramid);
    check("pyramid archive", decodedPyramid.kernelWidth == 3 && decodedPyramid.kernelHeight == 3);
    MPSMatrixMultiplication *product = [[[MPSMatrixMultiplication alloc] initWithDevice:device transposeLeft:YES
        transposeRight:NO resultRows:2 resultColumns:3 interiorColumns:4 alpha:2 beta:3] autorelease];
    product.resultMatrixOrigin = MTLOriginMake(1, 0, 0);
    product.leftMatrixOrigin = MTLOriginMake(0, 2, 0);
    product.batchSize = 3;
    for (MPSMatrixMultiplication *other in @[roundTrip(device, product) ?: [NSNull null], [[product copy] autorelease]]) {
        check("matrix multiplication archive and copy", [other isKindOfClass:[MPSMatrixMultiplication class]] &&
            other.resultMatrixOrigin.x == 1 && other.leftMatrixOrigin.y == 2 && other.batchSize == 3);
    }
}

int main(void) {
    struct sigaction action = {0};
    action.sa_handler = timedOut;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGALRM, &action, NULL) != 0) {
        check("guest time limit", NO);
        return 1;
    }
    alarm(120);
    @autoreleasepool {
        testSurface();
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            return failures ? 1 : 77;
        }
        testImage(device);
        testCommandAndState(device);
        testContinue(device);
        testLifetimes(device);
        testBufferTypes(device);
        testCoding(device);
        testKernelCoding(device);
        printf("MPS core %s\n", failures ? "FAIL" : "PASS");
        return failures ? 1 : 0;
    }
}
