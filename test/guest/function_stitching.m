// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// Stitching descriptors, validation errors, and a computed result from a precompiled library.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static MTLFunctionStitchingInputNode* inputNode(NSUInteger index) {
	return [[[MTLFunctionStitchingInputNode alloc] initWithArgumentIndex: index] autorelease];
}

static MTLFunctionStitchingFunctionNode* callNode(NSString* name, NSArray* arguments, NSArray* dependencies) {
	return [[[MTLFunctionStitchingFunctionNode alloc] initWithName: name arguments: arguments
		controlDependencies: dependencies] autorelease];
}

static id<MTLLibrary> stitch(id<MTLLibrary> input, NSArray<NSString*>* names, NSString* graphName, NSArray* nodes,
	MTLFunctionStitchingFunctionNode* output, NSError** error) {
	NSMutableArray* functions = [NSMutableArray array];
	for (NSString* name in names) {
		[functions addObject: [[input newFunctionWithName: name] autorelease]];
	}
	MTLStitchedLibraryDescriptor* descriptor = [[MTLStitchedLibraryDescriptor new] autorelease];
	descriptor.functions = functions;
	descriptor.functionGraphs = @[[[[MTLFunctionStitchingGraph alloc] initWithFunctionName: graphName nodes: nodes
		outputNode: output attributes: @[]] autorelease]];
	return [[input.device newLibraryWithStitchedDescriptor: descriptor error: error] autorelease];
}

// Runs `kernelName` with the stitched function linked to it, `threads` threads, one in each threadgroup.
static BOOL runKernel(id<MTLLibrary> input, id<MTLLibrary> stitched, NSString* graphName, NSString* kernelName,
	id<MTLBuffer> buffer, id<MTLTexture> texture, NSUInteger threads, BOOL threadgroupMemory) {
	MTLLinkedFunctions* linked = [MTLLinkedFunctions linkedFunctions];
	linked.functions = @[[[stitched newFunctionWithName: graphName] autorelease]];
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = [[input newFunctionWithName: kernelName] autorelease];
	descriptor.linkedFunctions = linked;
	NSError* error = nil;
	id<MTLComputePipelineState> pipeline = [[input.device newComputePipelineStateWithDescriptor: descriptor
		options: MTLPipelineOptionNone reflection: NULL error: &error] autorelease];
	if (!pipeline) {
		printf("%s: %s\n", kernelName.UTF8String, error.localizedDescription.UTF8String);
		return NO;
	}
	id<MTLCommandQueue> queue = [[input.device newCommandQueue] autorelease];
	id<MTLCommandBuffer> command = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: buffer offset: 0 atIndex: 0];
	if (texture) [encoder setTexture: texture atIndex: 0];
	if (threadgroupMemory) [encoder setThreadgroupMemoryLength: 16 atIndex: 0];
	[encoder dispatchThreadgroups: MTLSizeMake(threads, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[command commit];
	[command waitUntilCompleted];
	return command.status == MTLCommandBufferStatusCompleted;
}

// callCombined takes the input and the output buffer
static BOOL runProducts(id<MTLLibrary> input, id<MTLLibrary> stitched, id<MTLBuffer> in, id<MTLBuffer> out) {
	MTLLinkedFunctions* linked = [MTLLinkedFunctions linkedFunctions];
	linked.functions = @[[[stitched newFunctionWithName: @"combined"] autorelease]];
	MTLComputePipelineDescriptor* descriptor = [[MTLComputePipelineDescriptor new] autorelease];
	descriptor.computeFunction = [[input newFunctionWithName: @"callCombined"] autorelease];
	descriptor.linkedFunctions = linked;
	id<MTLComputePipelineState> pipeline = [[input.device newComputePipelineStateWithDescriptor: descriptor
		options: MTLPipelineOptionNone reflection: NULL error: NULL] autorelease];
	if (!pipeline) return NO;
	id<MTLCommandQueue> queue = [[input.device newCommandQueue] autorelease];
	id<MTLCommandBuffer> command = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: in offset: 0 atIndex: 0];
	[encoder setBuffer: out offset: 0 atIndex: 1];
	[encoder dispatchThreadgroups: MTLSizeMake(4, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[command commit];
	[command waitUntilCompleted];
	return command.status == MTLCommandBufferStatusCompleted;
}

static void checkArgumentKinds(id<MTLDevice> device, id<MTLLibrary> input) {
	NSError* error = nil;
	id<MTLBuffer> buffer = [[device newBufferWithLength: 4 * 4 * sizeof(float)
		options: MTLResourceStorageModeShared] autorelease];
	float* out = (float*)buffer.contents;

	// bool vectors between calls: thread i passes i + 1
	MTLFunctionStitchingFunctionNode* made = callNode(@"makeFlags", @[inputNode(0)], @[]);
	MTLFunctionStitchingFunctionNode* both = callNode(@"combineFlags", @[made, made], @[]);
	MTLFunctionStitchingFunctionNode* count = callNode(@"countFlags", @[both], @[]);
	id<MTLLibrary> stitched = stitch(input, @[@"makeFlags", @"combineFlags", @"countFlags"], @"single",
		@[made, both, count], count, &error);
	CHECK(stitched != nil && runKernel(input, stitched, @"single", @"callSingle", buffer, nil, 4, NO));
	CHECK(out[0] == 1 && out[1] == 3 && out[2] == 7 && out[3] == 15);

	// a threadgroup pointer, written and then read
	MTLFunctionStitchingFunctionNode* write = callNode(@"toShared", @[inputNode(0), inputNode(1)], @[]);
	MTLFunctionStitchingFunctionNode* read = callNode(@"fromShared", @[inputNode(0)], @[write]);
	stitched = stitch(input, @[@"toShared", @"fromShared"], @"shared", @[write, read], read, &error);
	CHECK(stitched != nil && runKernel(input, stitched, @"shared", @"callShared", buffer, nil, 4, YES));
	CHECK(out[0] == 7 && out[1] == 8 && out[2] == 9 && out[3] == 10);

	// a texture and a sampler
	MTLTextureDescriptor* textureDescriptor = [MTLTextureDescriptor
		texture2DDescriptorWithPixelFormat: MTLPixelFormatRGBA32Float width: 4 height: 1 mipmapped: NO];
	textureDescriptor.storageMode = MTLStorageModeShared;
	id<MTLTexture> texture = [[device newTextureWithDescriptor: textureDescriptor] autorelease];
	float texels[16];
	for (int i = 0; i < 16; i++) texels[i] = i;
	[texture replaceRegion: MTLRegionMake2D(0, 0, 4, 1) mipmapLevel: 0 withBytes: texels bytesPerRow: sizeof(texels)];
	MTLFunctionStitchingFunctionNode* sample = callNode(@"fromTexture", @[inputNode(0), inputNode(1), inputNode(2)], @[]);
	stitched = stitch(input, @[@"fromTexture"], @"sampled", @[sample], sample, &error);
	CHECK(stitched != nil && runKernel(input, stitched, @"sampled", @"callSampled", buffer, texture, 4, NO));
	CHECK(memcmp(out, texels, sizeof(texels)) == 0);

	// two functions that share a helper function and a program scope table
	MTLFunctionStitchingFunctionNode* tens = callNode(@"firstWeight", @[inputNode(0)], @[]);
	MTLFunctionStitchingFunctionNode* hundreds = callNode(@"secondWeight", @[tens], @[]);
	stitched = stitch(input, @[@"firstWeight", @"secondWeight"], @"single", @[tens, hundreds], hundreds, &error);
	CHECK(stitched != nil && runKernel(input, stitched, @"single", @"callSingle", buffer, nil, 4, NO));
	CHECK(out[0] == 1000 && out[1] == 2000 && out[2] == 3000 && out[3] == 4000);

	// A function specialized with a function constant: either the value is used or the library is refused.
	MTLFunctionConstantValues* values = [[MTLFunctionConstantValues new] autorelease];
	float three = 3;
	[values setConstantValue: &three type: MTLDataTypeFloat atIndex: 0];
	id<MTLFunction> scaled = [[input newFunctionWithName: @"scaled" constantValues: values error: &error] autorelease];
	CHECK(scaled != nil);
	if (scaled) {
		MTLFunctionStitchingFunctionNode* node = callNode(@"scaled", @[inputNode(0)], @[]);
		MTLStitchedLibraryDescriptor* descriptor = [[MTLStitchedLibraryDescriptor new] autorelease];
		descriptor.functions = @[scaled];
		descriptor.functionGraphs = @[[[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"single"
			nodes: @[node] outputNode: node attributes: @[]] autorelease]];
		error = nil;
		stitched = [[device newLibraryWithStitchedDescriptor: descriptor error: &error] autorelease];
		if (stitched) {
			CHECK(runKernel(input, stitched, @"single", @"callSingle", buffer, nil, 4, NO));
			CHECK(out[0] == 3 && out[1] == 6 && out[2] == 9 && out[3] == 12);
		} else {
			CHECK(error != nil);
		}
	}
}

static void checkStitchedLibrary(id<MTLDevice> device, const char* path) {
	NSError* error = nil;
	id<MTLLibrary> input = [[device newLibraryWithURL: [NSURL fileURLWithPath: @(path)] error: &error] autorelease];
	CHECK(input != nil);
	if (!input) return;

	id<MTLFunction> add = [[input newFunctionWithName: @"add2"] autorelease];
	id<MTLFunction> scale = [[input newFunctionWithName: @"scale2"] autorelease];
	CHECK(add && scale);
	if (!add || !scale) return;
	checkArgumentKinds(device, input);
	MTLFunctionStitchingInputNode* first = [[[MTLFunctionStitchingInputNode alloc] initWithArgumentIndex: 0] autorelease];
	MTLFunctionStitchingInputNode* second = [[[MTLFunctionStitchingInputNode alloc] initWithArgumentIndex: 1] autorelease];
	MTLFunctionStitchingFunctionNode* product = [[[MTLFunctionStitchingFunctionNode alloc] initWithName: @"scale2"
		arguments: @[first, second] controlDependencies: @[]] autorelease];
	MTLFunctionStitchingFunctionNode* sum = [[[MTLFunctionStitchingFunctionNode alloc] initWithName: @"add2"
		arguments: @[product, second] controlDependencies: @[]] autorelease];
	MTLFunctionStitchingGraph* graph = [[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"combined"
		nodes: @[product, sum] outputNode: sum attributes: @[]] autorelease];
	MTLStitchedLibraryDescriptor* descriptor = [[MTLStitchedLibraryDescriptor new] autorelease];
	descriptor.functions = @[add, scale];
	descriptor.functionGraphs = @[graph];

	id<MTLLibrary> stitched = [[device newLibraryWithStitchedDescriptor: descriptor error: &error] autorelease];
	CHECK(stitched != nil);
	CHECK([stitched.functionNames isEqualToArray: @[@"combined"]]);
	id<MTLFunction> function = [[stitched newFunctionWithName: @"combined"] autorelease];
	CHECK(function != nil && function.functionType == MTLFunctionTypeVisible);
	if (!function) return;

	MTLLinkedFunctions* linked = [MTLLinkedFunctions linkedFunctions];
	linked.functions = @[function];
	MTLComputePipelineDescriptor* compute = [[MTLComputePipelineDescriptor new] autorelease];
	compute.computeFunction = [[input newFunctionWithName: @"callCombined"] autorelease];
	compute.linkedFunctions = linked;
	id<MTLComputePipelineState> pipeline = [[device newComputePipelineStateWithDescriptor: compute
		options: MTLPipelineOptionNone reflection: NULL error: &error] autorelease];
	CHECK(pipeline != nil);
	if (!pipeline) return;

	float values[] = {2, 3, 4, 5};
	float expected[] = {0, 4, 10, 18};
	id<MTLBuffer> data = [[device newBufferWithBytes: values length: sizeof(values)
		options: MTLResourceStorageModeShared] autorelease];
	id<MTLBuffer> result = [[device newBufferWithLength: sizeof(expected)
		options: MTLResourceStorageModeShared] autorelease];
	id<MTLCommandQueue> queue = [[device newCommandQueue] autorelease];
	id<MTLCommandBuffer> command = [queue commandBuffer];
	id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
	[encoder setComputePipelineState: pipeline];
	[encoder setBuffer: data offset: 0 atIndex: 0];
	[encoder setBuffer: result offset: 0 atIndex: 1];
	[encoder dispatchThreadgroups: MTLSizeMake(4, 1, 1) threadsPerThreadgroup: MTLSizeMake(1, 1, 1)];
	[encoder endEncoding];
	[command commit];
	[command waitUntilCompleted];
	CHECK(command.status == MTLCommandBufferStatusCompleted);
	CHECK(result.contents && memcmp(result.contents, expected, sizeof(expected)) == 0);

	MTLBinaryArchiveDescriptor* archiveDescriptor = [[MTLBinaryArchiveDescriptor new] autorelease];
	id<MTLBinaryArchive> archive = [[device newBinaryArchiveWithDescriptor: archiveDescriptor error: &error] autorelease];
	CHECK(archive != nil);
	if (archive) {
		descriptor.binaryArchives = @[archive];
		descriptor.options = MTLStitchedLibraryOptionFailOnBinaryArchiveMiss;
		id<MTLLibrary> miss = [[device newLibraryWithStitchedDescriptor: descriptor error: &error] autorelease];
		CHECK(miss == nil && error.code == MTLLibraryErrorCompileFailure);
		// adding compiles the library, so the option that forbids it is not set for this
		descriptor.options = MTLStitchedLibraryOptionNone;
		CHECK([archive addLibraryWithDescriptor: descriptor error: &error]);
		descriptor.options = MTLStitchedLibraryOptionFailOnBinaryArchiveMiss;
		id<MTLLibrary> hit = [[device newLibraryWithStitchedDescriptor: descriptor error: &error] autorelease];
		CHECK(hit != nil);
		descriptor.binaryArchives = @[];
		CHECK([device newLibraryWithStitchedDescriptor: descriptor error: &error] == nil);
	}
	// a function that is not there, and a graph that refers to a node it does not list
	descriptor.binaryArchives = @[];
	descriptor.options = MTLStitchedLibraryOptionNone;
	MTLFunctionStitchingFunctionNode* missing = callNode(@"nothing", @[inputNode(0)], @[]);
	descriptor.functionGraphs = @[[[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"missing"
		nodes: @[missing] outputNode: missing attributes: @[]] autorelease]];
	error = nil;
	CHECK([device newLibraryWithStitchedDescriptor: descriptor error: &error] == nil);
	CHECK([error.domain isEqualToString: MTLLibraryErrorDomain] && error.code == MTLLibraryErrorCompileFailure);
	descriptor.functionGraphs = @[[[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"outside"
		nodes: @[sum] outputNode: sum attributes: @[]] autorelease]];
	error = nil;
	CHECK([device newLibraryWithStitchedDescriptor: descriptor error: &error] == nil);
	CHECK([error.domain isEqualToString: MTLLibraryErrorDomain] && error.code == MTLLibraryErrorInternal);

	// the same graph twice is one function
	descriptor.functionGraphs = @[graph, graph];
	error = nil;
	id<MTLLibrary> twice = [[device newLibraryWithStitchedDescriptor: descriptor error: &error] autorelease];
	CHECK([twice.functionNames isEqualToArray: @[@"combined"]]);
	// of two graphs with one name the last one is made: scale2 alone here
	MTLFunctionStitchingGraph* other = [[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"combined"
		nodes: @[product] outputNode: product attributes: @[]] autorelease];
	descriptor.functionGraphs = @[graph, other];
	error = nil;
	id<MTLLibrary> last = [[device newLibraryWithStitchedDescriptor: descriptor error: &error] autorelease];
	id<MTLBuffer> products = [[device newBufferWithLength: sizeof(expected) options: MTLResourceStorageModeShared] autorelease];
	float input2[] = {2, 3, 4, 5};
	id<MTLBuffer> inputs = [[device newBufferWithBytes: input2 length: sizeof(input2)
		options: MTLResourceStorageModeShared] autorelease];
	CHECK([last.functionNames isEqualToArray: @[@"combined"]]);
	CHECK(runProducts(input, last, inputs, products));
	float expectedProducts[] = {0, 3, 8, 15};
	CHECK(memcmp(products.contents, expectedProducts, sizeof(expectedProducts)) == 0);
	descriptor.functionGraphs = @[];
	error = nil;
	CHECK([device newLibraryWithStitchedDescriptor: descriptor error: &error] == nil);
	CHECK(error.code == MTLLibraryErrorInternal);
	descriptor.functionGraphs = @[graph];
	descriptor.functions = @[];
	error = nil;
	CHECK([device newLibraryWithStitchedDescriptor: descriptor error: &error] == nil);
	CHECK(error.code == MTLLibraryErrorInternal);

	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	__block BOOL matched = NO;
	[device newLibraryWithStitchedDescriptor: descriptor completionHandler: ^(id<MTLLibrary> library, NSError* reason) {
		matched = library == nil && reason != nil;
		dispatch_semaphore_signal(done);
	}];
	CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
	CHECK(matched);
	dispatch_release(done);
}

int main(int argc, const char* argv[]) {
	@autoreleasepool {
		MTLFunctionStitchingInputNode* input = [[[MTLFunctionStitchingInputNode alloc] initWithArgumentIndex: 3] autorelease];
		CHECK(input.argumentIndex == 3);
		MTLFunctionStitchingInputNode* inputCopy = [[input copy] autorelease];
		CHECK(inputCopy != input && inputCopy.argumentIndex == 3);

		NSMutableString* name = [NSMutableString stringWithString: @"first"];
		MTLFunctionStitchingFunctionNode* first =
			[[[MTLFunctionStitchingFunctionNode alloc] initWithName: name arguments: @[input] controlDependencies: @[]] autorelease];
		[name appendString: @"!"];
		CHECK([first.name isEqualToString: @"first"]);
		CHECK(first.arguments.count == 1 && first.arguments[0] == input);

		MTLFunctionStitchingFunctionNode* last =
			[[[MTLFunctionStitchingFunctionNode alloc] initWithName: @"last" arguments: @[first, input] controlDependencies: @[first]] autorelease];
		MTLFunctionStitchingFunctionNode* lastCopy = [[last copy] autorelease];
		CHECK([lastCopy.name isEqualToString: @"last"] && lastCopy.arguments.count == 2);
		CHECK(lastCopy.controlDependencies.count == 1 && lastCopy.controlDependencies[0] == first);

		MTLFunctionStitchingAttributeAlwaysInline* always = [[MTLFunctionStitchingAttributeAlwaysInline new] autorelease];
		CHECK([always conformsToProtocol: @protocol(MTLFunctionStitchingAttribute)]);
		MTLFunctionStitchingGraph* graph = [[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"both"
			nodes: @[first] outputNode: last attributes: @[always]] autorelease];
		MTLFunctionStitchingGraph* graphCopy = [[graph copy] autorelease];
		CHECK([graphCopy.functionName isEqualToString: @"both"] && graphCopy.nodes.count == 1);
		CHECK([graphCopy.outputNode.name isEqualToString: @"last"] && graphCopy.attributes.count == 1);

		CHECK(graph.outputNode == last && graph.nodes[0] == first);

		MTLFunctionStitchingFunctionNode* emptyNode = [[MTLFunctionStitchingFunctionNode new] autorelease];
		CHECK(emptyNode.name == nil && emptyNode.arguments == nil);
		CHECK(emptyNode.controlDependencies != nil && emptyNode.controlDependencies.count == 0);
		MTLFunctionStitchingGraph* emptyGraph = [[MTLFunctionStitchingGraph new] autorelease];
		CHECK(emptyGraph.functionName == nil && emptyGraph.outputNode == nil);
		CHECK(emptyGraph.nodes != nil && emptyGraph.nodes.count == 0);
		CHECK(emptyGraph.attributes != nil && emptyGraph.attributes.count == 0);

		MTLStitchedLibraryDescriptor* descriptor = [[MTLStitchedLibraryDescriptor new] autorelease];
		CHECK(descriptor.functionGraphs == nil && descriptor.functions == nil);
		CHECK(descriptor.binaryArchives != nil && descriptor.binaryArchives.count == 0);
		CHECK(descriptor.options == MTLStitchedLibraryOptionNone);
		descriptor.functionGraphs = @[graph];
		// The arrays do not look at what they hold.
		descriptor.functions = (NSArray<id<MTLFunction>>*)@[@"function"];
		descriptor.binaryArchives = (NSArray<id<MTLBinaryArchive>>*)@[@"archive"];
		descriptor.options = MTLStitchedLibraryOptionFailOnBinaryArchiveMiss;
		MTLStitchedLibraryDescriptor* descriptorCopy = [[descriptor copy] autorelease];
		descriptor.functionGraphs = @[];
		CHECK(descriptorCopy.functionGraphs.count == 1);
		CHECK([descriptorCopy.functions isEqual: @[@"function"]]);
		CHECK([descriptorCopy.binaryArchives isEqual: @[@"archive"]]);
		CHECK(descriptorCopy.options == MTLStitchedLibraryOptionFailOnBinaryArchiveMiss);

		MTLVisibleFunctionTableDescriptor* table = [MTLVisibleFunctionTableDescriptor visibleFunctionTableDescriptor];
		table.functionCount = 5;
		MTLVisibleFunctionTableDescriptor* tableCopy = [[table copy] autorelease];
		CHECK(tableCopy != table && tableCopy.functionCount == 5);

		id<MTLDevice> device = [MTLCreateSystemDefaultDevice() autorelease];
		if (device != nil) {
			// a graph that calls a function nothing has
			MTLFunctionStitchingFunctionNode* unknown = callNode(@"nothing", @[inputNode(0)], @[]);
			MTLStitchedLibraryDescriptor* bad = [[MTLStitchedLibraryDescriptor new] autorelease];
			bad.functions = @[];
			bad.functionGraphs = @[[[[MTLFunctionStitchingGraph alloc] initWithFunctionName: @"bad"
				nodes: @[unknown] outputNode: unknown attributes: @[]] autorelease]];
			NSError* error = nil;
			CHECK([device newLibraryWithStitchedDescriptor: bad error: &error] == nil);
			CHECK(error != nil);
			CHECK([device newLibraryWithStitchedDescriptor: bad error: NULL] == nil);

			NSString* fixture = [@(argv[0]).stringByDeletingLastPathComponent stringByAppendingPathComponent: @"stitch.metallib"];
			checkStitchedLibrary(device, argc == 2 ? argv[1] : fixture.fileSystemRepresentation);
		} else {
			printf("SKIP device: no Metal device\n");
		}
	}
	printf("function_stitching: %d failures\n", failures);
	return failures != 0;
}
