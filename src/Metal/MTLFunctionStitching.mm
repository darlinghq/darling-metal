// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLFunctionStitching.h>

#if __LP64__

@implementation MTLFunctionStitchingAttributeAlwaysInline
@end

@implementation MTLFunctionStitchingInputNode

@synthesize argumentIndex = _argumentIndex;

- (instancetype)initWithArgumentIndex: (NSUInteger)argument
{
	self = [super init];
	if (self) {
		_argumentIndex = argument;
	}
	return self;
}

- (id)copyWithZone: (NSZone*)zone
{
	return [[MTLFunctionStitchingInputNode allocWithZone: zone] initWithArgumentIndex: _argumentIndex];
}

@end

@implementation MTLFunctionStitchingFunctionNode

@synthesize name = _name;
@synthesize arguments = _arguments;
@synthesize controlDependencies = _controlDependencies;

- (instancetype)init
{
	// as on macOS 26.7: no name and no arguments, an empty array of dependencies
	self = [super init];
	if (self) {
		_controlDependencies = [NSArray new];
	}
	return self;
}

- (instancetype)initWithName: (NSString*)name
                   arguments: (NSArray<id<MTLFunctionStitchingNode>>*)arguments
         controlDependencies: (NSArray<MTLFunctionStitchingFunctionNode*>*)controlDependencies
{
	self = [super init];
	if (self) {
		_name = [name copy];
		_arguments = [arguments copy];
		_controlDependencies = [controlDependencies copy];
	}
	return self;
}

- (void)dealloc
{
	[_name release];
	[_arguments release];
	[_controlDependencies release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	return [[MTLFunctionStitchingFunctionNode allocWithZone: zone] initWithName: _name
	                                                                 arguments: _arguments
	                                                       controlDependencies: _controlDependencies];
}

@end

@implementation MTLFunctionStitchingGraph

@synthesize functionName = _functionName;
@synthesize nodes = _nodes;
@synthesize outputNode = _outputNode;
@synthesize attributes = _attributes;

- (instancetype)init
{
	self = [super init];
	if (self) {
		_nodes = [NSArray new];
		_attributes = [NSArray new];
	}
	return self;
}

- (instancetype)initWithFunctionName: (NSString*)functionName
                               nodes: (NSArray<MTLFunctionStitchingFunctionNode*>*)nodes
                          outputNode: (MTLFunctionStitchingFunctionNode*)outputNode
                          attributes: (NSArray<id<MTLFunctionStitchingAttribute>>*)attributes
{
	self = [super init];
	if (self) {
		_functionName = [functionName copy];
		_nodes = [nodes copy];
		_outputNode = [outputNode retain];
		_attributes = [attributes copy];
	}
	return self;
}

- (void)dealloc
{
	[_functionName release];
	[_nodes release];
	[_outputNode release];
	[_attributes release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	return [[MTLFunctionStitchingGraph allocWithZone: zone] initWithFunctionName: _functionName
	                                                                       nodes: _nodes
	                                                                  outputNode: _outputNode
	                                                                  attributes: _attributes];
}

@end

@implementation MTLStitchedLibraryDescriptor

@synthesize functionGraphs = _functionGraphs;
@synthesize functions = _functions;
@synthesize binaryArchives = _binaryArchives;
@synthesize options = _options;

- (instancetype)init
{
	self = [super init];
	if (self) {
		// macOS 26.7 has no graphs and no functions, but an empty array of archives
		_binaryArchives = [NSArray new];
	}
	return self;
}

- (void)dealloc
{
	[_functionGraphs release];
	[_functions release];
	[_binaryArchives release];
	[super dealloc];
}

- (id)copyWithZone: (NSZone*)zone
{
	MTLStitchedLibraryDescriptor* copy = [[MTLStitchedLibraryDescriptor allocWithZone: zone] init];
	copy.functionGraphs = _functionGraphs;
	copy.functions = _functions;
	copy.binaryArchives = _binaryArchives;
	copy.options = _options;
	return copy;
}

@end

#endif // __LP64__
