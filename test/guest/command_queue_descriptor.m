// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/Metal.h>
#import <dispatch/dispatch.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

static void checkCapacity(id<MTLCommandQueue> queue, BOOL commit)
{
    dispatch_semaphore_t entered = dispatch_semaphore_create(0);
    dispatch_semaphore_t created = dispatch_semaphore_create(0);
    @autoreleasepool {
        id<MTLCommandBuffer> first = [queue commandBuffer];
        assert(first != nil);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            @autoreleasepool {
                dispatch_semaphore_signal(entered);
                id<MTLCommandBuffer> second = [queue commandBufferWithUnretainedReferences];
                assert(second != nil);
                dispatch_semaphore_signal(created);
            }
        });
        assert(dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
        assert(dispatch_semaphore_wait(created, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_MSEC * 100)) != 0);
        if (commit) {
            id<MTLBlitCommandEncoder> encoder = [first blitCommandEncoder];
            assert(encoder != nil);
            [encoder endEncoding];
            [first commit];
            [first waitUntilCompleted];
            assert(first.status == MTLCommandBufferStatusCompleted);
            assert(dispatch_semaphore_wait(created, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
        }
    }
    if (!commit)
        assert(dispatch_semaphore_wait(created, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0);
    dispatch_release(entered);
    dispatch_release(created);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        MTLCommandQueueDescriptor *descriptor = [MTLCommandQueueDescriptor new];
        assert(descriptor.maxCommandBufferCount == 64 && descriptor.logState == nil);
        descriptor.maxCommandBufferCount = 1;
        MTLCommandQueueDescriptor *copy = [descriptor copy];
        descriptor.maxCommandBufferCount = 0;
        assert(copy != descriptor && copy.maxCommandBufferCount == 1 && descriptor.maxCommandBufferCount == 0);
        if (argc == 2 && strcmp(argv[1], "--capacity") == 0) {
            id<MTLDevice> device = MTLCreateSystemDefaultDevice();
            assert(device != nil);
            id<MTLCommandQueue> queue = [device newCommandQueueWithDescriptor:copy];
            assert(queue != nil);
            checkCapacity(queue, NO);
            checkCapacity(queue, YES);
            [queue release];
            [device release];
            fputs("PASS command queue capacity across abandonment and completion\n", stderr);
        } else {
            assert(argc == 1);
            fputs("PASS Metal command queue descriptor defaults and copy\n", stderr);
        }
        [copy release];
        [descriptor release];
    }
    return 0;
}
