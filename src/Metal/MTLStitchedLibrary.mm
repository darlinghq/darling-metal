// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLBinaryArchiveInternal.h>
#import <Metal/MTLDeviceInternal.h>
#import <Metal/MTLFunctionStitching.h>
#import <Metal/MTLLibraryInternal.h>

// the descriptor classes exist in 64-bit processes only
#if DARLING_METAL_ENABLED && __LP64__

#include <indium/function-stitching.hpp>
#include <indium/library.private.hpp>

#include <algorithm>
#include <cstring>
#include <stdexcept>
#include <unordered_map>

namespace {
	std::string nameOf(NSString* name) {
		const char* bytes = [name isKindOfClass: [NSString class]] ? name.UTF8String : nullptr;
		if (!bytes || !*bytes || std::strlen(bytes) != [name lengthOfBytesUsingEncoding: NSUTF8StringEncoding])
			throw std::invalid_argument("A graph or call needs a valid function name");
		return bytes;
	}

	Indium::StitchingGraph convertGraph(MTLFunctionStitchingGraph* graph) {
		if (![graph isKindOfClass: [MTLFunctionStitchingGraph class]])
			throw std::invalid_argument("A stitched library needs function stitching graphs");

		Indium::StitchingGraph result;
		result.name = nameOf(graph.functionName);
		std::unordered_map<MTLFunctionStitchingFunctionNode*, size_t> indices;
		NSMutableArray<MTLFunctionStitchingFunctionNode*>* nodes = [NSMutableArray arrayWithArray: graph.nodes ?: @[]];
		if (graph.outputNode && [nodes indexOfObjectIdenticalTo: graph.outputNode] == NSNotFound)
			[nodes addObject: graph.outputNode];
		for (MTLFunctionStitchingFunctionNode* node in nodes) {
			if (![node isKindOfClass: [MTLFunctionStitchingFunctionNode class]])
				throw std::invalid_argument("Graph " + result.name + " has an invalid call node");
			if (!indices.emplace(node, indices.size()).second)
				throw std::invalid_argument("Graph " + result.name + " lists a call node twice");
		}
		auto indexOf = [&](MTLFunctionStitchingFunctionNode* node, const char* kind) {
			auto found = indices.find(node);
			if (found == indices.end())
				throw std::invalid_argument("Graph " + result.name + " has a " + kind + " outside the graph");
			return found->second;
		};

		if (!nodes.count)
			throw std::invalid_argument("Graph " + result.name + " has neither nodes nor an output node");
		if (graph.outputNode) result.output = indexOf(graph.outputNode, "result node");
		for (id attribute in graph.attributes) {
			if ([attribute isKindOfClass: [MTLFunctionStitchingAttributeAlwaysInline class]]) result.alwaysInline = true;
		}
		for (MTLFunctionStitchingFunctionNode* node in nodes) {
			Indium::StitchingNode call;
			call.name = nameOf(node.name);
			for (id argument in node.arguments) {
				if ([argument isKindOfClass: [MTLFunctionStitchingInputNode class]])
					call.arguments.emplace_back(Indium::StitchingInput { [(MTLFunctionStitchingInputNode*)argument argumentIndex] });
				else
					call.arguments.emplace_back(Indium::StitchingResult { indexOf(argument, "argument node") });
			}
			for (MTLFunctionStitchingFunctionNode* dependency in node.controlDependencies)
				call.controlDependencies.push_back(indexOf(dependency, "control dependency"));
			result.nodes.push_back(std::move(call));
		}
		return result;
	}

	void libraryError(NSError** error, MTLLibraryError code, const std::string& reason) {
		if (error) {
			NSString* message = [NSString stringWithUTF8String: reason.c_str()];
			*error = [NSError errorWithDomain: MTLLibraryErrorDomain code: code
				userInfo: @{ NSLocalizedDescriptionKey: message ?: @"Could not stitch the library" }];
		}
	}
}

id<MTLLibrary> MTLNewStitchedLibrary(MTLDeviceInternal* device, MTLStitchedLibraryDescriptor* descriptor, NSError** error)
{
	if (error) *error = nil;
	try {
		if (![descriptor isKindOfClass: [MTLStitchedLibraryDescriptor class]])
			throw std::invalid_argument("A stitched library descriptor is required");
		// macOS 27.3 refuses a descriptor without graphs or functions, and a graph with nothing to do
		if (!descriptor.functionGraphs.count || !descriptor.functions.count) {
			libraryError(error, MTLLibraryErrorInternal, "A stitched library needs function graphs and functions");
			return nil;
		}
		std::vector<Indium::StitchingGraph> graphs;
		try {
			for (MTLFunctionStitchingGraph* graph in descriptor.functionGraphs) {
				auto converted = convertGraph(graph);
				// of several graphs with one name, macOS 27.3 makes the last
				auto same = std::find_if(graphs.begin(), graphs.end(), [&](const auto& other) { return other.name == converted.name; });
				if (same != graphs.end()) *same = std::move(converted);
				else graphs.push_back(std::move(converted));
			}
		} catch (const std::invalid_argument& exception) {
			// macOS 27.3 reports a graph that refers to a node it does not list as an internal error, and
			// a function that is not there or that gets the wrong number of arguments as a compile failure
			libraryError(error, MTLLibraryErrorInternal, exception.what());
			return nil;
		}

		std::vector<std::shared_ptr<Indium::Function>> functions;
		bool source = false;
		bool air = false;
		for (MTLFunctionInternal* function in descriptor.functions) {
			if (![function isKindOfClass: [MTLFunctionInternal class]] || function.device != device) {
				libraryError(error, MTLLibraryErrorUnsupported, "A stitching function was not created by this Metal device");
				return nil;
			}
			auto owner = (MTLLibraryInternal*)function.metalLibrary;
			if (owner.source) source = true;
			else air = true;
			functions.push_back(function.function);
		}
		if (source) {
			libraryError(error, MTLLibraryErrorUnsupported, air
				? "Stitching source and precompiled Metal functions together requires a linker between SPIR-V and AIR"
				: "Runtime-compiled stitchable functions need source signatures and pipeline linkage in mslc");
			return nil;
		}

		std::string reason;
		auto library = Indium::newStitchedLibrary(device.device, functions, graphs, &reason);
		if (!library) {
			libraryError(error, MTLLibraryErrorCompileFailure, reason);
			return nil;
		}
		const auto& bitcode = std::static_pointer_cast<Indium::PrivateLibrary>(library)->stitchedAir();
		NSMutableData* contents = [NSMutableData data];
		for (const auto& graph: graphs) {
			const auto& bytes = bitcode.at(graph.name);
			const uint64_t size = bytes.size();
			[contents appendBytes: &size length: sizeof(size)];
			[contents appendBytes: bytes.data() length: bytes.size()];
		}
		auto result = [[MTLLibraryInternal alloc] initWithLibrary: library device: device
			contents: contents.bytes length: contents.length];
		// Unlike a pipeline state, a stitched library that must come from an archive is not made when
		// there is no archive (macOS 27.3, compile failure for both a miss and no archives).
		if (descriptor.options & MTLStitchedLibraryOptionFailOnBinaryArchiveMiss) {
			NSMutableArray<id<MTLFunction>>* visible = [NSMutableArray arrayWithCapacity: result.functionNames.count];
			for (NSString* name in result.functionNames)
				[visible addObject: [[result newFunctionWithName: name] autorelease]];
			if (!descriptor.binaryArchives.count || !MTLBinaryArchivesContainFunctions(descriptor.binaryArchives, visible, nullptr)) {
				libraryError(error, MTLLibraryErrorCompileFailure, "The stitched library is not in the binary archives");
				[result release];
				return nil;
			}
		}
		return result;
	} catch (const std::exception& exception) {
		libraryError(error, MTLLibraryErrorCompileFailure, exception.what());
		return nil;
	}
}
#endif
