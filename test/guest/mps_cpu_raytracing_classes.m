// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int check_unsupported_selector(Class cls, const char *name)
{
	int fds[2];
	if (pipe(fds) != 0) {
		perror("pipe");
		return 1;
	}

	fflush(stdout);
	fflush(stderr);
	pid_t child = fork();
	if (child < 0) {
		perror("fork");
		close(fds[0]);
		close(fds[1]);
		return 1;
	}
	if (child == 0) {
		if (fds[0] != STDERR_FILENO)
			close(fds[0]);
		if (dup2(fds[1], STDERR_FILENO) < 0)
			_exit(126);
		if (fds[1] != STDERR_FILENO)
			close(fds[1]);
		id obj = [[cls alloc] init];
		[obj performSelector:NSSelectorFromString(@"darlingNonexistentMPSSelector")];
		_exit(0);
	}

	close(fds[1]);
	char buf[4096];
	char discard[256];
	size_t used = 0;
	for (;;) {
		ssize_t n;
		if (used < sizeof(buf) - 1)
			n = read(fds[0], buf + used, sizeof(buf) - 1 - used);
		else
			n = read(fds[0], discard, sizeof(discard));
		if (n < 0) {
			if (errno == EINTR)
				continue;
			break;
		}
		if (n == 0)
			break;
		if (used < sizeof(buf) - 1)
			used += (size_t)n;
	}
	buf[used] = '\0';
	close(fds[0]);

	int status = 0;
	while (waitpid(child, &status, 0) < 0) {
		if (errno != EINTR) {
			perror("waitpid");
			return 1;
		}
	}
	if (!WIFSIGNALED(status) || WTERMSIG(status) != SIGABRT) {
		fprintf(stderr, "FAIL: %s unknown selector did not SIGABRT (status=%d)\n", name, status);
		return 1;
	}
	if (strstr(buf, "Method invocation in unsupported class") == NULL || strstr(buf, name) == NULL) {
		fprintf(stderr, "FAIL: %s stderr missing unsupported-class message (got '%s')\n", name, buf);
		return 1;
	}
	return 0;
}

int main(void)
{
	@autoreleasepool {
		const char *path = "/System/Library/Frameworks/MetalPerformanceShaders.framework/Versions/A/MetalPerformanceShaders";
		void *h = dlopen(path, RTLD_NOW | RTLD_FIRST);
		if (!h) {
			fprintf(stderr, "FAIL: dlopen %s: %s\n", path, dlerror());
			return 1;
		}

		const char *classes[] = {
			"MPSCPUAccelerationStructure",
			"MPSCPUAccelerationStructureTriangleGeometryDescriptor",
			"MPSCPUPrimitiveAccelerationStructureDescriptor",
			"MPSCPURayIntersector",
		};

		int failures = 0;
		for (size_t i = 0; i < sizeof(classes) / sizeof(classes[0]); i++) {
#ifdef __OBJC2__
			char sym[160];
			snprintf(sym, sizeof(sym), "OBJC_CLASS_$_%s", classes[i]);
			if (!dlsym(h, sym)) {
				fprintf(stderr, "FAIL: missing symbol %s\n", sym);
				failures++;
			}
#endif
			Class cls = NSClassFromString([NSString stringWithUTF8String:classes[i]]);
			if (!cls || ![cls isSubclassOfClass:[NSObject class]]) {
				fprintf(stderr, "FAIL: NSClassFromString(%s) invalid\n", classes[i]);
				failures++;
				continue;
			}
			id obj = [[cls alloc] init];
			if (!obj) {
				fprintf(stderr, "FAIL: [[%s alloc] init] returned nil\n", classes[i]);
				failures++;
				continue;
			}
			[obj release];
			failures += check_unsupported_selector(cls, classes[i]);
		}

		if (failures != 0)
			return 1;
		printf("PASS: mps_cpu_raytracing_classes\n");
		return 0;
	}
}
