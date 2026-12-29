// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// Host check of MTLSourceCompileCache, the memory of what mslc made of a source that
// -[MTLDevice newLibraryWithSource:options:error:] keeps, run against the real mslc:
//  - mslc makes the same bytes from the same source and macros every time, which is what lets a
//    compile be remembered;
//  - N requests for one source and macros run the compiler once, and a source or a macro that
//    differs in any way does not share an entry;
//  - a failing source is not remembered, the entry of a request is what a direct compile makes,
//    the budget drops the least recently used entry first, and threads asking at once all get
//    the one stored entry.
// It prints how long N requests take with and without the cache ("BENCH" lines, not checked).
//
// Build and run from the repository root, with MSLC the checkout of mslc and LIBMSLC a static
// libmslc.a built from MSLC/sources.cmake:
//
//   c++ -std=c++17 -O1 -Iprivate-include -I$MSLC/include test/source-compile-cache/source-compile-cache.cpp $LIBMSLC -pthread -o source-compile-cache && ./source-compile-cache

#include <Metal/MTLSourceCompileCache.h>

#include <mslc/mslc.h>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <memory>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

unsigned failures = 0;

void report(bool ok, const char* what) {
	std::printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	failures += !ok;
}

using Macros = std::vector<std::pair<std::string, std::string>>;
using Entry = MTLSourceCompileCache::Entry;

const std::string workSource = R"(
#include <metal_stdlib>
using namespace metal;

struct Vertex { float4 position [[position]]; float2 uv; };

vertex Vertex work_vertex(uint vid [[vertex_id]], constant float4* positions [[buffer(0)]]) {
	Vertex out;
	out.position = positions[vid];
	out.uv = positions[vid].xy * 0.5 + 0.5;
	return out;
}

fragment float4 work_fragment(Vertex in [[stage_in]], texture2d<float> image [[texture(0)]], sampler smp [[sampler(0)]]) {
	float4 color = image.sample(smp, in.uv);
#ifdef TINT
	color.rgb *= TINT;
#endif
	return color;
}

kernel void work_add(device const float* a [[buffer(0)]], device const float* b [[buffer(1)]],
	device float* result [[buffer(2)]], uint index [[thread_position_in_grid]])
{
	float sum = 0;
	for (int i = 0; i < 16; ++i) {
		sum += a[index] * float(i) + b[index];
	}
	result[index] = sum;
}
)";

std::atomic<unsigned> compilerRuns { 0 };

// What -[MTLDevice newLibraryWithSource:options:error:] does with mslc, counting the runs.
std::shared_ptr<const Entry> compile(const std::string& source, const Macros& macros, std::string* failure = nullptr) {
	++compilerRuns;

	MslcOptions options;
	mslc_default_options(&options);
	options.maskGridSize = 1;
	std::vector<const char*> names;
	std::vector<const char*> values;
	for (const auto& [name, value]: macros) {
		names.push_back(name.c_str());
		values.push_back(value.c_str());
	}
	if (!names.empty()) {
		options.macroNames = names.data();
		options.macroValues = values.data();
		options.macroCount = names.size();
	}

	uint8_t* spirv = nullptr;
	size_t spirvSize = 0;
	char* reflection = nullptr;
	char* diagnostic = nullptr;
	int status = mslc_translate(source.data(), source.size(), &options, &spirv, &spirvSize, &reflection, &diagnostic);

	std::shared_ptr<Entry> entry;
	if (status == 0) {
		entry = std::make_shared<Entry>();
		if (spirv) {
			entry->spirv.assign(spirv, spirv + spirvSize);
		}
		if (reflection) {
			entry->reflection = reflection;
		}
	} else if (failure) {
		*failure = diagnostic ? diagnostic : "";
	}
	mslc_free(spirv);
	mslc_free(reflection);
	mslc_free(diagnostic);
	return entry;
}

std::shared_ptr<const Entry> request(MTLSourceCompileCache& cache, const std::string& source, const Macros& macros) {
	return cache.findOrCompile(MTLSourceCompileCache::key(source.data(), source.size(), macros), [&] {
		return compile(source, macros);
	});
}

bool sameBytes(const Entry& a, const Entry& b) {
	return a.spirv == b.spirv && a.reflection == b.reflection;
}

std::shared_ptr<const Entry> sizedEntry(size_t spirvBytes) {
	auto entry = std::make_shared<Entry>();
	entry->spirv.assign(spirvBytes, 0);
	return entry;
}

void testPremise() {
	auto first = compile(workSource, {});
	auto second = compile(workSource, {});
	report(first && second && !first->spirv.empty() && !first->reflection.empty(), "mslc compiles the test source");
	report(first && second && sameBytes(*first, *second), "mslc makes the same module and reflection from the same source twice");

	Macros tint = { { "TINT", "0.5" } };
	auto tinted = compile(workSource, tint);
	report(tinted && first && tinted->spirv != first->spirv, "a macro changes the module, so macros are part of the key");
}

void testKey() {
	const Macros none;
	report(MTLSourceCompileCache::key("a", 1, none) == MTLSourceCompileCache::key("a", 1, none), "the key of one input is the same each time");
	report(MTLSourceCompileCache::key("a", 1, none) != MTLSourceCompileCache::key("b", 1, none), "another source has another key");
	report(MTLSourceCompileCache::key("ab", 2, none) != MTLSourceCompileCache::key("a", 1, { { "b", "" } }), "text moved from the source into a macro name has another key");
	report(MTLSourceCompileCache::key("x", 1, { { "ab", "c" } }) != MTLSourceCompileCache::key("x", 1, { { "a", "bc" } }), "a boundary moved between a macro name and value has another key");
	report(MTLSourceCompileCache::key("x", 1, { { "A", "1" }, { "B", "2" } }) != MTLSourceCompileCache::key("x", 1, { { "B", "2" }, { "A", "1" } }), "macros in another order have another key");
	report(MTLSourceCompileCache::key("x", 1, none, false) != MTLSourceCompileCache::key("x", 1, none, true), "the argument-buffer tier has another key");
	std::string withNul("a\0b", 3);
	report(MTLSourceCompileCache::key(withNul.data(), withNul.size(), none) != MTLSourceCompileCache::key("a", 1, none), "a source with a NUL byte is not cut short");
	report(MTLSourceCompileCache::key(nullptr, 0, none) == MTLSourceCompileCache::key("", 0, none), "a null zero-length source matches an empty source");
}

void testRepeatedRequests() {
	MTLSourceCompileCache cache;
	compilerRuns = 0;
	std::shared_ptr<const Entry> last;
	bool allSame = true;
	for (int i = 0; i < 25; ++i) {
		auto entry = request(cache, workSource, {});
		allSame = allSame && entry && (!last || entry == last);
		last = entry;
	}
	report(compilerRuns == 1, "25 requests for one source run the compiler once");
	report(cache.hits() == 24 && cache.misses() == 1 && cache.entryCount() == 1, "24 hits, 1 miss, 1 entry");
	report(allSame, "every request gets the one entry");

	auto direct = compile(workSource, {});
	report(last && direct && sameBytes(*last, *direct), "the entry holds what a direct compile makes");

	compilerRuns = 0;
	auto tinted = request(cache, workSource, { { "TINT", "0.5" } });
	auto tintedAgain = request(cache, workSource, { { "TINT", "0.5" } });
	auto otherTint = request(cache, workSource, { { "TINT", "0.25" } });
	auto changed = request(cache, workSource + "\n// another source\n", {});
	report(compilerRuns == 3 && tinted == tintedAgain && tinted != last && otherTint != tinted && changed != last, "another macro, macro value or source compiles again and has an entry of its own");
}

void testFailureIsNotKept() {
	MTLSourceCompileCache cache;
	const std::string broken = "kernel void k() { out_of_scope_identifier = 1; }";
	compilerRuns = 0;
	std::string reason;
	auto first = cache.findOrCompile(MTLSourceCompileCache::key(broken.data(), broken.size(), {}), [&] { return compile(broken, {}, &reason); });
	auto second = cache.findOrCompile(MTLSourceCompileCache::key(broken.data(), broken.size(), {}), [&] { return compile(broken, {}); });
	report(!first && !second && !reason.empty(), "a source that does not compile gives no entry and a diagnostic");
	report(compilerRuns == 2 && cache.entryCount() == 0, "it is compiled again each time, so its diagnostic is reported each time");
}

void testBudget() {
	// each entry is 100 bytes of module plus its 1 byte key, and the budget holds two of them
	MTLSourceCompileCache cache(250);
	auto make = [](size_t bytes) { return [bytes] { return sizedEntry(bytes); }; };
	cache.findOrCompile("a", make(100));
	cache.findOrCompile("b", make(100));
	cache.findOrCompile("a", make(100));      // a is now the more recent
	cache.findOrCompile("c", make(100));      // over budget: b, the least recently used, goes
	unsigned runs = 0;
	auto counted = [&](size_t bytes) { return [&runs, bytes] { ++runs; return sizedEntry(bytes); }; };
	cache.findOrCompile("a", counted(100));
	cache.findOrCompile("c", counted(100));
	report(runs == 0, "the entries used last stay when the budget is passed");
	cache.findOrCompile("b", counted(100));
	report(runs == 1, "the least recently used entry was dropped");

	auto huge = cache.findOrCompile("huge", [] { return sizedEntry(10000); });
	report(huge && huge->spirv.size() == 10000, "an entry larger than the budget is handed out");
	runs = 0;
	cache.findOrCompile("huge", counted(10000));
	report(runs == 1, "and is not kept");

	MTLSourceCompileCache zero(0);
	runs = 0;
	auto empty = zero.findOrCompile("", [&] { ++runs; return sizedEntry(0); });
	report(empty && zero.entryCount() == 0 && runs == 1, "a zero-budget cache keeps nothing");
}

void testThreads() {
	MTLSourceCompileCache cache;
	compilerRuns = 0;
	std::vector<std::shared_ptr<const Entry>> got(8);
	std::vector<std::thread> threads;
	for (size_t i = 0; i < got.size(); ++i) {
		threads.emplace_back([&, i] { got[i] = request(cache, workSource, {}); });
	}
	for (auto& thread: threads) {
		thread.join();
	}
	bool same = true;
	for (const auto& entry: got) {
		same = same && entry && entry == got[0];
	}
	report(same, "threads asking for one source at once all get the stored entry");
	report(compilerRuns >= 1 && compilerRuns <= got.size() && cache.entryCount() == 1, "and it is stored once");
}

void testBench() {
	constexpr int libraries = 20;
	auto time = [](auto&& body) {
		auto start = std::chrono::steady_clock::now();
		body();
		return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
	};

	compilerRuns = 0;
	double without = time([] { for (int i = 0; i < libraries; ++i) { compile(workSource, {}); } });
	unsigned runsWithout = compilerRuns;

	MTLSourceCompileCache cache;
	compilerRuns = 0;
	double with = time([&] { for (int i = 0; i < libraries; ++i) { request(cache, workSource, {}); } });
	unsigned runsWith = compilerRuns;

	std::printf("BENCH %d libraries made from one source (a %zu byte source with 3 functions)\n", libraries, workSource.size());
	std::printf("BENCH compiling every time (before): %u mslc runs, %.1f ms\n", runsWithout, without);
	std::printf("BENCH through MTLSourceCompileCache (after): %u mslc runs, %.1f ms\n", runsWith, with);
	report(runsWithout == libraries && runsWith == 1, "20 libraries from one source: 20 compiler runs before, 1 after");
}

}

int main() {
	testPremise();
	testKey();
	testRepeatedRequests();
	testFailureIsNotKept();
	testBudget();
	testThreads();
	testBench();
	std::printf("%u failure(s)\n", failures);
	return failures ? 1 : 0;
}
