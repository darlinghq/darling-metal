// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
// MTLStageInputOutputDescriptor: the class exists (QtGui binds it at load), is configurable and copyable.
// Default values and reset semantics are from a black-box probe on macOS 26.1 (P5); Mac OS X 10.14 gives the same.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
	@autoreleasepool {
		CHECK(NSClassFromString(@"MTLStageInputOutputDescriptor") != Nil);
#if !__LP64__
		// Metal has no 32-bit implementation: the class only has to exist, so that a reference to it binds
		printf(failures ? "FAILED\n" : "PASS (32-bit: only the class is checked)\n");
		return failures != 0;
#endif
		MTLStageInputOutputDescriptor* d = [MTLStageInputOutputDescriptor stageInputOutputDescriptor];
		CHECK(d != nil);
		CHECK([d conformsToProtocol: @protocol(NSCopying)]);
		CHECK(d.layouts != nil);
		CHECK(d.attributes != nil);
		CHECK(d.layouts[0] != nil);
		CHECK(d.attributes[0] != nil);
		CHECK(d.layouts[30] != nil);
		CHECK(d.attributes[30] != nil);
		CHECK(d.layouts[0].stride == 0);
		CHECK(d.layouts[0].stepFunction == MTLStepFunctionPerVertex);
		CHECK(d.layouts[0].stepRate == 1);
		CHECK(d.attributes[0].format == MTLAttributeFormatInvalid);
		CHECK(d.attributes[0].offset == 0);
		CHECK(d.attributes[0].bufferIndex == 0);
		CHECK(d.indexType == MTLIndexTypeUInt16);
		CHECK(d.indexBufferIndex == 0);
		CHECK(MTLStepFunctionPerVertex == 1);
		CHECK(MTLStepFunctionThreadPositionInGridX == 5);

		d.layouts[1].stride = 16;
		d.layouts[1].stepFunction = MTLStepFunctionThreadPositionInGridX;
		d.layouts[1].stepRate = 2;
		d.attributes[3].format = MTLAttributeFormatFloat4;
		d.attributes[3].offset = 8;
		d.attributes[3].bufferIndex = 1;
		d.indexType = MTLIndexTypeUInt32;
		d.indexBufferIndex = 5;
		CHECK(d.layouts[1].stride == 16);
		CHECK(d.layouts[1].stepFunction == MTLStepFunctionThreadPositionInGridX);
		CHECK(d.layouts[1].stepRate == 2);
		CHECK(d.attributes[3].format == MTLAttributeFormatFloat4);
		CHECK(d.attributes[3].offset == 8);
		CHECK(d.attributes[3].bufferIndex == 1);
		CHECK(d.indexType == MTLIndexTypeUInt32);
		CHECK(d.indexBufferIndex == 5);

		MTLStageInputOutputDescriptor* c = [[d copy] autorelease];
		CHECK(c != d);
		CHECK(c.layouts[1].stride == 16);
		CHECK(c.attributes[3].format == MTLAttributeFormatFloat4);
		CHECK(c.indexType == MTLIndexTypeUInt32);
		CHECK(c.indexBufferIndex == 5);
		c.layouts[1].stride = 32;
		CHECK(d.layouts[1].stride == 16);

		MTLBufferLayoutDescriptorArray* held = d.layouts;
		[d reset];
		CHECK(d.layouts == held);
		CHECK(held[1].stride == 0);
		CHECK(d.layouts[1].stride == 0);
		CHECK(d.layouts[1].stepFunction == MTLStepFunctionPerVertex);
		CHECK(d.layouts[1].stepRate == 1);
		CHECK(d.attributes[3].format == MTLAttributeFormatInvalid);
		CHECK(d.indexType == MTLIndexTypeUInt32);
		CHECK(d.indexBufferIndex == 5);
		CHECK(c.layouts[1].stride == 32);
	}
	printf(failures ? "FAILED\n" : "PASS\n");
	return failures != 0;
}
