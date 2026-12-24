// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// -resolveCounters:inRange:destinationBuffer:destinationOffset: of the timestamp counter set: it writes the same
// values as -resolveCounterRange:, in order with the commands around it. The behaviour is that of Apple's public
// documentation of MTLBlitCommandEncoder. Prints OK, SKIP or the failures.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		id<MTLCounterSet> timestamps = nil;
		for (id<MTLCounterSet> set in device.counterSets)
			if ([set.name isEqualToString:MTLCommonCounterSetTimestamp])
				timestamps = set;
		if (!timestamps) {
			printf("SKIP no timestamp counters\n");
			return 0;
		}
		MTLCounterSampleBufferDescriptor *descriptor = [[MTLCounterSampleBufferDescriptor new] autorelease];
		descriptor.counterSet = timestamps;
		descriptor.storageMode = MTLStorageModeShared;
		descriptor.sampleCount = 8;
		NSError *error = nil;
		id<MTLCounterSampleBuffer> samples = [device newCounterSampleBufferWithDescriptor:descriptor error:&error];
		CHECK(samples != nil);

		id<MTLCommandQueue> queue = [device newCommandQueue];
		id<MTLBuffer> work = [device newBufferWithLength:1 << 20 options:MTLResourceStorageModeShared];
		id<MTLBuffer> resolved = [device newBufferWithLength:512 options:MTLResourceStorageModeShared];
		id<MTLBuffer> copied = [device newBufferWithLength:512 options:MTLResourceStorageModeShared];
		memset(resolved.contents, 0xab, 512);

		MTLTimestamp cpuBefore = 0, gpuBefore = 0, cpuAfter = 0, gpuAfter = 0;
		[device sampleTimestamps:&cpuBefore gpuTimestamp:&gpuBefore];
		id<MTLCommandBuffer> commands = [queue commandBuffer];
		id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
		[blit sampleCountersInBuffer:samples atSampleIndex:0 withBarrier:YES];
		[blit fillBuffer:work range:NSMakeRange(0, work.length) value:1];
		[blit sampleCountersInBuffer:samples atSampleIndex:1 withBarrier:YES];
		[blit resolveCounters:samples inRange:NSMakeRange(0, 3) destinationBuffer:resolved destinationOffset:256];
		// the commands after the resolve see it
		[blit copyFromBuffer:resolved sourceOffset:256 toBuffer:copied destinationOffset:0 size:24];
		[blit endEncoding];
		[commands commit];
		[commands waitUntilCompleted];
		[device sampleTimestamps:&cpuAfter gpuTimestamp:&gpuAfter];
		CHECK(commands.status == MTLCommandBufferStatusCompleted);

		const MTLCounterResultTimestamp *out = (const MTLCounterResultTimestamp *)((const char *)resolved.contents + 256);
		const MTLCounterResultTimestamp *seen = copied.contents;
		NSData *data = [samples resolveCounterRange:NSMakeRange(0, 3)];
		CHECK(data.length == 3 * sizeof(MTLCounterResultTimestamp));
		const MTLCounterResultTimestamp *cpu = data.bytes;
		CHECK(out[0].timestamp != 0 && out[1].timestamp >= out[0].timestamp);
		CHECK(out[2].timestamp == 0);
		// a nanosecond value of ticks may round differently on the GPU and the CPU
		CHECK(llabs((long long)(out[0].timestamp - cpu[0].timestamp)) <= 2);
		CHECK(llabs((long long)(out[1].timestamp - cpu[1].timestamp)) <= 2);
		CHECK(seen[0].timestamp == out[0].timestamp && seen[1].timestamp == out[1].timestamp);
		// on the timeline of -sampleTimestamps:gpuTimestamp:
		CHECK(out[0].timestamp >= gpuBefore && out[1].timestamp <= gpuAfter);
		CHECK(((const uint8_t *)resolved.contents)[0] == 0xab && ((const uint8_t *)resolved.contents)[280] == 0xab);

		if (!failures)
			printf("OK\n");
		return failures != 0;
	}
}
