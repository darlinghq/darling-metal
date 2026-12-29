// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// MPSNDArray, MPSNDArrayDescriptor and MPSCommandBuffer: the descriptor's dimension order (a shape
// lists the outermost dimension first, dimension 0 is the innermost), packed and strided
// readBytes/writeBytes, arrays over a caller's buffer at an offset, the scalar initialiser, and a
// command buffer that commits and continues in a new one from the same queue.
// Exits 77 when there is no Metal device, like the other Metal guest tests.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void testDescriptor(void)
{
	MPSNDArrayDescriptor *d = [MPSNDArrayDescriptor descriptorWithDataType: MPSDataTypeFloat32 shape: @[ @2, @3, @4 ]];
	CHECK(d != nil);
	CHECK(d.numberOfDimensions == 3);
	CHECK([d lengthOfDimension: 0] == 4);
	CHECK([d lengthOfDimension: 1] == 3);
	CHECK([d lengthOfDimension: 2] == 2);
	CHECK([d lengthOfDimension: 5] == 1);
	CHECK([[d getShape] isEqualToArray: (@[ @2, @3, @4 ])]);

	NSUInteger sizes[2] = { 5, 7 };
	MPSNDArrayDescriptor *e = [MPSNDArrayDescriptor descriptorWithDataType: MPSDataTypeInt8 dimensionCount: 2 dimensionSizes: sizes];
	CHECK(e.dataType == MPSDataTypeInt8);
	CHECK([[e getShape] isEqualToArray: (@[ @7, @5 ])]);
	[e reshapeWithShape: @[ @35 ]];
	CHECK(e.numberOfDimensions == 1 && [e lengthOfDimension: 0] == 35);
	e.numberOfDimensions = 3;
	CHECK([[e getShape] isEqualToArray: (@[ @1, @1, @35 ])]);

	// no dimensions is a single scalar
	CHECK([MPSNDArrayDescriptor descriptorWithDataType: MPSDataTypeFloat32 shape: @[]].numberOfDimensions == 0);
}

static void testReadWrite(id<MTLDevice> device)
{
	MPSNDArrayDescriptor *d = [MPSNDArrayDescriptor descriptorWithDataType: MPSDataTypeFloat32 shape: @[ @2, @3 ]];
	MPSNDArray *a = [[MPSNDArray alloc] initWithDevice: device descriptor: d];
	CHECK(a != nil);
	CHECK(a.dataType == MPSDataTypeFloat32 && a.dataTypeSize == 4 && a.numberOfDimensions == 2);
	CHECK([a lengthOfDimension: 0] == 3 && [a lengthOfDimension: 1] == 2);
	CHECK(a.device == device);
	CHECK([a userBuffer] == nil);
	CHECK([a resourceSize] >= 6 * sizeof(float));

	float in[6] = { 1, 2, 3, 4, 5, 6 };
	[a writeBytes: in strideBytes: NULL];
	float out[6] = { 0 };
	[a readBytes: out strideBytes: NULL];
	CHECK(memcmp(in, out, sizeof(in)) == 0);

	// read into rows padded to 4 floats
	float padded[8];
	for (int i = 0; i < 8; i++)
		padded[i] = -1;
	NSInteger strides[2] = { sizeof(float), 4 * sizeof(float) };
	[a readBytes: padded strideBytes: strides];
	CHECK(padded[0] == 1 && padded[1] == 2 && padded[2] == 3 && padded[3] == -1);
	CHECK(padded[4] == 4 && padded[5] == 5 && padded[6] == 6 && padded[7] == -1);

	// write from a transposed (column-major) layout
	float columnMajor[6] = { 10, 40, 20, 50, 30, 60 };
	NSInteger transposed[2] = { 2 * sizeof(float), sizeof(float) };
	[a writeBytes: columnMajor strideBytes: transposed];
	[a readBytes: out strideBytes: NULL];
	CHECK(out[0] == 10 && out[1] == 20 && out[2] == 30 && out[3] == 40 && out[4] == 50 && out[5] == 60);
	[a release];

	MPSNDArray *s = [[MPSNDArray alloc] initWithDevice: device scalar: 2.5];
	float v = 0;
	[s readBytes: &v strideBytes: NULL];
	CHECK(v == 2.5f && s.numberOfDimensions == 1 && s.dataType == MPSDataTypeFloat32);
	[s release];
}

static void testUserBuffer(id<MTLDevice> device)
{
	int32_t values[8] = { 0, 0, 7, 8, 9, 10, 0, 0 };
	id<MTLBuffer> buffer = [device newBufferWithBytes: values length: sizeof(values) options: MTLResourceStorageModeShared];
	MPSNDArrayDescriptor *d = [MPSNDArrayDescriptor descriptorWithDataType: MPSDataTypeInt32 shape: @[ @4 ]];
	MPSNDArray *a = [[MPSNDArray alloc] initWithBuffer: buffer offset: 2 * sizeof(int32_t) descriptor: d];
	CHECK(a != nil);
	CHECK([a userBuffer] == buffer);
	int32_t out[4] = { 0 };
	[a readBytes: out strideBytes: NULL];
	CHECK(out[0] == 7 && out[1] == 8 && out[2] == 9 && out[3] == 10);
	int32_t in[4] = { 1, 2, 3, 4 };
	[a writeBytes: in strideBytes: NULL];
	int32_t *contents = (int32_t *)[buffer contents];
	CHECK(contents[1] == 0 && contents[2] == 1 && contents[5] == 4 && contents[6] == 0);
	[a release];

	// too small for the descriptor at that offset
	MPSNDArray *b = [[MPSNDArray alloc] initWithBuffer: buffer offset: 6 * sizeof(int32_t) descriptor: d];
	CHECK(b == nil);
	[buffer release];
}

static void testCommandBuffer(id<MTLCommandQueue> queue)
{
	MPSCommandBuffer *cb = [MPSCommandBuffer commandBufferFromCommandQueue: queue];
	CHECK(cb != nil);
	id<MTLCommandBuffer> root = cb.rootCommandBuffer;
	CHECK(root != nil && cb.commandBuffer == root);
	CHECK([cb conformsToProtocol: @protocol(MTLCommandBuffer)]);
	CHECK(cb.commandQueue == queue);
	CHECK(cb.device == queue.device);

	[cb commitAndContinue];
	// the root is the Metal command buffer that is live now, the one the next commitAndContinue commits
	CHECK(cb.rootCommandBuffer == cb.commandBuffer);
	CHECK(cb.rootCommandBuffer != root);
	CHECK(root.status >= MTLCommandBufferStatusCommitted);

	[cb commit];
	[cb waitUntilCompleted];
	CHECK(cb.commandBuffer.status == MTLCommandBufferStatusCompleted);
	[root waitUntilCompleted];
	CHECK(root.status == MTLCommandBufferStatusCompleted);

	id<MTLCommandBuffer> plain = [queue commandBuffer];
	MPSCommandBuffer *wrapped = [[MPSCommandBuffer alloc] initWithCommandBuffer: plain];
	CHECK(wrapped.commandBuffer == plain && wrapped.rootCommandBuffer == plain);
	[wrapped release];
}

int main(void)
{
	@autoreleasepool {
		testDescriptor();
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return failures ? 1 : 77;
		}
		testReadWrite(device);
		testUserBuffer(device);
		id<MTLCommandQueue> queue = [device newCommandQueue];
		testCommandBuffer(queue);
		// Measured on macOS 27.3, arm64.
		CHECK([[[MPSNDArrayAffineQuantizationDescriptor alloc] init] autorelease].quantizationDataType == MPSDataTypeInt8);
		MPSNDArrayStridedSlice *slice = [[[MPSNDArrayStridedSlice alloc] initWithDevice:device] autorelease];
		CHECK(slice.strides.dimensions[0] == 0 && slice.strides.dimensions[1] == 0);
		[queue release];
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
