# SPDX-FileCopyrightText: 2026 Darling Developers
# SPDX-License-Identifier: MPL-2.0

project(metal)

remove_sdk_framework(Metal)
remove_sdk_framework(MetalKit)
remove_sdk_framework(MetalPerformanceShaders)

# mslc's sources and include directories. Metal.framework includes mslc's
# header even when it is built without Metal support, so this is needed either way.
include(deps/mslc/sources.cmake)

if (BUILD_METAL)
	add_subdirectory(deps/indium)

	#
	# mslc, an MSL to Vulkan SPIR-V compiler, linked into Metal.framework so that
	# -[MTLDevice newLibraryWithSource:options:error:] has a front end to call.
	#
	# mslc's own CMakeLists.txt is deliberately not used. It builds a CLI driver
	# and test programs, none of which belong in the guest, so the library
	# sources and include directories come from the sources.cmake that mslc
	# provides for embedders; the list therefore always matches the pinned
	# revision.
	#
	# The public surface is a C ABI declared in deps/mslc/include/mslc/mslc.h, which
	# is what Metal.framework includes. No C++ of mslc's is visible past it.
	#
	set(DYLIB_INSTALL_NAME "/usr/lib/darling/libmslc.dylib")
	# 64-bit only: mslc uses 128-bit integers, which the 32-bit slice cannot compile. Metal loads
	# the library when source is compiled instead of linking it, so its 32-bit slice does not
	# need it (see MTLDevice.mm).
	set(DARLING_LIB_64BIT_ONLY TRUE)
	add_darling_library(mslc ${MSLC_LIBRARY_SOURCES})
	set(DARLING_LIB_64BIT_ONLY FALSE)

	install(TARGETS mslc DESTINATION libexec/darling/usr/lib/darling)

	target_include_directories(mslc
		PUBLIC ${MSLC_PUBLIC_INCLUDE_DIRS}
		PRIVATE ${MSLC_PRIVATE_INCLUDE_DIRS}
	)

	set_target_properties(mslc PROPERTIES
		CXX_STANDARD 17
		CXX_STANDARD_REQUIRED ON
		CXX_EXTENSIONS OFF
	)

	target_link_libraries(mslc PRIVATE
		cxx
		system
	)
endif()

#
# Metal
#

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "1.0.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(Metal
	VERSION ${FRAMEWORK_VERSION}
	HEADER "include/Metal"
)

if (BUILD_METAL)
	set(METAL_LINK_INDIUM indium)
	set(METAL_LINK_MSLC "")
else()
	set(METAL_LINK_INDIUM "")
	set(METAL_LINK_MSLC "")
endif()

add_framework(Metal
	# Metal is not supported in 32-bit apps, but it does still link successfully into such apps.
	# thus, we have to provide a 32-bit build of the framework, but it doesn't have to provide any
	# functionality. so e.g. we can use modern objc features like non-fragile classes.
	FAT
	CURRENT_VERSION
	VERSION ${FRAMEWORK_VERSION}

	SOURCES
		src/Metal/MTL4ArgumentTable.mm
		src/Metal/MTL4Descriptors.mm
		src/Metal/MTL4RenderPass.mm
		src/Metal/MTLAccelerationStructure.mm
		src/Metal/MTLAccelerationStructureDescriptor.mm
		src/Metal/MTLAccelerationStructureGeometryDescriptor.mm
		src/Metal/MTLArgument.mm
		src/Metal/MTLArgumentDescriptor.mm
		src/Metal/MTLArgumentEncoder.mm
		src/Metal/MTLBinaryArchive.mm
		src/Metal/MTLBlitPass.mm
		src/Metal/MTLBlitCommandEncoder.mm
		src/Metal/MTLBuffer.mm
		src/Metal/MTLCaptureManager.mm
		src/Metal/MTLCommandBuffer.mm
		src/Metal/MTLParallelRenderCommandEncoder.mm
		src/Metal/MTLCommandBufferDescriptor.mm
		src/Metal/MTLCommandQueue.mm
		src/Metal/MTLCommandQueueDescriptor.mm
		src/Metal/MTLCompileOptions.mm
		src/Metal/MTLComputeCommandEncoder.mm
		src/Metal/MTLComputePipeline.mm
		src/Metal/MTLCounters.mm
		src/Metal/MTLDataTypeInfo.mm
		src/Metal/MTLPrivateFailLoud.mm
		src/Metal/MTLDepthStencilDescriptor.mm
		src/Metal/MTLDescriptorObjects.mm
		src/Metal/MTLDevice.mm
		private-include/Metal/MTLDeviceStorageCapabilities.h
		src/Metal/MTLDeviceCertification.mm
		src/Metal/MTLRenderPipelineExtras.mm
		src/Metal/MTLComputePipelineExtras.mm
		src/Metal/MTLTextureExtras.mm
		src/Metal/MTLBufferExtras.mm
		src/Metal/MTLBinaryArchiveExtras.mm
		src/Metal/MTLLibraryExtras.mm
		src/Metal/MTLHeapExtras.mm
		src/Metal/MTLCommandBufferExtras.mm
		src/Metal/MTLArgumentEncoderExtras.mm
		src/Metal/MTLBlitEncoderExtras.mm
		src/Metal/MTLRenderEncoderExtras.mm
		src/Metal/MTLComputeEncoderExtras.mm
		src/Metal/MTLDeviceExtras.mm
		src/Metal/MTLDiagnostics.mm
		src/Metal/MTLDrawable.mm
		src/Metal/MTLDynamicLibrary.mm
		src/Metal/MTLEvent.mm
		src/Metal/MTLFence.mm
		src/Metal/MTLFunctionConstantValues.mm
		src/Metal/MTLFunctionDescriptor.mm
		src/Metal/MTLFunctionStitching.mm
		src/Metal/MTLHeap.mm
		src/Metal/MTLIndirectCommandBuffer.mm
		src/Metal/MTLIndirectCommandBufferExecution.mm
		src/Metal/MTLIntersectionFunctionTable.mm
		src/Metal/MTLIOSurfaceCopy.mm
		src/Metal/MTLLibrary.mm
		src/Metal/MTLLinkedFunctions.mm
		src/Metal/MTLVisibleFunctionTable.mm
		src/Metal/MTLMSLReflection.mm
		src/Metal/MTLPipeline.mm
		src/Metal/MTLMeshRenderPipeline.mm
		src/Metal/MTLPixelFormatInfo.mm
		src/Metal/MTLRenderCommandEncoder.mm
		src/Metal/MTLRenderPipeline.mm
		src/Metal/MTLResidencySet.mm
		src/Metal/MTLSamplerDescriptor.mm
		src/Metal/MTLSamplerState.mm
		src/Metal/MTLShaderCache.mm
		src/Metal/MTLSharedEvent.mm
		src/Metal/MTLStencilDescriptor.mm
		src/Metal/MTLStageInputOutputDescriptor.mm
		src/Metal/MTLTexture.mm
		src/Metal/MTLTextureHandoff.mm
		src/Metal/MTLTextureDescriptor.mm
		src/Metal/MTLVisibleFunctionTable.mm
		src/Metal/MTLTileRenderPipeline.mm
		src/Metal/MTLValidation.mm
		src/Metal/MTLVertexDescriptor.mm
		src/Metal/Metal.mm

	DEPENDENCIES
		system
		objc
		Foundation
		IOSurface
		IOKit
		${METAL_LINK_INDIUM}
		${METAL_LINK_MSLC}
		cxx
)

set_target_properties(Metal
	PROPERTIES
		CXX_STANDARD 17
		CXX_STANDARD_REQUIRED ON
		CXX_EXTENSIONS OFF
)

target_include_directories(Metal PUBLIC
	include
)

target_include_directories(Metal PRIVATE
	private-include
)

# private API
add_library(Metal_private INTERFACE)
target_link_libraries(Metal_private INTERFACE
	Metal
)
target_include_directories(Metal_private INTERFACE
	private-include
)

if (BUILD_METAL)
	target_compile_definitions(Metal PUBLIC
		DARLING_METAL_ENABLED=1
	)
	target_include_directories(Metal PRIVATE
		"$<TARGET_PROPERTY:indium_private,INTERFACE_INCLUDE_DIRECTORIES>"
	)
endif()

#
# MTLSimImplementation: the host side of the iOS Simulator's Metal driver
#

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "1.0.0")

set(FRAMEWORK_VERSION "A")

add_framework(MTLSimImplementation
	PRIVATE
	CURRENT_VERSION
	VERSION ${FRAMEWORK_VERSION}

	SOURCES
		src/MTLSimImplementation/MTLSimImplementation.m

	DEPENDENCIES
		system
		objc
		Foundation
		IOSurface
		Metal
)

#
# MetalKit
#

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "113.0.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(MetalKit
	VERSION ${FRAMEWORK_VERSION}
	HEADER "include/MetalKit"
)

target_include_directories(Metal PRIVATE ${MSLC_PUBLIC_INCLUDE_DIRS})
if (BUILD_METAL)
	add_dependencies(Metal mslc)
endif()

add_framework(MetalKit
	FAT
	CURRENT_VERSION
	VERSION ${FRAMEWORK_VERSION}

	SOURCES
		src/MetalKit/MTKModel.m
		src/MetalKit/MTKTextureLoader.m
		src/MetalKit/MTKView.m

	DEPENDENCIES
		AppKit
		system
		objc
		Foundation
		Metal
		ModelIO
		QuartzCore
		CoreGraphics
		ImageIO
)

target_include_directories(MetalKit PUBLIC
	include
)

target_include_directories(MetalKit PRIVATE
	private-include
	${CMAKE_SOURCE_DIR}/src/external/foundation/internal_include
)

# The Mac Catalyst MetalKit, where MTKView is a UIView.  Catalyst binaries load it from /System/iOSSupport.
darling_iossupport_twin(MetalKit
	DEPENDENCIES
		system
		objc
		Foundation
		AppKit
		Metal
		ModelIO
		QuartzCore
		CoreGraphics
		ImageIO
)
target_compile_definitions(MetalKit_iOSSupport PRIVATE DARLING_IOSSUPPORT=1)

#
# MetalPerformanceShaders
#

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "122.5.6")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(MetalPerformanceShaders
	VERSION ${FRAMEWORK_VERSION}
	HEADER "include/MetalPerformanceShaders"
)

add_framework(MetalPerformanceShaders
	FAT
	CURRENT_VERSION
	VERSION ${FRAMEWORK_VERSION}

	SOURCES
		src/MPSKernel.m
		src/MPSMatrixKernel.m
		src/MPSNNDefaultPadding.m
		src/MPSCNNKernel.m
		src/MPSCNNDispatch.m
		src/MPSRNNDescriptor.m
		src/MPSRNNDispatch.m
		src/MPSRNNInference.m
		src/MPSRNNModel.m
		src/MPSRNNSequence.m
		src/MPSRNNState.m
		src/MPSRNNTraining.m
		src/MPSRNNInternal.h
		src/MPSRNNShaderTypes.h
		include/MetalPerformanceShaders/MPSRNNLayer.h
		src/mps/rnn-forward.metal.inc
		src/mps/rnn-backward.metal.inc
		src/mps/rnn-transfer.metal.inc
		src/MPSCNNInternal.h
		src/MPSCNNShaderTypes.h
		src/MPSCNNConvolution.m
		src/MPSCNNConvolutionDescriptor.m
		src/MPSCNNConvolutionInternal.h
		src/MPSCNNNeuron.m
		src/MPSCNNPooling.m
		src/MPSCNNUpsampling.m
		include/MetalPerformanceShaders/MPSCNNKernel.h
		include/MetalPerformanceShaders/MPSCNNConvolution.h
		include/MetalPerformanceShaders/MPSCNNNeuronType.h
		include/MetalPerformanceShaders/MPSCNNNeuron.h
		include/MetalPerformanceShaders/MPSCNNPooling.h
		include/MetalPerformanceShaders/MPSCNNUpsampling.h
		include/MetalPerformanceShaders/MPSNNGradientState.h
		src/mps/cnn-image.metal.inc
		src/mps/cnn-activation.metal.inc
		src/mps/cnn-convolution.metal.inc
		src/mps/cnn-gram.metal.inc
		src/mps/cnn-neuron.metal.inc
		src/mps/cnn-pooling.metal.inc
		src/mps/cnn-upsampling.metal.inc
		src/MPSCNNImageOperations.h
		src/MPSCNNImageOperationTypes.h
		src/MPSCNNNormalizationInternal.h
		src/MPSCNNBatchNormalization.m
		src/MPSCNNDropout.m
		src/MPSCNNGroupNormalization.m
		src/MPSCNNLoss.m
		src/MPSCNNLossYOLO.m
		src/MPSCNNLossInternal.h
		src/MPSCNNLossTypes.h
		src/MPSNNGraph.m
		src/MPSNNGraphFilters.m
		src/MPSNNGraphInternal.h
		src/MPSNNGraphKernels.m
		src/MPSNNGraphNodes.m
		src/MPSNNGraphPlan.c
		src/MPSNNGraphPlan.h
		src/MPSNNOptimizers.m
		src/MPSNNOptimizerTypes.h
		include/MetalPerformanceShaders/MPSCNNLoss.h
		include/MetalPerformanceShaders/MPSCNNTypes.h
		include/MetalPerformanceShaders/MPSNNGraph.h
		include/MetalPerformanceShaders/MPSNNGraphNodes.h
		include/MetalPerformanceShaders/MPSNNOptimizers.h
		src/mps/cnn-loss.metal.inc
		src/mps/nn-optimizer.metal.inc
		src/MPSCNNMath.m
		src/MPSCNNNormalization.m
		src/MPSCNNNormalizationCommon.m
		src/MPSCNNNormalizationWeights.m
		src/MPSCNNSoftMax.m
		src/MPSNNReduce.m
		src/MPSNNReshape.m
		src/MPSNNResize.m
		include/MetalPerformanceShaders/MPSCNNBatchNormalization.h
		include/MetalPerformanceShaders/MPSCNNDropout.h
		include/MetalPerformanceShaders/MPSCNNGroupNormalization.h
		include/MetalPerformanceShaders/MPSCNNInstanceNormalization.h
		include/MetalPerformanceShaders/MPSCNNMath.h
		include/MetalPerformanceShaders/MPSCNNNormalization.h
		include/MetalPerformanceShaders/MPSCNNNormalizationWeights.h
		include/MetalPerformanceShaders/MPSCNNSoftMax.h
		include/MetalPerformanceShaders/MPSNNGridSample.h
		include/MetalPerformanceShaders/MPSNNReduce.h
		include/MetalPerformanceShaders/MPSNNReshape.h
		include/MetalPerformanceShaders/MPSNNResize.h
		include/MetalPerformanceShaders/MPSNNSlice.h
		src/mps/cnn-output.metal.inc
		src/mps/cnn-arithmetic.metal.inc
		src/mps/cnn-dropout.metal.inc
		src/mps/cnn-geometry.metal.inc
		src/mps/cnn-local-normalization.metal.inc
		src/mps/cnn-normalize.metal.inc
		src/mps/cnn-reduce.metal.inc
		src/mps/cnn-softmax.metal.inc
		include/MetalPerformanceShaders/MPSNeuralNetworkTypes.h
		include/MetalPerformanceShaders/MPSKernel.h
		include/MetalPerformanceShaders/MPSKernelTypes.h
		include/MetalPerformanceShaders/MPSFunctionConstantIndices.h
		include/MetalPerformanceShaders/MPSImageKernel.h
		include/MetalPerformanceShaders/MPSMatrixTypes.h
		src/MPSDispatch.m
		src/mps/predicate.metal.inc
		src/MPSImage.m
		src/MPSTemporaryResources.m
		src/MPSTemporaryResources.h
		include/MetalPerformanceShaders/MPSImage.h
		src/MPSImageGaussianBlur.m
		src/MPSImageScale.m
		src/MPSImageArithmetic.m
		src/MPSImageBox.m
		src/MPSImagePyramid.m
		src/MPSImageGuidedFilter.m
		src/MPSImageConversion.m
		src/MPSImageCopy.m
		src/MPSImageEDLines.m
		src/MPSImageFilterEdge.m
		src/MPSImageFilterInternal.h
		src/MPSImageFilterPoint.m
		src/MPSImageFilterReduce.m
		src/MPSImageFilterWindow.m
		src/MPSImageHistogram.m
		src/MPSImageKeypoint.m
		src/MPSImageLaplacianPyramid.m
		src/MPSImageMath.m
		src/mps/filter-arithmetic.metal.inc
		src/mps/filter-conversion.metal.inc
		src/mps/filter-copy.metal.inc
		src/mps/filter-edge.metal.inc
		src/mps/filter-edlines.metal.inc
		src/mps/filter-gaussian.metal.inc
		src/mps/filter-guided.metal.inc
		src/mps/filter-histogram.metal.inc
		src/mps/filter-keypoint.metal.inc
		src/mps/filter-point.metal.inc
		src/mps/filter-pyramid.metal.inc
		src/mps/filter-reduce.metal.inc
		src/mps/filter-region.metal.inc
		src/mps/filter-scale.metal.inc
		src/mps/filter-separable-window.metal.inc
		src/mps/filter-window.metal.inc
		include/MetalPerformanceShaders/MPSImageConvolution.h
		include/MetalPerformanceShaders/MPSImageCopy.h
		include/MetalPerformanceShaders/MPSImageDistanceTransform.h
		include/MetalPerformanceShaders/MPSImageEDLines.h
		include/MetalPerformanceShaders/MPSImageHistogram.h
		include/MetalPerformanceShaders/MPSImageIntegral.h
		include/MetalPerformanceShaders/MPSImageKeypoint.h
		include/MetalPerformanceShaders/MPSImageMath.h
		include/MetalPerformanceShaders/MPSImageMedian.h
		include/MetalPerformanceShaders/MPSImageMorphology.h
		include/MetalPerformanceShaders/MPSImageReduce.h
		include/MetalPerformanceShaders/MPSImageStatistics.h
		include/MetalPerformanceShaders/MPSImageThreshold.h
		include/MetalPerformanceShaders/MPSImageTranspose.h
		include/MetalPerformanceShaders/MPSImageTypes.h
		include/MetalPerformanceShaders/MPSImageResampling.h
		include/MetalPerformanceShaders/MPSImageGuidedFilter.h
		include/MetalPerformanceShaders/MPSImageConversion.h
		src/MPSMatrix.m
		src/MPSVector.m
		src/MPSMatrixInternal.h
		src/MPSMatrixCompute.m
		src/MPSMatrixProducts.m
		src/MPSMatrixReductions.m
		src/MPSMatrixFactorization.m
		src/MPSMatrixLayers.m
		src/MPSMatrixCombination.m
		src/MPSMatrixRandom.m
		src/mps/matrix-random.metal.inc
		src/mps/matrix-combination.metal.inc
		src/mps/neurons.metal.inc
		src/mps/matrix-layers.metal.inc
		src/mps/matrix-factorization.metal.inc
		src/mps/matrix-products.metal.inc
		src/mps/matrix-product-blocked.metal.inc
		src/mps/matrix-reductions.metal.inc
		src/MPSMatrixCompute.h
		src/MPSMatrixComputeTypes.h
		src/mps/matrix-compute.metal.inc
		include/MetalPerformanceShaders/MPSMatrixBatchNormalization.h
		include/MetalPerformanceShaders/MPSMatrixCombination.h
		include/MetalPerformanceShaders/MPSMatrixDecomposition.h
		include/MetalPerformanceShaders/MPSMatrixFindTopK.h
		include/MetalPerformanceShaders/MPSMatrixFullyConnected.h
		include/MetalPerformanceShaders/MPSMatrixMultiplication.h
		include/MetalPerformanceShaders/MPSMatrixNeuron.h
		include/MetalPerformanceShaders/MPSMatrixRandom.h
		include/MetalPerformanceShaders/MPSMatrixSoftMax.h
		include/MetalPerformanceShaders/MPSMatrixSolve.h
		include/MetalPerformanceShaders/MPSMatrixSum.h
		include/MetalPerformanceShaders/MPSMatrix.h
		src/mps/matrix-multiply.metal.inc
		src/MPSNDArray.m
		src/MPSNDArrayInternal.h
		src/MPSNDArrayTransfer.m
		src/MPSNDArrayBufferLayout.h
		src/mps/ndarray-transfer.metal.inc
		src/mps/ndarray-image.metal.inc
		src/MPSNDArrayKernel.m
		src/MPSNDArrayKernelInternal.h
		src/MPSNDArrayKernelLayout.h
		src/MPSNDArrayDispatch.m
		src/MPSNDArrayIndexing.m
		src/MPSNDArrayArithmetic.m
		src/MPSNDArrayQuantization.m
		src/MPSNDArrayQuantizationInternal.h
		src/mps/ndarray-kernel.metal.inc
		src/mps/ndarray-indexed.metal.inc
		src/mps/ndarray-arithmetic.metal.inc
		src/mps/ndarray-product-blocked.metal.inc
		include/MetalPerformanceShaders/MPSNDArrayTypes.h
		include/MetalPerformanceShaders/MPSNDArrayKernel.h
		include/MetalPerformanceShaders/MPSNDArrayGradientState.h
		include/MetalPerformanceShaders/MPSNDArrayGather.h
		include/MetalPerformanceShaders/MPSNDArrayIdentity.h
		include/MetalPerformanceShaders/MPSNDArrayStridedSlice.h
		include/MetalPerformanceShaders/MPSNDArrayMatrixMultiplication.h
		include/MetalPerformanceShaders/MPSNDArrayQuantization.h
		include/MetalPerformanceShaders/MPSNDArrayQuantizedMatrixMultiplication.h
		src/MPSCommandBuffer.m
		src/MPSState.m
		src/MPSKeyedUnarchiver.m
		include/MetalPerformanceShaders/MPSKeyedUnarchiver.h
		include/MetalPerformanceShaders/MPSState.h
		src/MPSAccelerationStructure.m
		src/MPSRayIntersector.m
		src/MPSSVGF.m
		src/MPSTemporalAA.m
		src/MPSRayLayout.h
		src/MPSRayInternal.h
		src/MPSRayImageInternal.h
		src/MPSRayTextureInternal.h
		src/mps/ray-common.metal.inc
		src/mps/ray-build.metal.inc
		src/mps/ray-query.metal.inc
		src/mps/svgf.metal.inc
		src/mps/temporal-aa.metal.inc
		include/MetalPerformanceShaders/MPSAccelerationStructureGroup.h
		include/MetalPerformanceShaders/MPSAccelerationStructure.h
		include/MetalPerformanceShaders/MPSInstanceAccelerationStructure.h
		include/MetalPerformanceShaders/MPSPolygonAccelerationStructure.h
		include/MetalPerformanceShaders/MPSPolygonBuffer.h
		include/MetalPerformanceShaders/MPSQuadrilateralAccelerationStructure.h
		include/MetalPerformanceShaders/MPSRayIntersector.h
		include/MetalPerformanceShaders/MPSRayIntersectorTypes.h
		include/MetalPerformanceShaders/MPSSVGF.h
		include/MetalPerformanceShaders/MPSTemporalAA.h
		include/MetalPerformanceShaders/MPSTriangleAccelerationStructure.h
		src/MPSCPURayTracing.m

	DEPENDENCIES
		system
		objc
		Foundation
		CoreFoundation
		CoreGraphics
		Metal
)

target_include_directories(MetalPerformanceShaders PUBLIC
	include
)

target_include_directories(MetalPerformanceShaders PRIVATE
	private-include
)

#
# MetalFX
#

set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "1.0.0")

set(FRAMEWORK_VERSION "A")

generate_sdk_framework(MetalFX
	VERSION ${FRAMEWORK_VERSION}
	HEADER "include/MetalFX"
)

add_framework(MetalFX
	FAT
	CURRENT_VERSION
	VERSION ${FRAMEWORK_VERSION}

	SOURCES
		src/MetalFX/MetalFX.mm

	DEPENDENCIES
		system
		objc
		Foundation
		Metal
		cxx
)

target_include_directories(MetalFX PUBLIC
	include
)

target_include_directories(MetalFX PRIVATE
	private-include
)
