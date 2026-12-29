// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// Exercises composited drawable acquisition in a hidden context, from the main
// thread without a run-loop turn and from a worker. Exits 77 without Metal.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CALayerContext.h>
#import <dispatch/dispatch.h>

static void pump(void)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
}

static BOOL renderFrames(CAMetalLayer* layer, id<MTLCommandQueue> queue)
{
	for (unsigned frame = 0; frame < 60; ++frame) {
		@autoreleasepool {
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (!drawable) {
				return NO;
			}
			MTLRenderPassDescriptor* pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.colorAttachments[0].texture = drawable.texture;
			pass.colorAttachments[0].loadAction = MTLLoadActionClear;
			pass.colorAttachments[0].storeAction = MTLStoreActionStore;
			pass.colorAttachments[0].clearColor = MTLClearColorMake(0.25, 0.5, 0.75, 1);
			id<MTLCommandBuffer> commands = [queue commandBuffer];
			[[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
			[commands presentDrawable: drawable];
			[commands commit];
			[commands waitUntilCompleted];
			if (commands.status != MTLCommandBufferStatusCompleted) {
				return NO;
			}
		}
	}
	return YES;
}

int main(void)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			puts("SKIP no Metal device");
			return 77;
		}

		// With no native subwindow the compositing context uses the 60 Hz fallback.
		CALayerContext* context = [[CALayerContext alloc] initWithFrame: CGRectMake(0, 0, 64, 48)];
		if (!context) {
			puts("FAIL could not create a compositing context");
			return 1;
		}
		CAMetalLayer* layer = [CAMetalLayer layer];
		layer.device = device;
		layer.drawableSize = CGSizeMake(64, 48);
		layer.maximumDrawableCount = 2;
		[context setHidden: YES];
		[context setLayer: layer];
		id<MTLCommandQueue> queue = [device newCommandQueue];

		CFTimeInterval start = CACurrentMediaTime();
		const BOOL mainRendered = renderFrames(layer, queue);
		const CFTimeInterval mainElapsed = CACurrentMediaTime() - start;
		const BOOL mainPassed = mainRendered && mainElapsed >= 0.9;
		printf("%s main thread rendered 60 hidden frames in %.3f s\n", mainPassed ? "PASS" : "FAIL", mainElapsed);

		layer.drawableSize = CGSizeMake(80, 56);
		@autoreleasepool {
			id<CAMetalDrawable> resized = [layer nextDrawable];
			if (!resized || resized.texture.width != 80 || resized.texture.height != 56) {
				puts("FAIL missing resized drawable");
				return 1;
			}
		}

		dispatch_semaphore_t done = dispatch_semaphore_create(0);
		__block BOOL workerPassed = NO;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			@autoreleasepool {
				const CFTimeInterval workerStart = CACurrentMediaTime();
				const BOOL rendered = renderFrames(layer, queue);
				const CFTimeInterval elapsed = CACurrentMediaTime() - workerStart;
				workerPassed = rendered && elapsed >= 0.9;
				printf("%s worker rendered 60 hidden frames in %.3f s\n", workerPassed ? "PASS" : "FAIL", elapsed);
				dispatch_semaphore_signal(done);
			}
		});
		const CFTimeInterval deadline = CACurrentMediaTime() + 8;
		while (dispatch_semaphore_wait(done, DISPATCH_TIME_NOW) != 0) {
			if (CACurrentMediaTime() >= deadline) {
				puts("FAIL worker did not finish");
				return 1;
			}
			pump();
		}
		dispatch_release(done);
		[queue release];
		[context invalidate];
		[context release];
		return !(mainPassed && workerPassed);
	}
}
