// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MPSImageHistogram: the public class must exist (applications link it) and, since there is no
// histogram kernel, every documented entry point must raise instead of handing back zeros.
// Spec: Apple's public documentation of MPSImageHistogram (initWithDevice:histogramInfo:,
// histogramSizeForSourceFormat:, encodeToCommandBuffer:sourceTexture:histogram:histogramOffset:).
// The unimplemented behaviour is a Darling decision, not something observed on macOS.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef float TestFloat4 __attribute__((vector_size(16)));
// MPSImageHistogramInfo as documented: entry count, alpha flag, minimum and maximum pixel value.
typedef struct {
	NSUInteger numberOfHistogramEntries;
	BOOL histogramForAlpha;
	TestFloat4 minPixelValue;
	TestFloat4 maxPixelValue;
} TestHistogramInfo;

@interface NSObject (TestMPSImageHistogram)
- (id)initWithDevice:(id)device histogramInfo:(const TestHistogramInfo*)info;
- (size_t)histogramSizeForSourceFormat:(NSUInteger)format;
- (void)encodeToCommandBuffer:(id)cb sourceTexture:(id)src histogram:(id)hist histogramOffset:(NSUInteger)offset;
@end

static BOOL raisesLoudly(void (^block)(void)) {
	@try {
		block();
	} @catch (NSException* e) {
		printf("raised: %s\n", [[e reason] UTF8String]);
		return [[e name] isEqualToString: NSGenericException] && [[e reason] containsString: @"MPSImageHistogram"];
	}
	return NO;
}

int main(void) {
	@autoreleasepool {
		Class histogram = NSClassFromString(@"MPSImageHistogram");
		Class kernel = NSClassFromString(@"MPSKernel");
		CHECK(histogram != Nil);
		CHECK(kernel != Nil);
		if (histogram == Nil) {
			printf("FAILED: %d\n", failures);
			return 1;
		}
		CHECK(class_getSuperclass(histogram) == kernel);
		CHECK(class_respondsToSelector(histogram, @selector(initWithDevice:histogramInfo:)));
		CHECK(class_respondsToSelector(histogram, @selector(histogramSizeForSourceFormat:)));
		CHECK(class_respondsToSelector(histogram, @selector(encodeToCommandBuffer:sourceTexture:histogram:histogramOffset:)));

		TestHistogramInfo info = { 256, NO, { 0, 0, 0, 0 }, { 1, 1, 1, 1 } };
		CHECK(raisesLoudly(^{ [[histogram alloc] initWithDevice: nil histogramInfo: &info]; }));
		id raw = [histogram alloc];
		CHECK(raisesLoudly(^{ [raw histogramSizeForSourceFormat: 70]; }));
		CHECK(raisesLoudly(^{ [raw encodeToCommandBuffer: nil sourceTexture: nil histogram: nil histogramOffset: 0]; }));
	}
	printf(failures ? "FAILED: %d\n" : "OK\n", failures);
	return failures != 0;
}
