// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// AssertMacros.h, which Foundation brings in, has a macro of this name
#undef check

#if __OBJC2__
static void check(BOOL condition, const char *name) {
    if (!condition) {
        fprintf(stderr, "FAIL %s\n", name);
        exit(1);
    }
}

static MPSNDArray *array(id<MTLDevice> device, MPSDataType type, MPSShape *shape, void *bytes) {
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:type shape:shape];
    MPSNDArray *result = [[[MPSNDArray alloc] initWithDevice:device descriptor:descriptor] autorelease];
    if (bytes) {
        [result writeBytes:bytes strideBytes:NULL];
    }
    return result;
}

static void complete(id<MTLCommandBuffer> commandBuffer) {
    [commandBuffer commit];
    [commandBuffer waitUntilCompleted];
    check(commandBuffer.status == MTLCommandBufferStatusCompleted, "Metal command buffer completed");
}

static void floats(MPSNDArray *result, const float *expected, NSUInteger count, const char *label) {
    float actual[32];
    check(result.dataType == MPSDataTypeFloat32 && count <= sizeof(actual) / sizeof(*actual), label);
    [result readBytes:actual strideBytes:NULL];
    check(memcmp(actual, expected, count * sizeof(*expected)) == 0, label);
}

@interface NDArrayTestAllocator : NSObject <MPSNDArrayAllocator>
@property (nonatomic) NSUInteger calls;
@end

@implementation NDArrayTestAllocator
- (MPSNDArray *)arrayForCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
    arrayDescriptor:(MPSNDArrayDescriptor *)descriptor kernel:(MPSKernel *)kernel {
    self.calls++;
    return [[[MPSNDArray alloc] initWithDevice:commandBuffer.device descriptor:descriptor] autorelease];
}
@end

static void testGather(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSNDArrayGather *gather = [[[MPSNDArrayGather alloc] initWithDevice:device] autorelease];
    check(gather.axis == 0 && gather.primaryOffsets.dimensions[1] == 0 && gather.secondaryStrides.dimensions[15] == 1,
          "gather defaults and binary geometry");
    NDArrayTestAllocator *allocator = [[[NDArrayTestAllocator alloc] init] autorelease];
    gather.destinationArrayAllocator = allocator;
    gather.axis = 1;
    MPSNDArray *source = array(device, MPSDataTypeFloat32, @[@3, @2], (float[]){1, 2, 3, 4, 5, 6});
    MPSNDArray *indices = array(device, MPSDataTypeInt32, @[@3], (int[]){2, 0, 2});
    MPSNDArray *incoming = array(device, MPSDataTypeFloat32, @[@3, @2], (float[]){1, 2, 3, 4, 5, 6});
    id<MTLCommandBuffer> command = [queue commandBuffer];
    MPSState *state = nil;
    MPSNDArray *result = [gather encodeToCommandBuffer:command primarySourceArray:source secondarySourceArray:indices
        resultState:&state outputStateIsTemporary:YES];
    check(allocator.calls == 1 && [state isKindOfClass:[MPSNDArrayGatherGradientState class]] &&
          state.isTemporary && state.readCount == 1, "gather allocator and temporary state");
    gather.axis = 0;
    MPSNDArrayGatherGradient *gradient = [[[MPSNDArrayGatherGradient alloc] initWithDevice:device] autorelease];
    gradient.destinationArrayAllocator = allocator;
    MPSNDArray *back = [gradient encodeToCommandBuffer:command primarySourceArray:source secondarySourceArray:indices
        sourceGradient:incoming gradientState:state];
    check(state.readCount == 0 && allocator.calls == 2, "gather gradient consumed its state");
    complete(command);
    floats(result, (float[]){5, 6, 1, 2, 5, 6}, 6, "gather changed the selected dimension");
    floats(back, (float[]){3, 4, 0, 0, 6, 8}, 6, "gather gradient used the recorded axis and accumulated repeated indices");
}

static void testSlice(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSNDArrayStridedSlice *slice = [[[MPSNDArrayStridedSlice alloc] initWithDevice:device] autorelease];
    slice.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArrayOffsets strides = slice.strides;
    strides.dimensions[0] = 2;
    slice.strides = strides;
    MPSNDArray *source = array(device, MPSDataTypeFloat32, @[@5], (float[]){1, 4, 6, 8, 10});
    MPSNDArray *incoming = array(device, MPSDataTypeFloat32, @[@3], (float[]){5, 9, 3});
    id<MTLCommandBuffer> command = [queue commandBuffer];
    MPSState *state = nil;
    MPSNDArray *result = [slice encodeToCommandBuffer:command sourceArray:source resultState:&state outputStateIsTemporary:NO];
    check(state != nil && !state.isTemporary, "persistent slice state");
    strides.dimensions[0] = 1;
    slice.strides = strides;
    MPSNDArrayStridedSliceGradient *gradient = [[[MPSNDArrayStridedSliceGradient alloc] initWithDevice:device] autorelease];
    gradient.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArray *back = [gradient encodeToCommandBuffer:command sourceArray:source sourceGradient:incoming gradientState:state];
    complete(command);
    floats(result, (float[]){1, 6, 10}, 3, "stride-two slice");
    floats(back, (float[]){5, 0, 9, 0, 3}, 5, "slice gradient used the recorded stride");
}

static void testMatrix(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSNDArrayMatrixMultiplication *matrix = [[[MPSNDArrayMatrixMultiplication alloc] initWithDevice:device sourceCount:3] autorelease];
    check(matrix.alpha == 1 && matrix.beta == 1, "matrix defaults");
    matrix.alpha = 0.5;
    matrix.beta = 2;
    matrix.label = @"matrix kernel";
    matrix.options = MPSKernelOptionsSkipAPIValidation;
    matrix.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArrayMatrixMultiplication *copy = [[matrix copyWithZone:NULL device:device] autorelease];
    check(copy.alpha == matrix.alpha && copy.beta == matrix.beta && copy.options == matrix.options &&
        [copy.label isEqualToString:matrix.label] && copy.destinationArrayAllocator == matrix.destinationArrayAllocator,
        "matrix copy configuration");
    matrix.options = 0;
    NSError *error = nil;
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:matrix requiringSecureCoding:YES error:&error];
    MPSNDArrayMatrixMultiplication *decoded = [MPSKeyedUnarchiver unarchivedObjectOfClass:[matrix class] fromData:archive
        device:device error:&error];
    check(!error && decoded && decoded.alpha == matrix.alpha && decoded.beta == matrix.beta &&
        [decoded.label isEqualToString:matrix.label], "matrix secure coding");
    MPSNDArray *a = array(device, MPSDataTypeFloat32, @[@2, @3], (float[]){1, 2, 3, 4, 5, 6});
    MPSNDArray *b = array(device, MPSDataTypeFloat32, @[@3, @2], (float[]){1, 3, 2, 4, 3, 5});
    MPSNDArray *c = array(device, MPSDataTypeFloat32, @[@2, @2], (float[]){1, 2, 3, 4});
    id<MTLCommandBuffer> command = [queue commandBuffer];
    MPSNDArray *result = [decoded encodeToCommandBuffer:command sourceArrays:@[a, b, c]];
    complete(command);
    floats(result, (float[]){9, 17, 22, 39}, 4, "matrix alpha/beta operation");
}

API_AVAILABLE(macos(15.0))
static void testIdentityAndQuantization(id<MTLDevice> device, id<MTLCommandQueue> queue) {
    MPSNDArrayIdentity *identity = [[[MPSNDArrayIdentity alloc] initWithDevice:device] autorelease];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    MPSNDArray *source = array(device, MPSDataTypeFloat32, @[@6], (float[]){1, 2, 3, 4, 5, 6});
    MPSNDArray *alias = [identity reshapeWithCommandBuffer:nil sourceArray:source shape:@[@2, @3] destinationArray:nil];
    check(alias != nil && [alias lengthOfDimension:0] == 3 && [alias lengthOfDimension:1] == 2, "persistent reshape alias");
    MPSNDArrayDescriptor *descriptor = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@6]];
    MPSTemporaryNDArray *temporary = [MPSTemporaryNDArray temporaryNDArrayWithCommandBuffer:command descriptor:descriptor];
    [identity encodeToCommandBuffer:command sourceArray:source destinationArray:temporary];
    MPSTemporaryNDArray *view = (MPSTemporaryNDArray *)[identity reshapeWithCommandBuffer:command sourceArray:temporary
        shape:@[@2, @3] destinationArray:nil];
    check([view isKindOfClass:[MPSTemporaryNDArray class]] && view.readCount == 1 && temporary.readCount == 0, "temporary reshape alias");
    MPSNDArray *copy = array(device, MPSDataTypeFloat32, @[@3, @2], NULL);
    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    MPSNDArray *copied = [identity reshapeWithCommandEncoder:encoder commandBuffer:command sourceArray:view
        shape:@[@3, @2] destinationArray:copy];
    check(copied == copy && view.readCount == 0, "reshape through caller's encoder consumed its source");
    MPSNDArray *overlap = array(device, MPSDataTypeFloat32, @[@2, @3], (float[]){1, 2, 3, 4, 5, 6});
    MPSNDArrayDescriptor *transpose = [MPSNDArrayDescriptor descriptorWithDataType:MPSDataTypeFloat32 shape:@[@2, @3]];
    [transpose transposeDimension:0 withDimension:1];
    MPSNDArray *overlapView = [overlap arrayViewWithDescriptor:transpose];
    check(overlapView != nil, "transpose view for overlapping reshape");
    [identity reshapeWithCommandEncoder:encoder commandBuffer:command sourceArray:overlap
        shape:@[@3, @2] destinationArray:overlapView];
    [encoder endEncoding];

    MPSNDArrayQuantizationDescriptor *base = [[[MPSNDArrayQuantizationDescriptor alloc] init] autorelease];
    check(base.quantizationDataType == MPSDataTypeUInt8 && base.quantizationScheme == MPSNDArrayQuantizationTypeNone,
        "base quantization descriptor");
    MPSNDArrayAffineQuantizationDescriptor *config = [[[MPSNDArrayAffineQuantizationDescriptor alloc]
        initWithDataType:MPSDataTypeInt4 hasZeroPoint:NO hasMinValue:YES] autorelease];
    config.implicitZeroPoint = true;
    MPSNDArrayAffineQuantizationDescriptor *configurationCopy = [[config copy] autorelease];
    check(configurationCopy.implicitZeroPoint && configurationCopy.hasMinValue &&
        configurationCopy.quantizationScheme == MPSNDArrayQuantizationTypeAffine, "affine descriptor copy");
    MPSNDArrayAffineInt4Dequantize *affine = [[[MPSNDArrayAffineInt4Dequantize alloc]
        initWithDevice:device quantizationDescriptor:config] autorelease];
    affine.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArray *packed = array(device, MPSDataTypeInt4, @[@4], (unsigned char[]){0x80, 0xf9});
    MPSNDArray *scale = array(device, MPSDataTypeFloat32, @[@1], (float[]){2});
    MPSNDArray *minimum = array(device, MPSDataTypeFloat32, @[@1], (float[]){1});
    MPSNDArray *dequantized = [affine encodeToCommandBuffer:command sourceArrays:@[packed, scale, minimum]];

    float tableValues[256], vectorValues[512];
    for (NSUInteger i = 0; i < 256; i++) {
        tableValues[i] = (float)i + 3;
        vectorValues[2 * i] = (float)i;
        vectorValues[2 * i + 1] = (float)i + 1;
    }
    MPSNDArray *table = array(device, MPSDataTypeFloat32, @[@256], tableValues);
    MPSNDArray *vectorTable = array(device, MPSDataTypeFloat32, @[@256, @2], vectorValues);
    MPSNDArray *codes = array(device, MPSDataTypeUInt8, @[@3], (unsigned char[]){1, 5, 8});
    MPSNDArrayLUTDequantize *lut = [[[MPSNDArrayLUTDequantize alloc] initWithDevice:device] autorelease];
    lut.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArray *lookedUp = [lut encodeToCommandBuffer:command sourceArrays:@[codes, table]];
    MPSNDArrayVectorLUTDequantize *vector = [[[MPSNDArrayVectorLUTDequantize alloc] initWithDevice:device axis:1] autorelease];
    vector.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArray *vectors = [vector encodeToCommandBuffer:command sourceArrays:@[codes, vectorTable]];

    MPSNDArrayLUTQuantizationDescriptor *lutDescriptor = [[[MPSNDArrayLUTQuantizationDescriptor alloc]
        initWithDataType:MPSDataTypeUInt8] autorelease];
    MPSNDArrayQuantizedMatrixMultiplication *matrix = [[[MPSNDArrayQuantizedMatrixMultiplication alloc]
        initWithDevice:device leftQuantizationDescriptor:lutDescriptor rightQuantizationDescriptor:nil] autorelease];
    matrix.destinationArrayAllocator = [MPSNDArray defaultAllocator];
    MPSNDArray *left = array(device, MPSDataTypeUInt8, @[@1, @3], (unsigned char[]){1, 5, 8});
    MPSNDArray *right = array(device, MPSDataTypeFloat32, @[@3, @1], (float[]){2, 3, 4});
    MPSNDArray *product = [matrix encodeToCommandBuffer:command sourceArrays:@[left, right, table]];
    complete(command);
    floats(copy, (float[]){1, 2, 3, 4, 5, 6}, 6, "temporary alias reshaped to destination");
    floats(overlap, (float[]){1, 3, 5, 2, 4, 6}, 6, "overlapping transpose copy");
    floats(dequantized, (float[]){-15, 1, 3, 15}, 4, "affine Int4 dequantization");
    floats(lookedUp, (float[]){4, 8, 11}, 3, "scalar lookup");
    floats(vectors, (float[]){1, 5, 8, 2, 6, 9}, 6, "vector lookup");
    floats(product, (float[]){76}, 1, "lookup matrix multiplication");
}
#endif

int main(void) {
#if __OBJC2__
    @autoreleasepool {
        id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
        check(MPSSupportsMTLDevice(device), "MPS-capable Metal device");
        id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
        testGather(device, queue);
        testSlice(device, queue);
        testMatrix(device, queue);
        testIdentityAndQuantization(device, queue);
        puts("PASS NDArray kernels");
    }
#endif
    return 0;
}
