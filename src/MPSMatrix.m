// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

// The matrix half of MetalPerformanceShaders: a matrix's shape and element type, a matrix over a
// Metal buffer, and the multiply over two of them. The multiply runs as a Metal compute kernel: the
// shader below is compiled by the device on the first encode and dispatched like any other kernel,
// so the product lands in the result matrix's buffer when the
// command buffer runs.

#import <Foundation/Foundation.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

// Whether a Metal device can run MPS. The matrix kernels are ordinary compute kernels, so a device
// that hands out command buffers runs them.
BOOL MPSSupportsMTLDevice(id<MTLDevice> device) {
    return device != nil;
}

// The multiply kernel. left is resultRows x interiorColumns (interiorColumns x resultRows when
// transposed), right is interiorColumns x resultColumns (resultColumns x interiorColumns when
// transposed), and the result is resultRows x resultColumns. The strides are the row distances of
// the matrices' descriptors, so a matrix whose rows are padded is read correctly.
//
// The result is alpha * (left * right) + beta * result, the arithmetic MPS documents for
// MPSMatrixMultiplication. beta == 0 leaves the previous contents of the result out, so an
// uninitialised buffer cannot contribute.
static NSString* const kMPSMatrixMultiplySource = @""
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "\n"
    "kernel void darling_mps_matrix_multiply(\n"
    "    device const float* left            [[buffer(0)]],\n"
    "    device const float* right           [[buffer(1)]],\n"
    "    device float*       result          [[buffer(2)]],\n"
    "    constant uint&      rows            [[buffer(3)]],\n"
    "    constant uint&      columns         [[buffer(4)]],\n"
    "    constant uint&      interior        [[buffer(5)]],\n"
    "    constant uint&      leftRowStride   [[buffer(6)]],\n"
    "    constant uint&      rightRowStride  [[buffer(7)]],\n"
    "    constant uint&      resultRowStride [[buffer(8)]],\n"
    "    constant uint&      transposeLeft   [[buffer(9)]],\n"
    "    constant uint&      transposeRight  [[buffer(10)]],\n"
    "    constant float&     alpha           [[buffer(11)]],\n"
    "    constant float&     beta            [[buffer(12)]],\n"
    "    uint2 gid [[thread_position_in_grid]])\n"
    "{\n"
    "    if (gid.x >= columns || gid.y >= rows) {\n"
    "        return;\n"
    "    }\n"
    "\n"
    "    float sum = 0.0f;\n"
    "    for (uint k = 0; k < interior; ++k) {\n"
    "        float a = transposeLeft ? left[k * leftRowStride + gid.y]\n"
    "                                : left[gid.y * leftRowStride + k];\n"
    "        float b = transposeRight ? right[gid.x * rightRowStride + k]\n"
    "                                 : right[k * rightRowStride + gid.x];\n"
    "        sum += a * b;\n"
    "    }\n"
    "\n"
    "    device float* out = result + gid.y * resultRowStride + gid.x;\n"
    "    if (beta == 0.0f) {\n"
    "        out[0] = alpha * sum;\n"
    "    } else {\n"
    "        out[0] = alpha * sum + beta * out[0];\n"
    "    }\n"
    "}\n";

@implementation MPSMatrixDescriptor

@synthesize rows = _rows;
@synthesize columns = _columns;
@synthesize rowBytes = _rowBytes;
@synthesize dataType = _dataType;

+ (instancetype)matrixDescriptorWithRows: (NSUInteger)rows
                                 columns: (NSUInteger)columns
                                rowBytes: (NSUInteger)rowBytes
                                dataType: (MPSDataType)dataType
{
    MPSMatrixDescriptor *descriptor = [[[self alloc] init] autorelease];
    if (descriptor == nil)
        return nil;

    descriptor->_rows = rows;
    descriptor->_columns = columns;
    descriptor->_rowBytes = rowBytes;
    descriptor->_dataType = dataType;
    return descriptor;
}

@end

@implementation MPSMatrix

@synthesize data = _data;
@synthesize matrixDescriptor = _matrixDescriptor;
@synthesize rows = _rows;
@synthesize columns = _columns;
@synthesize dataType = _dataType;

- (instancetype)initWithBuffer: (id<MTLBuffer>)buffer descriptor: (MPSMatrixDescriptor *)descriptor
{
    self = [super init];
    if (self == nil)
        return nil;

    _data = [buffer retain];
    _matrixDescriptor = [descriptor retain];
    _rows = descriptor.rows;
    _columns = descriptor.columns;
    _dataType = descriptor.dataType;
    return self;
}

- (void)dealloc
{
    [_data release];
    [_matrixDescriptor release];
    [super dealloc];
}

- (NSUInteger)rowBytes
{
    return _matrixDescriptor.rowBytes;
}

@end

@implementation MPSMatrixMultiplication

@synthesize transposeLeft = _transposeLeft;
@synthesize transposeRight = _transposeRight;
@synthesize resultRows = _resultRows;
@synthesize resultColumns = _resultColumns;
@synthesize interiorColumns = _interiorColumns;
@synthesize alpha = _alpha;
@synthesize beta = _beta;

- (instancetype)initWithDevice: (id<MTLDevice>)device
                 transposeLeft: (BOOL)transposeLeft
                transposeRight: (BOOL)transposeRight
                    resultRows: (NSUInteger)resultRows
                 resultColumns: (NSUInteger)resultColumns
               interiorColumns: (NSUInteger)interiorColumns
                         alpha: (double)alpha
                          beta: (double)beta
{
    self = [super init];
    if (self == nil)
        return nil;

    _device = [device retain];
    _transposeLeft = transposeLeft;
    _transposeRight = transposeRight;
    _resultRows = resultRows;
    _resultColumns = resultColumns;
    _interiorColumns = interiorColumns;
    _alpha = alpha;
    _beta = beta;
    return self;
}

- (void)dealloc
{
    [_pipelineState release];
    [_pipelineError release];
    [_device release];
    [super dealloc];
}

// The kernel is compiled and its pipeline state made on the first encode, by the device this object
// was created with, and kept for the ones after it.
- (BOOL)preparePipeline
{
    if (_pipelineState != nil)
        return YES;
    if (_pipelineError != nil)
        return NO;
    if (_device == nil) {
        _pipelineError = [[NSError errorWithDomain: NSGenericException
                                              code: 0
                                          userInfo: @{ NSLocalizedDescriptionKey: @"MPSMatrixMultiplication has no device to compile its kernel with" }] retain];
        return NO;
    }

    NSError *error = nil;
    id<MTLLibrary> library = [_device newLibraryWithSource: kMPSMatrixMultiplySource
                                                   options: nil
                                                     error: &error];
    if (library == nil) {
        _pipelineError = [error retain] ?: [[NSError errorWithDomain: NSGenericException
                                                                code: 0
                                                            userInfo: @{ NSLocalizedDescriptionKey: @"the device did not compile the matrix multiply kernel" }] retain];
        return NO;
    }

    id<MTLFunction> function = [library newFunctionWithName: @"darling_mps_matrix_multiply"];
    [library release];
    if (function == nil) {
        _pipelineError = [[NSError errorWithDomain: NSGenericException
                                              code: 0
                                          userInfo: @{ NSLocalizedDescriptionKey: @"the compiled library has no matrix multiply kernel" }] retain];
        return NO;
    }

    _pipelineState = [[_device newComputePipelineStateWithFunction: function error: &error] retain];
    [function release];
    if (_pipelineState == nil) {
        _pipelineError = [error retain] ?: [[NSError errorWithDomain: NSGenericException
                                                                code: 0
                                                            userInfo: @{ NSLocalizedDescriptionKey: @"the device did not make a pipeline state for the matrix multiply kernel" }] retain];
        return NO;
    }

    return YES;
}

- (void)encodeToCommandBuffer: (id<MTLCommandBuffer>)commandBuffer
                  leftMatrix: (MPSMatrix *)leftMatrix
                 rightMatrix: (MPSMatrix *)rightMatrix
                resultMatrix: (MPSMatrix *)resultMatrix
{
    if (leftMatrix.dataType != MPSDataTypeFloat32 ||
        rightMatrix.dataType != MPSDataTypeFloat32 ||
        resultMatrix.dataType != MPSDataTypeFloat32) {
        [NSException raise: NSInvalidArgumentException
                    format: @"MPSMatrixMultiplication only multiplies MPSDataTypeFloat32 matrices; "
                           @"left is %u, right is %u and result is %u",
                           (unsigned) leftMatrix.dataType, (unsigned) rightMatrix.dataType,
                           (unsigned) resultMatrix.dataType];
    }

    if (![self preparePipeline]) {
        // The kernel could not be built, so there is nothing to dispatch. The command buffer carries
        // the reason to whoever commits it rather than the product being computed anywhere else.
        [NSException raise: NSGenericException
                    format: @"MPSMatrixMultiplication could not make its pipeline: %@",
                           _pipelineError.localizedDescription ?: @"unknown error"];
    }

    NSUInteger leftRowStride = leftMatrix.rowBytes / sizeof(float);
    NSUInteger rightRowStride = rightMatrix.rowBytes / sizeof(float);
    NSUInteger resultRowStride = resultMatrix.rowBytes / sizeof(float);
    uint32_t rows = (uint32_t) _resultRows;
    uint32_t columns = (uint32_t) _resultColumns;
    uint32_t interior = (uint32_t) _interiorColumns;
    uint32_t leftStride = (uint32_t) leftRowStride;
    uint32_t rightStride = (uint32_t) rightRowStride;
    uint32_t resultStride = (uint32_t) resultRowStride;
    uint32_t transposeLeft = _transposeLeft ? 1 : 0;
    uint32_t transposeRight = _transposeRight ? 1 : 0;
    float alpha = (float) _alpha;
    float beta = (float) _beta;

    id<MTLComputeCommandEncoder> encoder = [commandBuffer computeCommandEncoder];
    [encoder setComputePipelineState: _pipelineState];
    [encoder setBuffer: leftMatrix.data offset: 0 atIndex: 0];
    [encoder setBuffer: rightMatrix.data offset: 0 atIndex: 1];
    [encoder setBuffer: resultMatrix.data offset: 0 atIndex: 2];
    [encoder setBytes: &rows length: sizeof(rows) atIndex: 3];
    [encoder setBytes: &columns length: sizeof(columns) atIndex: 4];
    [encoder setBytes: &interior length: sizeof(interior) atIndex: 5];
    [encoder setBytes: &leftStride length: sizeof(leftStride) atIndex: 6];
    [encoder setBytes: &rightStride length: sizeof(rightStride) atIndex: 7];
    [encoder setBytes: &resultStride length: sizeof(resultStride) atIndex: 8];
    [encoder setBytes: &transposeLeft length: sizeof(transposeLeft) atIndex: 9];
    [encoder setBytes: &transposeRight length: sizeof(transposeRight) atIndex: 10];
    [encoder setBytes: &alpha length: sizeof(alpha) atIndex: 11];
    [encoder setBytes: &beta length: sizeof(beta) atIndex: 12];

    // One thread per element of the result, in 16x16 threadgroups.
    MTLSize threadsPerThreadgroup = MTLSizeMake(16, 16, 1);
    MTLSize threadgroups = MTLSizeMake((_resultColumns + 15) / 16, (_resultRows + 15) / 16, 1);
    [encoder dispatchThreadgroups: threadgroups threadsPerThreadgroup: threadsPerThreadgroup];
    [encoder endEncoding];
}

@end