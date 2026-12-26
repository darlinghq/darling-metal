// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLDescriptorObjects.h>

#if __LP64__

@implementation MTLAccelerationStructurePassDescriptor

@synthesize sampleBufferAttachments = _sampleBufferAttachments;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_sampleBufferAttachments = [MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray new];
	}
	return self;
}

- (void)dealloc
{
	[_sampleBufferAttachments release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructurePassDescriptor* copy = [[[self class] allocWithZone: zone] init];
	[copy->_sampleBufferAttachments release];
	copy->_sampleBufferAttachments = [_sampleBufferAttachments copy];
	return copy;
}

+ (instancetype)accelerationStructurePassDescriptor
{
	return [[[self alloc] init] autorelease];
}

@end

@implementation MTLAccelerationStructurePassSampleBufferAttachmentDescriptor

@synthesize endOfEncoderSampleIndex = _endOfEncoderSampleIndex;
@synthesize sampleBuffer = _sampleBuffer;
@synthesize startOfEncoderSampleIndex = _startOfEncoderSampleIndex;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_endOfEncoderSampleIndex = MTLCounterDontSample;
		_startOfEncoderSampleIndex = MTLCounterDontSample;
	}
	return self;
}

- (void)dealloc
{
	[_sampleBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructurePassSampleBufferAttachmentDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.endOfEncoderSampleIndex = _endOfEncoderSampleIndex;
	copy.sampleBuffer = _sampleBuffer;
	copy.startOfEncoderSampleIndex = _startOfEncoderSampleIndex;
	return copy;
}

@end

@implementation MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray {
	NSMutableDictionary* _objects;
}


- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_objects = [NSMutableDictionary new];
	}
	return self;
}

- (void)dealloc
{
	[_objects release];
	[super dealloc];
}

- (MTLAccelerationStructurePassSampleBufferAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)index
{
	MTLAccelerationStructurePassSampleBufferAttachmentDescriptor* object = [_objects objectForKey: @(index)];
	if (object == nil) {
		object = [[MTLAccelerationStructurePassSampleBufferAttachmentDescriptor new] autorelease];
		[_objects setObject: object forKey: @(index)];
	}
	return object;
}

- (void)setObject: (MTLAccelerationStructurePassSampleBufferAttachmentDescriptor*)object atIndexedSubscript: (NSUInteger)index
{
	if (object == nil) {
		[_objects removeObjectForKey: @(index)];
	} else {
		[_objects setObject: [[object copy] autorelease] forKey: @(index)];
	}
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLAccelerationStructurePassSampleBufferAttachmentDescriptorArray* copy = [[[self class] allocWithZone: zone] init];
	for (NSNumber* index in _objects) {
		[copy setObject: [_objects objectForKey: index] atIndexedSubscript: index.unsignedIntegerValue];
	}
	return copy;
}

@end

@implementation MTLArchitecture

@synthesize name = _name;

- (void)dealloc
{
	[_name release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLArchitecture* copy = [[[self class] allocWithZone: zone] init];
	[copy->_name release];
	copy->_name = [_name copy];
	return copy;
}

- (instancetype)initWithName: (NSString*)name
{
	self = [super init];
	if (self != nil) {
		_name = [name copy];
	}
	return self;
}

@end

@implementation MTLFunctionReflection

@synthesize bindings = _bindings;
@synthesize userAnnotation = _userAnnotation;

- (void)dealloc
{
	[_bindings release];
	[_userAnnotation release];
	[super dealloc];
}

@end

@implementation MTLIOCommandQueueDescriptor

@synthesize maxCommandBufferCount = _maxCommandBufferCount;
@synthesize maxCommandsInFlight = _maxCommandsInFlight;
@synthesize priority = _priority;
@synthesize scratchBufferAllocator = _scratchBufferAllocator;
@synthesize type = _type;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_maxCommandBufferCount = 64;
		_priority = static_cast<MTLIOPriority>(1);
	}
	return self;
}

- (void)dealloc
{
	[_scratchBufferAllocator release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLIOCommandQueueDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.maxCommandBufferCount = _maxCommandBufferCount;
	copy.maxCommandsInFlight = _maxCommandsInFlight;
	copy.priority = _priority;
	copy.scratchBufferAllocator = _scratchBufferAllocator;
	copy.type = _type;
	return copy;
}

@end

@implementation MTLIndirectInstanceAccelerationStructureDescriptor

@synthesize instanceCountBuffer = _instanceCountBuffer;
@synthesize instanceCountBufferOffset = _instanceCountBufferOffset;
@synthesize instanceDescriptorBuffer = _instanceDescriptorBuffer;
@synthesize instanceDescriptorBufferOffset = _instanceDescriptorBufferOffset;
@synthesize instanceDescriptorStride = _instanceDescriptorStride;
@synthesize instanceDescriptorType = _instanceDescriptorType;
@synthesize instanceTransformationMatrixLayout = _instanceTransformationMatrixLayout;
@synthesize maxInstanceCount = _maxInstanceCount;
@synthesize maxMotionTransformCount = _maxMotionTransformCount;
@synthesize motionTransformBuffer = _motionTransformBuffer;
@synthesize motionTransformBufferOffset = _motionTransformBufferOffset;
@synthesize motionTransformCountBuffer = _motionTransformCountBuffer;
@synthesize motionTransformCountBufferOffset = _motionTransformCountBufferOffset;
@synthesize motionTransformStride = _motionTransformStride;
@synthesize motionTransformType = _motionTransformType;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_instanceDescriptorStride = 72;
		_instanceDescriptorType = static_cast<MTLAccelerationStructureInstanceDescriptorType>(3);
	}
	return self;
}

- (void)dealloc
{
	[_instanceCountBuffer release];
	[_instanceDescriptorBuffer release];
	[_motionTransformBuffer release];
	[_motionTransformCountBuffer release];
	[super dealloc];
}

+ (instancetype)descriptor
{
	return [[[self alloc] init] autorelease];
}

@end

@implementation MTLLogStateDescriptor

@synthesize bufferSize = _bufferSize;
@synthesize level = _level;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_bufferSize = 1048576;
		_level = static_cast<MTLLogLevel>(1);
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLLogStateDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.bufferSize = _bufferSize;
	copy.level = _level;
	return copy;
}

- (BOOL)isEqual: (id)object
{
	if (object == self) {
		return YES;
	}
	if (![object isKindOfClass: [MTLLogStateDescriptor class]]) {
		return NO;
	}
	MTLLogStateDescriptor* other = (MTLLogStateDescriptor*)object;
	return _level == other->_level && _bufferSize == other->_bufferSize;
}

- (NSUInteger)hash
{
	return static_cast<NSUInteger>(_bufferSize) ^ (static_cast<NSUInteger>(_level) * 2654435761u);
}

@end

@implementation MTLLogicalToPhysicalColorAttachmentMap {
	NSUInteger _physical[8];
}


- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		[self reset];
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLLogicalToPhysicalColorAttachmentMap* copy = [[[self class] allocWithZone: zone] init];
	memcpy(copy->_physical, _physical, sizeof(_physical));
	return copy;
}

- (void)setPhysicalIndex: (NSUInteger)physicalIndex forLogicalIndex: (NSUInteger)logicalIndex
{
	if (logicalIndex < 8) {
		_physical[logicalIndex] = physicalIndex;
	}
}

- (NSUInteger)getPhysicalIndexForLogicalIndex: (NSUInteger)logicalIndex
{
	return logicalIndex < 8 ? _physical[logicalIndex] : logicalIndex;
}

- (void)reset
{
	for (NSUInteger i = 0; i < 8; ++i) {
		_physical[i] = i;
	}
}

@end

@implementation MTLRasterizationRateLayerArray {
	NSMutableDictionary* _objects;
}


- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_objects = [NSMutableDictionary new];
	}
	return self;
}

- (void)dealloc
{
	[_objects release];
	[super dealloc];
}

- (MTLRasterizationRateLayerDescriptor*)objectAtIndexedSubscript: (NSUInteger)index
{
	MTLRasterizationRateLayerDescriptor* object = [_objects objectForKey: @(index)];
	if (object == nil) {
		object = [[MTLRasterizationRateLayerDescriptor new] autorelease];
		[_objects setObject: object forKey: @(index)];
	}
	return object;
}

- (void)setObject: (MTLRasterizationRateLayerDescriptor*)object atIndexedSubscript: (NSUInteger)index
{
	if (object == nil) {
		[_objects removeObjectForKey: @(index)];
	} else {
		[_objects setObject: [[object copy] autorelease] forKey: @(index)];
	}
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLRasterizationRateLayerArray* copy = [[[self class] allocWithZone: zone] init];
	for (NSNumber* index in _objects) {
		[copy setObject: [_objects objectForKey: index] atIndexedSubscript: index.unsignedIntegerValue];
	}
	return copy;
}

@end

@implementation MTLRasterizationRateLayerDescriptor

@synthesize horizontal = _horizontal;
@synthesize horizontalSampleStorage = _horizontalSampleStorage;
@synthesize maxSampleCount = _maxSampleCount;
@synthesize sampleCount = _sampleCount;
@synthesize vertical = _vertical;
@synthesize verticalSampleStorage = _verticalSampleStorage;

- (void)dealloc
{
	[_horizontal release];
	[_vertical release];
	free(_horizontalSampleStorage);
	free(_verticalSampleStorage);
	[super dealloc];
}

- (instancetype)initWithSampleCount: (MTLSize)sampleCount
{
	return [self initWithSampleCount: sampleCount horizontal: NULL vertical: NULL];
}

- (instancetype)initWithSampleCount: (MTLSize)sampleCount horizontal: (const float*)horizontal vertical: (const float*)vertical
{
	self = [super init];
	if (self != nil) {
		_sampleCount = sampleCount;
		_maxSampleCount = sampleCount;
		_horizontalSampleStorage = static_cast<float*>(calloc(sampleCount.width ? sampleCount.width : 1, sizeof(float)));
		_verticalSampleStorage = static_cast<float*>(calloc(sampleCount.height ? sampleCount.height : 1, sizeof(float)));
		if (horizontal != NULL) {
			memcpy(_horizontalSampleStorage, horizontal, sampleCount.width * sizeof(float));
		}
		if (vertical != NULL) {
			memcpy(_verticalSampleStorage, vertical, sampleCount.height * sizeof(float));
		}
		_horizontal = [[MTLRasterizationRateSampleArray alloc] initWithSampleStorage: _horizontalSampleStorage count: sampleCount.width];
		_vertical = [[MTLRasterizationRateSampleArray alloc] initWithSampleStorage: _verticalSampleStorage count: sampleCount.height];
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	return [[[self class] allocWithZone: zone] initWithSampleCount: _sampleCount horizontal: _horizontalSampleStorage vertical: _verticalSampleStorage];
}

@end

@implementation MTLRasterizationRateMapDescriptor {
	NSUInteger _layerCountValue;
}

@synthesize label = _label;
@synthesize layerCount = _layerCount;
@synthesize layers = _layers;
@synthesize screenSize = _screenSize;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_layers = [MTLRasterizationRateLayerArray new];
	}
	return self;
}

- (void)dealloc
{
	[_label release];
	[_layers release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLRasterizationRateMapDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.label = _label;
	copy.screenSize = _screenSize;
	[copy->_layers release];
	copy->_layers = [_layers copy];
	copy->_layerCountValue = _layerCountValue;
	return copy;
}

+ (MTLRasterizationRateMapDescriptor*)rasterizationRateMapDescriptorWithScreenSize: (MTLSize)screenSize
{
	MTLRasterizationRateMapDescriptor* descriptor = [[[self alloc] init] autorelease];
	descriptor.screenSize = screenSize;
	return descriptor;
}

+ (MTLRasterizationRateMapDescriptor*)rasterizationRateMapDescriptorWithScreenSize: (MTLSize)screenSize layer: (MTLRasterizationRateLayerDescriptor*)layer
{
	return [self rasterizationRateMapDescriptorWithScreenSize: screenSize layerCount: 1 layers: &layer];
}

+ (MTLRasterizationRateMapDescriptor*)rasterizationRateMapDescriptorWithScreenSize: (MTLSize)screenSize layerCount: (NSUInteger)layerCount layers: (MTLRasterizationRateLayerDescriptor* const*)layers
{
	MTLRasterizationRateMapDescriptor* descriptor = [self rasterizationRateMapDescriptorWithScreenSize: screenSize];
	for (NSUInteger i = 0; i < layerCount; ++i) {
		[descriptor setLayer: layers[i] atIndex: i];
	}
	return descriptor;
}

- (MTLRasterizationRateLayerDescriptor*)layerAtIndex: (NSUInteger)layerIndex
{
	return layerIndex < _layerCountValue ? _layers[layerIndex] : nil;
}

- (void)setLayer: (MTLRasterizationRateLayerDescriptor*)layer atIndex: (NSUInteger)layerIndex
{
	_layers[layerIndex] = layer;
	if (layer != nil && layerIndex >= _layerCountValue) {
		_layerCountValue = layerIndex + 1;
	}
}

- (NSUInteger)layerCount
{
	return _layerCountValue;
}

@end

@implementation MTLRasterizationRateSampleArray {
	float* _values;
	NSUInteger _count;
}


- (instancetype)initWithSampleStorage: (float*)storage count: (NSUInteger)count
{
	self = [super init];
	if (self != nil) {
		_values = storage;
		_count = count;
	}
	return self;
}

- (NSNumber*)objectAtIndexedSubscript: (NSUInteger)index
{
	return @(index < _count ? _values[index] : 0.0f);
}

- (void)setObject: (NSNumber*)value atIndexedSubscript: (NSUInteger)index
{
	if (index < _count) {
		_values[index] = value.floatValue;
	}
}

@end

@implementation MTLRenderPipelineFunctionsDescriptor

@synthesize fragmentAdditionalBinaryFunctions = _fragmentAdditionalBinaryFunctions;
@synthesize tileAdditionalBinaryFunctions = _tileAdditionalBinaryFunctions;
@synthesize vertexAdditionalBinaryFunctions = _vertexAdditionalBinaryFunctions;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_fragmentAdditionalBinaryFunctions = [NSArray new];
		_tileAdditionalBinaryFunctions = [NSArray new];
		_vertexAdditionalBinaryFunctions = [NSArray new];
	}
	return self;
}

- (void)dealloc
{
	[_fragmentAdditionalBinaryFunctions release];
	[_tileAdditionalBinaryFunctions release];
	[_vertexAdditionalBinaryFunctions release];
	[super dealloc];
}

- (void)setFragmentAdditionalBinaryFunctions: (NSArray<id<MTLFunction>> * _Nullable)fragmentAdditionalBinaryFunctions
{
	NSArray<id<MTLFunction>> * value = fragmentAdditionalBinaryFunctions != nil ? [fragmentAdditionalBinaryFunctions copy] : [NSArray new];
	[_fragmentAdditionalBinaryFunctions release];
	_fragmentAdditionalBinaryFunctions = value;
}

- (void)setTileAdditionalBinaryFunctions: (NSArray<id<MTLFunction>> * _Nullable)tileAdditionalBinaryFunctions
{
	NSArray<id<MTLFunction>> * value = tileAdditionalBinaryFunctions != nil ? [tileAdditionalBinaryFunctions copy] : [NSArray new];
	[_tileAdditionalBinaryFunctions release];
	_tileAdditionalBinaryFunctions = value;
}

- (void)setVertexAdditionalBinaryFunctions: (NSArray<id<MTLFunction>> * _Nullable)vertexAdditionalBinaryFunctions
{
	NSArray<id<MTLFunction>> * value = vertexAdditionalBinaryFunctions != nil ? [vertexAdditionalBinaryFunctions copy] : [NSArray new];
	[_vertexAdditionalBinaryFunctions release];
	_vertexAdditionalBinaryFunctions = value;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLRenderPipelineFunctionsDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.fragmentAdditionalBinaryFunctions = _fragmentAdditionalBinaryFunctions;
	copy.tileAdditionalBinaryFunctions = _tileAdditionalBinaryFunctions;
	copy.vertexAdditionalBinaryFunctions = _vertexAdditionalBinaryFunctions;
	return copy;
}

@end

@implementation MTLResourceStatePassDescriptor

@synthesize sampleBufferAttachments = _sampleBufferAttachments;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_sampleBufferAttachments = [MTLResourceStatePassSampleBufferAttachmentDescriptorArray new];
	}
	return self;
}

- (void)dealloc
{
	[_sampleBufferAttachments release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLResourceStatePassDescriptor* copy = [[[self class] allocWithZone: zone] init];
	[copy->_sampleBufferAttachments release];
	copy->_sampleBufferAttachments = [_sampleBufferAttachments copy];
	return copy;
}

+ (instancetype)resourceStatePassDescriptor
{
	return [[[self alloc] init] autorelease];
}

@end

@implementation MTLResourceStatePassSampleBufferAttachmentDescriptor

@synthesize endOfEncoderSampleIndex = _endOfEncoderSampleIndex;
@synthesize sampleBuffer = _sampleBuffer;
@synthesize startOfEncoderSampleIndex = _startOfEncoderSampleIndex;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_endOfEncoderSampleIndex = MTLCounterDontSample;
		_startOfEncoderSampleIndex = MTLCounterDontSample;
	}
	return self;
}

- (void)dealloc
{
	[_sampleBuffer release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLResourceStatePassSampleBufferAttachmentDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.endOfEncoderSampleIndex = _endOfEncoderSampleIndex;
	copy.sampleBuffer = _sampleBuffer;
	copy.startOfEncoderSampleIndex = _startOfEncoderSampleIndex;
	return copy;
}

@end

@implementation MTLResourceStatePassSampleBufferAttachmentDescriptorArray {
	NSMutableDictionary* _objects;
}


- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_objects = [NSMutableDictionary new];
	}
	return self;
}

- (void)dealloc
{
	[_objects release];
	[super dealloc];
}

- (MTLResourceStatePassSampleBufferAttachmentDescriptor*)objectAtIndexedSubscript: (NSUInteger)index
{
	MTLResourceStatePassSampleBufferAttachmentDescriptor* object = [_objects objectForKey: @(index)];
	if (object == nil) {
		object = [[MTLResourceStatePassSampleBufferAttachmentDescriptor new] autorelease];
		[_objects setObject: object forKey: @(index)];
	}
	return object;
}

- (void)setObject: (MTLResourceStatePassSampleBufferAttachmentDescriptor*)object atIndexedSubscript: (NSUInteger)index
{
	if (object == nil) {
		[_objects removeObjectForKey: @(index)];
	} else {
		[_objects setObject: [[object copy] autorelease] forKey: @(index)];
	}
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLResourceStatePassSampleBufferAttachmentDescriptorArray* copy = [[[self class] allocWithZone: zone] init];
	for (NSNumber* index in _objects) {
		[copy setObject: [_objects objectForKey: index] atIndexedSubscript: index.unsignedIntegerValue];
	}
	return copy;
}

@end

@implementation MTLResourceViewPoolDescriptor

@synthesize label = _label;
@synthesize resourceViewCount = _resourceViewCount;

- (void)dealloc
{
	[_label release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLResourceViewPoolDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.label = _label;
	copy.resourceViewCount = _resourceViewCount;
	return copy;
}

@end

@implementation MTLTensorDescriptor

@synthesize cpuCacheMode = _cpuCacheMode;
@synthesize dataType = _dataType;
@synthesize dimensions = _dimensions;
@synthesize hazardTrackingMode = _hazardTrackingMode;
@synthesize resourceOptions = _resourceOptions;
@synthesize storageMode = _storageMode;
@synthesize strides = _strides;
@synthesize usage = _usage;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_dataType = static_cast<MTLTensorDataType>(3);
		_dimensions = [MTLTensorExtents new];
		_usage = static_cast<MTLTensorUsage>(3);
	}
	return self;
}

- (void)dealloc
{
	[_dimensions release];
	[_strides release];
	[super dealloc];
}

- (void)setDimensions: (MTLTensorExtents * _Nonnull)dimensions
{
	MTLTensorExtents * value = dimensions != nil ? [dimensions copy] : [MTLTensorExtents new];
	[_dimensions release];
	_dimensions = value;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLTensorDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.cpuCacheMode = _cpuCacheMode;
	copy.dataType = _dataType;
	copy.dimensions = _dimensions;
	copy.hazardTrackingMode = _hazardTrackingMode;
	copy.resourceOptions = _resourceOptions;
	copy.storageMode = _storageMode;
	copy.strides = _strides;
	copy.usage = _usage;
	return copy;
}

@end

@implementation MTLTensorExtents {
	NSInteger* _values;
}

@synthesize rank = _rank;

- (void)dealloc
{
	free(_values);
	[super dealloc];
}

- (instancetype)initWithRank: (NSUInteger)rank values: (const NSInteger*)values
{
	// Apple documents a limit of 16 dimensions
	if (rank > 16 || (rank != 0 && values == NULL)) {
		[self release];
		return nil;
	}
	self = [super init];
	if (self != nil) {
		_rank = rank;
		_values = static_cast<NSInteger*>(calloc(rank ? rank : 1, sizeof(NSInteger)));
		if (rank != 0) {
			memcpy(_values, values, rank * sizeof(NSInteger));
		}
	}
	return self;
}

- (NSInteger)extentAtDimensionIndex: (NSUInteger)dimensionIndex
{
	return dimensionIndex < _rank ? _values[dimensionIndex] : -1;
}

- (id)copyWithZone: (NSZone*)zone
{
	return [[[self class] allocWithZone: zone] initWithRank: _rank values: _values];
}

@end

@implementation MTLTextureViewDescriptor

@synthesize levelRange = _levelRange;
@synthesize pixelFormat = _pixelFormat;
@synthesize sliceRange = _sliceRange;
@synthesize swizzle = _swizzle;
@synthesize textureType = _textureType;

- (instancetype)init
{
	self = [super init];
	if (self != nil) {
		_levelRange = NSMakeRange(0, 1);
		_pixelFormat = static_cast<MTLPixelFormat>(70);
		_sliceRange = NSMakeRange(0, 1);
		_swizzle = MTLTextureSwizzleChannelsDefault;
		_textureType = static_cast<MTLTextureType>(2);
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLTextureViewDescriptor* copy = [[[self class] allocWithZone: zone] init];
	copy.levelRange = _levelRange;
	copy.pixelFormat = _pixelFormat;
	copy.sliceRange = _sliceRange;
	copy.swizzle = _swizzle;
	copy.textureType = _textureType;
	return copy;
}

@end

#endif // __LP64__
