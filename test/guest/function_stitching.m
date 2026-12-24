// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// The function stitching descriptions as values, and a stitched library that is refused with an error.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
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

		MTLFunctionStitchingFunctionNode* emptyNode = [[MTLFunctionStitchingFunctionNode new] autorelease];
		CHECK([emptyNode.name isEqualToString: @""] && emptyNode.arguments != nil && emptyNode.controlDependencies != nil);
		MTLFunctionStitchingGraph* emptyGraph = [[MTLFunctionStitchingGraph new] autorelease];
		CHECK([emptyGraph.functionName isEqualToString: @""] && emptyGraph.nodes != nil && emptyGraph.attributes != nil);
		CHECK(emptyGraph.outputNode == nil);

		MTLStitchedLibraryDescriptor* descriptor = [[MTLStitchedLibraryDescriptor new] autorelease];
		CHECK(descriptor.functionGraphs != nil && descriptor.functionGraphs.count == 0);
		CHECK(descriptor.functions != nil && descriptor.functions.count == 0);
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
			// Darling only: nothing combines functions there.
			NSError* error = nil;
			id<MTLLibrary> library = [device newLibraryWithStitchedDescriptor: descriptorCopy error: &error];
			CHECK(library == nil);
			CHECK([error.domain isEqualToString: MTLLibraryErrorDomain] && error.code == MTLLibraryErrorUnsupported);
			CHECK([device newLibraryWithStitchedDescriptor: descriptorCopy error: NULL] == nil);

			dispatch_semaphore_t done = dispatch_semaphore_create(0);
			__block NSInteger code = 0;
			[device newLibraryWithStitchedDescriptor: descriptorCopy completionHandler: ^(id<MTLLibrary> stitched, NSError* reason) {
				code = stitched == nil ? reason.code : -1;
				dispatch_semaphore_signal(done);
			}];
			CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) == 0);
			CHECK(code == MTLLibraryErrorUnsupported);
			dispatch_release(done);
		} else {
			printf("SKIP device: no Metal device\n");
		}
	}
	printf("function_stitching: %d failures\n", failures);
	return failures != 0;
}
