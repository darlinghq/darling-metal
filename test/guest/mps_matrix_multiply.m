// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSMatrixMultiplication: a Metal compute kernel does the multiply. The checks are the
// documented contract of MPSMatrixMultiplication: result = alpha * (left * right) + beta * result,
// with transposeLeft/transposeRight selecting whether a source matrix is read transposed,
// and each matrix read at its descriptor's rowBytes. Expected values are plain arithmetic.
// Exits 77 when there is no Metal device, like the other Metal guest tests.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

@interface MPSMatrixMultiplication (DarlingLegacyGetters)
@property (nonatomic, readonly) BOOL transposeLeft;
@property (nonatomic, readonly) BOOL transposeRight;
@property (nonatomic, readonly) NSUInteger resultRows;
@property (nonatomic, readonly) NSUInteger resultColumns;
@property (nonatomic, readonly) NSUInteger interiorColumns;
@property (nonatomic, readonly) double alpha;
@property (nonatomic, readonly) double beta;
@end

#include <math.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECKCLOSE(got, want) do { \
	float _g = (got), _w = (want); \
	if (!(fabsf(_g - _w) <= 1e-4f * (1.0f + fabsf(_w)))) { \
		printf("FAIL line %d: got %f want %f\n", __LINE__, (double)_g, (double)_w); failures++; \
	} \
} while (0)

static MPSMatrix* matrix(id<MTLDevice> device, const float* values, NSUInteger rows, NSUInteger columns,
	NSUInteger rowFloats, float padValue)
{
	NSUInteger count = rows * rowFloats;
	float* p = (float*)calloc(count, sizeof(float));
	for (NSUInteger i = 0; i < count; i++)
		p[i] = padValue;
	for (NSUInteger r = 0; r < rows; r++)
		for (NSUInteger c = 0; c < columns; c++)
			p[r * rowFloats + c] = values[r * columns + c];
	// NoCopy keeps the same memory for reading the result back through contents. If it cannot be
	// imported, fall back to a copied buffer and the caller must not leak p in that case (it does not
	// matter for a short-lived test, but use the copied path instead).
	id<MTLBuffer> buffer = [device newBufferWithBytesNoCopy: p
		length: count * sizeof(float)
		options: MTLResourceStorageModeShared
		deallocator: ^(void* pointer, NSUInteger length) { free(pointer); }];
	if (buffer == nil) {
		buffer = [device newBufferWithBytes: p length: count * sizeof(float) options: MTLResourceStorageModeShared];
		free(p);
	}
	MPSMatrixDescriptor* desc = [MPSMatrixDescriptor matrixDescriptorWithRows: rows
		columns: columns
		rowBytes: rowFloats * sizeof(float)
		dataType: MPSDataTypeFloat32];
	return [[[MPSMatrix alloc] initWithBuffer: buffer descriptor: desc] autorelease];
}

static void runCase(id<MTLDevice> device, id<MTLCommandQueue> queue,
	BOOL transposeLeft, BOOL transposeRight, double alpha, double beta)
{
	// A is 2x3, B is 3x2, C0 is 2x2. With transposes the stored matrices swap shape.
	const float A[6] = { 1, 2, 3, 4, 5, 6 };
	const float B[6] = { 7, 8, 9, 10, 11, 12 };
	const float C0[4] = { 100, 200, 300, 400 };
	const NSUInteger inner = 3;

	NSUInteger aRows = transposeLeft ? inner : 2, aCols = transposeLeft ? 2 : inner;
	NSUInteger bRows = transposeRight ? 2 : inner, bCols = transposeRight ? inner : 2;
	// Row strides are padded by two floats with a sentinel; reading the padding would show.
	MPSMatrix* left = matrix(device, A, aRows, aCols, aCols + 2, 999.0f);
	MPSMatrix* right = matrix(device, B, bRows, bCols, bCols + 2, -999.0f);
	MPSMatrix* result = matrix(device, C0, 2, 2, 4, 777.0f);

	MPSMatrixMultiplication* mm = [[MPSMatrixMultiplication alloc]
		initWithDevice: device
		transposeLeft: transposeLeft
		transposeRight: transposeRight
		resultRows: 2
		resultColumns: 2
		interiorColumns: inner
		alpha: alpha
		beta: beta];

	CHECK(mm.transposeLeft == transposeLeft);
	CHECK(mm.transposeRight == transposeRight);
	CHECK(mm.resultRows == 2 && mm.resultColumns == 2 && mm.interiorColumns == inner);
	CHECK(mm.alpha == alpha && mm.beta == beta);

	id<MTLCommandBuffer> commands = [queue commandBuffer];
	[mm encodeToCommandBuffer: commands leftMatrix: left rightMatrix: right resultMatrix: result];
	[commands commit];
	[commands waitUntilCompleted];
	CHECK(commands.status == MTLCommandBufferStatusCompleted);
	if (commands.error)
		printf("command buffer error: %s\n", [[commands.error description] UTF8String]);

	const float* out = (const float*)[result.data contents];
	for (NSUInteger r = 0; r < 2; r++) {
		for (NSUInteger c = 0; c < 2; c++) {
			float sum = 0;
			for (NSUInteger k = 0; k < inner; k++) {
				float a = transposeLeft ? A[k * 2 + r] : A[r * inner + k];
				float b = transposeRight ? B[c * inner + k] : B[k * 2 + c];
				sum += a * b;
			}
			float want = (float)(alpha * sum + beta * C0[r * 2 + c]);
			CHECKCLOSE(out[r * 4 + c], want);
		}
	}
	[mm release];
}

int main(void)
{
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 77;
		}
		CHECK(MPSSupportsMTLDevice(device) == YES);
		CHECK(MPSSupportsMTLDevice(nil) == NO);

		id<MTLCommandQueue> queue = [device newCommandQueue];
		CHECK(queue != nil);

		// Plain product, both transposes, and alpha/beta scaling (beta == 0 must not read C0).
		runCase(device, queue, NO, NO, 1.0, 0.0);
		runCase(device, queue, YES, NO, 1.0, 0.0);
		runCase(device, queue, NO, YES, 1.0, 0.0);
		runCase(device, queue, YES, YES, 2.0, 0.5);
		runCase(device, queue, NO, NO, -0.25, 3.0);
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
