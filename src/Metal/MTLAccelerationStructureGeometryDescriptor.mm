// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLAccelerationStructureGeometryDescriptor.h>

#if __LP64__


@implementation MTLAccelerationStructureGeometryDescriptor

@synthesize allowDuplicateIntersectionFunctionInvocation = _allowDuplicateIntersectionFunctionInvocation;
@synthesize intersectionFunctionTableOffset = _intersectionFunctionTableOffset;
@synthesize label = _label;
@synthesize opaque = _opaque;
@synthesize primitiveDataBuffer = _primitiveDataBuffer;
@synthesize primitiveDataBufferOffset = _primitiveDataBufferOffset;
@synthesize primitiveDataElementSize = _primitiveDataElementSize;
@synthesize primitiveDataStride = _primitiveDataStride;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_allowDuplicateIntersectionFunctionInvocation = YES;
	}
	return self;
}

- (void)dealloc
{
	[_label release];
	[_primitiveDataBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureGeometryDescriptor* copy = [[[self class] allocWithZone: zone] init];

	copy.allowDuplicateIntersectionFunctionInvocation = _allowDuplicateIntersectionFunctionInvocation;
	copy.intersectionFunctionTableOffset = _intersectionFunctionTableOffset;
	copy.label = _label;
	copy.opaque = _opaque;
	copy.primitiveDataBuffer = _primitiveDataBuffer;
	copy.primitiveDataBufferOffset = _primitiveDataBufferOffset;
	copy.primitiveDataElementSize = _primitiveDataElementSize;
	copy.primitiveDataStride = _primitiveDataStride;

	return copy;
}

@end

// Every subclass below is a bag of stored values with an independent copy, so
// the two are written out per class rather than generated: a macro that walked
// the property list would need either a runtime property walk or a hand-kept
// list of names, and either would be a second place to forget one. Each -copy
// names every property its class declares, so a property added to a header
// without a line here fails to compile at the -copyWithZone: that omits it only
// if the compiler is told to warn, which is why each class re-declares its
// properties as @synthesize: a missing @synthesize is a warning, not an error,
// so the copy is the place that is checked by the compiler reading it.

@implementation MTLAccelerationStructureTriangleGeometryDescriptor

@synthesize vertexBuffer = _vertexBuffer;
@synthesize vertexBufferOffset = _vertexBufferOffset;
@synthesize vertexStride = _vertexStride;
@synthesize vertexFormat = _vertexFormat;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexBufferOffset = _indexBufferOffset;
@synthesize indexType = _indexType;
@synthesize triangleCount = _triangleCount;
@synthesize transformationMatrixBuffer = _transformationMatrixBuffer;
@synthesize transformationMatrixBufferOffset = _transformationMatrixBufferOffset;
@synthesize transformationMatrixLayout = _transformationMatrixLayout;

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_vertexFormat = MTLAttributeFormatFloat3;
		_indexType = MTLIndexTypeUInt32;
	}
	return self;
}

- (void)dealloc
{
	[_vertexBuffer release];
	[_indexBuffer release];
	[_transformationMatrixBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureTriangleGeometryDescriptor* copy = static_cast<MTLAccelerationStructureTriangleGeometryDescriptor*>([super copyWithZone: zone]);

	copy.vertexBuffer = _vertexBuffer;
	copy.vertexBufferOffset = _vertexBufferOffset;
	copy.vertexStride = _vertexStride;
	copy.vertexFormat = _vertexFormat;
	copy.indexBuffer = _indexBuffer;
	copy.indexBufferOffset = _indexBufferOffset;
	copy.indexType = _indexType;
	copy.triangleCount = _triangleCount;
	copy.transformationMatrixBuffer = _transformationMatrixBuffer;
	copy.transformationMatrixBufferOffset = _transformationMatrixBufferOffset;
	copy.transformationMatrixLayout = _transformationMatrixLayout;

	return copy;
}

@end

@implementation MTLAccelerationStructureBoundingBoxGeometryDescriptor

@synthesize boundingBoxBuffer = _boundingBoxBuffer;
@synthesize boundingBoxBufferOffset = _boundingBoxBufferOffset;
@synthesize boundingBoxStride = _boundingBoxStride;
@synthesize boundingBoxCount = _boundingBoxCount;

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_boundingBoxStride = 24;
	}
	return self;
}

- (void)dealloc
{
	[_boundingBoxBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureBoundingBoxGeometryDescriptor* copy = static_cast<MTLAccelerationStructureBoundingBoxGeometryDescriptor*>([super copyWithZone: zone]);

	copy.boundingBoxBuffer = _boundingBoxBuffer;
	copy.boundingBoxBufferOffset = _boundingBoxBufferOffset;
	copy.boundingBoxStride = _boundingBoxStride;
	copy.boundingBoxCount = _boundingBoxCount;

	return copy;
}

@end

@implementation MTLAccelerationStructureMotionTriangleGeometryDescriptor

@synthesize vertexBuffers = _vertexBuffers;
@synthesize vertexStride = _vertexStride;
@synthesize vertexFormat = _vertexFormat;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexBufferOffset = _indexBufferOffset;
@synthesize indexType = _indexType;
@synthesize triangleCount = _triangleCount;
@synthesize transformationMatrixBuffer = _transformationMatrixBuffer;
@synthesize transformationMatrixBufferOffset = _transformationMatrixBufferOffset;
@synthesize transformationMatrixLayout = _transformationMatrixLayout;

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_vertexFormat = MTLAttributeFormatFloat3;
		_indexType = MTLIndexTypeUInt32;
		_vertexBuffers = [NSArray new];
	}
	return self;
}

- (void)dealloc
{
	[_vertexBuffers release];
	[_indexBuffer release];
	[_transformationMatrixBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureMotionTriangleGeometryDescriptor* copy = static_cast<MTLAccelerationStructureMotionTriangleGeometryDescriptor*>([super copyWithZone: zone]);

	copy.vertexBuffers = _vertexBuffers;
	copy.vertexStride = _vertexStride;
	copy.vertexFormat = _vertexFormat;
	copy.indexBuffer = _indexBuffer;
	copy.indexBufferOffset = _indexBufferOffset;
	copy.indexType = _indexType;
	copy.triangleCount = _triangleCount;
	copy.transformationMatrixBuffer = _transformationMatrixBuffer;
	copy.transformationMatrixBufferOffset = _transformationMatrixBufferOffset;
	copy.transformationMatrixLayout = _transformationMatrixLayout;

	return copy;
}

@end

@implementation MTLAccelerationStructureMotionBoundingBoxGeometryDescriptor

@synthesize boundingBoxBuffers = _boundingBoxBuffers;
@synthesize boundingBoxStride = _boundingBoxStride;
@synthesize boundingBoxCount = _boundingBoxCount;

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_boundingBoxStride = 24;
		_boundingBoxBuffers = [NSArray new];
	}
	return self;
}

- (void)dealloc
{
	[_boundingBoxBuffers release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureMotionBoundingBoxGeometryDescriptor* copy = static_cast<MTLAccelerationStructureMotionBoundingBoxGeometryDescriptor*>([super copyWithZone: zone]);

	copy.boundingBoxBuffers = _boundingBoxBuffers;
	copy.boundingBoxStride = _boundingBoxStride;
	copy.boundingBoxCount = _boundingBoxCount;

	return copy;
}

@end

@implementation MTLAccelerationStructureCurveGeometryDescriptor

@synthesize controlPointBuffer = _controlPointBuffer;
@synthesize controlPointBufferOffset = _controlPointBufferOffset;
@synthesize controlPointStride = _controlPointStride;
@synthesize controlPointFormat = _controlPointFormat;
@synthesize controlPointCount = _controlPointCount;
@synthesize radiusBuffer = _radiusBuffer;
@synthesize radiusBufferOffset = _radiusBufferOffset;
@synthesize radiusStride = _radiusStride;
@synthesize radiusFormat = _radiusFormat;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexBufferOffset = _indexBufferOffset;
@synthesize indexType = _indexType;
@synthesize segmentCount = _segmentCount;
@synthesize segmentControlPointCount = _segmentControlPointCount;
@synthesize curveType = _curveType;
@synthesize curveBasis = _curveBasis;
@synthesize curveEndCaps = _curveEndCaps;

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_controlPointFormat = MTLAttributeFormatFloat3;
		_radiusFormat = MTLAttributeFormatFloat;
		_indexType = MTLIndexTypeUInt32;
	}
	return self;
}

- (void)dealloc
{
	[_controlPointBuffer release];
	[_radiusBuffer release];
	[_indexBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureCurveGeometryDescriptor* copy = static_cast<MTLAccelerationStructureCurveGeometryDescriptor*>([super copyWithZone: zone]);

	copy.controlPointBuffer = _controlPointBuffer;
	copy.controlPointBufferOffset = _controlPointBufferOffset;
	copy.controlPointStride = _controlPointStride;
	copy.controlPointFormat = _controlPointFormat;
	copy.controlPointCount = _controlPointCount;
	copy.radiusBuffer = _radiusBuffer;
	copy.radiusBufferOffset = _radiusBufferOffset;
	copy.radiusStride = _radiusStride;
	copy.radiusFormat = _radiusFormat;
	copy.indexBuffer = _indexBuffer;
	copy.indexBufferOffset = _indexBufferOffset;
	copy.indexType = _indexType;
	copy.segmentCount = _segmentCount;
	copy.segmentControlPointCount = _segmentControlPointCount;
	copy.curveType = _curveType;
	copy.curveBasis = _curveBasis;
	copy.curveEndCaps = _curveEndCaps;

	return copy;
}

@end

@implementation MTLAccelerationStructureMotionCurveGeometryDescriptor

@synthesize controlPointBuffers = _controlPointBuffers;
@synthesize controlPointStride = _controlPointStride;
@synthesize controlPointFormat = _controlPointFormat;
@synthesize controlPointCount = _controlPointCount;
@synthesize radiusBuffers = _radiusBuffers;
@synthesize radiusStride = _radiusStride;
@synthesize radiusFormat = _radiusFormat;
@synthesize indexBuffer = _indexBuffer;
@synthesize indexBufferOffset = _indexBufferOffset;
@synthesize indexType = _indexType;
@synthesize segmentCount = _segmentCount;
@synthesize segmentControlPointCount = _segmentControlPointCount;
@synthesize curveType = _curveType;
@synthesize curveBasis = _curveBasis;
@synthesize curveEndCaps = _curveEndCaps;

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_controlPointFormat = MTLAttributeFormatFloat3;
		_radiusFormat = MTLAttributeFormatFloat;
		_indexType = MTLIndexTypeUInt32;
		_controlPointBuffers = [NSArray new];
		_radiusBuffers = [NSArray new];
	}
	return self;
}

- (void)dealloc
{
	[_controlPointBuffers release];
	[_radiusBuffers release];
	[_indexBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructureMotionCurveGeometryDescriptor* copy = static_cast<MTLAccelerationStructureMotionCurveGeometryDescriptor*>([super copyWithZone: zone]);

	copy.controlPointBuffers = _controlPointBuffers;
	copy.controlPointStride = _controlPointStride;
	copy.controlPointFormat = _controlPointFormat;
	copy.controlPointCount = _controlPointCount;
	copy.radiusBuffers = _radiusBuffers;
	copy.radiusStride = _radiusStride;
	copy.radiusFormat = _radiusFormat;
	copy.indexBuffer = _indexBuffer;
	copy.indexBufferOffset = _indexBufferOffset;
	copy.indexType = _indexType;
	copy.segmentCount = _segmentCount;
	copy.segmentControlPointCount = _segmentControlPointCount;
	copy.curveType = _curveType;
	copy.curveBasis = _curveBasis;
	copy.curveEndCaps = _curveEndCaps;

	return copy;
}

@end

#endif // __LP64__
