// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include <indium/indium.hpp>
#include <MetalPerformanceShaders/MPSKernelTypes.h>
#include "../../src/MPSNDArrayBufferLayout.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <stdexcept>
#include <thread>
#include <vector>

using namespace Indium;

static void check(bool passed, const char* message) {
    if (!passed) {
        throw std::runtime_error(message);
    }
}

class DeviceEvents {
public:
    explicit DeviceEvents(std::shared_ptr<Device> device) : device(device), thread([this] {
        while (running) {
            this->device->pollEvents(UINT64_MAX);
        }
    }) {}
    ~DeviceEvents() {
        running = false;
        device->wakeupEventLoop();
        thread.join();
    }
private:
    std::shared_ptr<Device> device;
    std::atomic<bool> running{true};
    std::thread thread;
};

static std::shared_ptr<ComputePipelineState> load(const std::shared_ptr<Device>& device,
                                                    const std::string& directory, const std::string& name,
                                                    const FunctionConstantValues* values = nullptr) {
    std::ifstream binary(directory + "/" + name + ".spv", std::ios::binary);
    std::ifstream bindings(directory + "/" + name + ".bindings");
    std::vector<char> spirv{std::istreambuf_iterator<char>(binary), std::istreambuf_iterator<char>()};
    check(!spirv.empty() && bindings.good(), "shader fixtures are missing");
    LibraryReflection reflection;
    auto& function = reflection.functions[name];
    function.functionType = FunctionType::Kernel;
    uint32_t offset, size, nullMask, srgbMask;
    check(bool(bindings >> offset >> size >> nullMask >> srgbMask), "texture flags are missing");
    if (size) {
        function.textureFlags = FunctionReflection::TextureFlags{offset, size, nullMask, srgbMask};
    }
    const std::map<std::string, TextureAccessType> accessModes{
        {"Read", TextureAccessType::Fetch}, {"Write", TextureAccessType::Write},
        {"ReadWrite", TextureAccessType::ReadWrite}, {"Sample", TextureAccessType::Sample},
        {"Fetch", TextureAccessType::Fetch},
    };
    std::string kind;
    while (bindings >> kind) {
        if (kind == "Constant") {
            FunctionConstantInfo constant;
            constant.type = FunctionConstantType::UInt;
            check(bool(bindings >> constant.name >> constant.index >> constant.specializationID >>
                       constant.definedSpecializationID), "invalid shader function constant");
            function.functionConstants.push_back(constant);
            continue;
        }
        BindingDescriptor binding;
        std::string access;
        check(bool(bindings >> binding.index >> binding.internalIndex >> access), "invalid shader binding");
        binding.type = kind == "Texture" ? BindingType::Texture : BindingType::Buffer;
        binding.textureAccessType = accessModes.at(access);
        function.bindings.push_back(binding);
    }
    std::string error;
    auto library = device->newLibrary(spirv.data(), spirv.size(), reflection, &error);
    if (!library) {
        throw std::runtime_error(name + " could not load: " + error);
    }
    auto kernel = values ? library->newFunction(name, *values, &error) : library->newFunction(name);
    if (!kernel) {
        throw std::runtime_error(name + " could not create function: " + error);
    }
    auto pipeline = device->newComputePipelineState(kernel);
    if (!pipeline) {
        throw std::runtime_error(name + " could not create pipeline: " + error);
    }
    return pipeline;
}

static void complete(const std::shared_ptr<CommandBuffer>& buffer) {
    buffer->commit();
    buffer->waitUntilCompleted();
}

#ifndef MPS_CORE_TEST_SUPPORT_ONLY
static void testKernelTypes(const std::shared_ptr<Device>& device, const std::string& directory) {
    constexpr uint32_t maxNumerator = UINT16_MAX;
    check(MPSMakeFunctionConstant(MPSImageType2d_array, MPSImageTypeArray2d) == 129, "default packed texture types");
    check(MPSMakeFunctionConstant(MPSImageType2d_noAlpha, MPSImageType2d_array_noAlpha,
                                 MPSImageTypeArray2d_noAlpha, MPSImageTypeArray2d_array_noAlpha,
                                 MPSImageType_mask) == 0x3f1c6144, "packed texture type slots");
    for (uint32_t divisor = 1; divisor <= UINT16_MAX; ++divisor) {
        auto parameters = MPSFindIntegerDivisionParams(uint16_t(divisor));
        auto divide = [parameters](uint32_t value) {
            return (value * parameters.recip + parameters.addend) >> parameters.shift;
        };
        check(parameters.divisor == divisor, "division parameter divisor");
        // The approximation is monotonic. The endpoints establish each quotient interval.
        for (uint32_t first = 0; first <= maxNumerator; first += divisor) {
            uint32_t last = std::min(first + divisor - 1, maxNumerator);
            check(divide(first) == first / divisor && divide(last) == last / divisor,
                  "division parameter quotient interval");
        }
    }

    auto pipeline = load(device, directory, "kernelTypesProbe");
    constexpr uint32_t count = 19, divisor = 5;
    MPSCustomKernelInfo info{};
    info.clipSize[0] = count;
    info.idiv = MPSFindIntegerDivisionParams(divisor);
    auto result = device->newBuffer((count + 1) * 4 * sizeof(float), ResourceOptions::StorageModeShared);
    auto* values = static_cast<float*>(result->contents());
    std::fill_n(values, (count + 1) * 4, -41.0f);
    auto command = device->newCommandQueue()->commandBuffer();
    auto encoder = command->computeCommandEncoder();
    encoder->setComputePipelineState(pipeline);
    encoder->setBytes(&info, sizeof(info), 0);
    encoder->setBuffer(result, 0, 1);
    encoder->dispatchThreadgroups({5, 1, 1}, {4, 1, 1});
    encoder->endEncoding();
    complete(command);
    for (uint32_t index = 0; index < count; ++index) {
        check(values[4 * index] == float(index % divisor) && values[4 * index + 1] == float(index / divisor) &&
              values[4 * index + 2] == -2.0f && values[4 * index + 3] == 0.125f,
              "shader custom-kernel coordinates and BF16 round trip");
    }
    check(values[4 * count] == -41.0f, "custom-kernel probe bounds");
    std::cout << "PASS custom-kernel packing, division and shader helpers\n";
}

static void testFunctionIndices(const std::shared_ptr<Device>& device, const std::string& directory) {
    constexpr std::array<uint32_t, 13> expected{2, 129, 11, 42, 16, 20, 1, 3, 5, 7, 9, 13, 17};
    FunctionConstantValues values;
    for (size_t slot = 0; slot < expected.size(); ++slot) {
        values.setValue(127 - slot, FunctionConstantType::UInt, expected[slot]);
    }
    auto pipeline = load(device, directory, "functionIndicesProbe", &values);
    auto result = device->newBuffer(sizeof(expected), ResourceOptions::StorageModeShared);
    auto command = device->newCommandQueue()->commandBuffer();
    auto encoder = command->computeCommandEncoder();
    encoder->setComputePipelineState(pipeline);
    encoder->setBuffer(result, 0, 0);
    encoder->dispatchThreadgroups({1, 1, 1}, {1, 1, 1});
    encoder->endEncoding();
    complete(command);
    check(std::equal(expected.begin(), expected.end(), static_cast<uint32_t*>(result->contents())),
          "user kernel specialization at each documented index");
    std::cout << "PASS user kernel function constants 127 through 115\n";
}

static void testMatrix(const std::shared_ptr<Device>& device, const std::string& directory) {
    auto product = load(device, directory, "darling_mps_matrix_multiply");
    auto predicate = load(device, directory, "mps_predicate_dispatch");
    auto queue = device->newCommandQueue();
    constexpr uint32_t rows = 3, columns = 5, interior = 7, leftStride = 5, rightStride = 8, outStride = 8;
    constexpr uint32_t inputOffset = 4, outputOffset = 8;
    constexpr float alpha = 2, beta = 0.5;
    auto left = device->newBuffer((inputOffset + interior * leftStride) * sizeof(float), ResourceOptions::StorageModeShared);
    auto right = device->newBuffer((inputOffset + interior * rightStride) * sizeof(float), ResourceOptions::StorageModeShared);
    auto result = device->newBuffer((outputOffset + rows * outStride) * sizeof(float), ResourceOptions::StorageModeShared);
    auto condition = device->newBuffer(8, ResourceOptions::StorageModeShared);
    auto indirect = device->newBuffer(12, ResourceOptions::StorageModePrivate);
    for (uint32_t k = 0; k < interior; ++k) {
        for (uint32_t row = 0; row < rows; ++row) {
            static_cast<float*>(left->contents())[inputOffset + k * leftStride + row] = float(k + row);
        }
        for (uint32_t column = 0; column < columns; ++column) {
            static_cast<float*>(right->contents())[inputOffset + k * rightStride + column] = float(k + 2 * column);
        }
    }
    for (uint32_t enabled : {0, 1}) {
        auto* output = static_cast<float*>(result->contents());
        std::fill_n(output, outputOffset + rows * outStride, -37.0f);
        static_cast<uint32_t*>(condition->contents())[1] = enabled;
        auto command = queue->commandBuffer();
        auto gate = command->computeCommandEncoder();
        const uint32_t groups[] = {2, 2, 1};
        gate->setComputePipelineState(predicate);
        gate->setBuffer(condition, sizeof(uint32_t), 0);
        gate->setBuffer(indirect, 0, 1);
        gate->setBytes(groups, sizeof(groups), 2);
        gate->dispatchThreadgroups({1, 1, 1}, {1, 1, 1});
        gate->endEncoding();
        auto encoder = command->computeCommandEncoder();
        encoder->setComputePipelineState(product);
        encoder->setBuffer(left, inputOffset * sizeof(float), 0);
        encoder->setBuffer(right, inputOffset * sizeof(float), 1);
        encoder->setBuffer(result, outputOffset * sizeof(float), 2);
        const uint32_t integers[] = {rows, columns, interior, leftStride, rightStride, outStride, 1, 0};
        for (size_t parameter = 0; parameter < std::size(integers); ++parameter) {
            encoder->setBytes(&integers[parameter], sizeof(uint32_t), parameter + 3);
        }
        encoder->setBytes(&alpha, sizeof(alpha), 11);
        encoder->setBytes(&beta, sizeof(beta), 12);
        encoder->dispatchThreadgroups(indirect, 0, {3, 2, 1});
        encoder->endEncoding();
        complete(command);
        for (uint32_t index = 0; index < outputOffset + rows * outStride; ++index) {
            float expected = -37.0f;
            if (enabled && index >= outputOffset) {
                uint32_t row = (index - outputOffset) / outStride;
                uint32_t column = (index - outputOffset) % outStride;
                if (column < columns) {
                    float dot = 0;
                    for (uint32_t k = 0; k < interior; ++k) {
                        dot += float(k + row) * float(k + 2 * column);
                    }
                    expected = alpha * dot + beta * expected;
                }
            }
            check(output[index] == expected, "matrix multiplication or GPU predicate changed the wrong value");
        }
    }
    std::cout << "PASS matrix multiplication and GPU predicate\n";
}

struct Layout {
    uint32_t rank;
    int32_t offset;
    uint32_t lengths[16];
    int32_t bitStrides[16];
};

struct Transfer {
    Layout source, destination;
    uint32_t sourceType, destinationType, count, serial;
};

static void testBuffer(const std::shared_ptr<Device>& device, const std::string& directory) {
    auto pipeline = load(device, directory, "mps_ndarray_transfer");
    auto source = device->newBuffer(256, ResourceOptions::StorageModeShared);
    auto destination = device->newBuffer(256, ResourceOptions::StorageModeShared);
    auto* input = static_cast<float*>(source->contents());
    auto* output = static_cast<_Float16*>(destination->contents());
    for (int i = 0; i < 64; ++i) {
        input[i] = float(i - 34) / 8;
    }
    std::fill_n(output, 128, _Float16(-42.0f));
    Transfer parameters{{2, 32 * 5, {5, 3}, {-32, 32 * 8}}, {2, 16 * 3, {5, 3}, {16 * 4, 16}},
                         0x10000020, 0x10000010, 15, 0};
    auto roundTrip = device->newBuffer(256, ResourceOptions::StorageModeShared);
    auto* roundTripValues = static_cast<float*>(roundTrip->contents());
    std::fill_n(roundTripValues, 64, -31.0f);
    const unsigned long lengths[] = {5, 3};
    const long rowBytes = 18;
    unsigned long bitStrides[2];
    check(MPSNDArrayBufferBitStrides(2, lengths, 16, &rowBytes, bitStrides), "NDArray row byte conversion");
    Transfer exportRows = parameters;
    exportRows.destination.bitStrides[0] = int32_t(bitStrides[0]);
    exportRows.destination.bitStrides[1] = int32_t(bitStrides[1]);
    auto importSource = device->newBuffer(256, ResourceOptions::StorageModeShared);
    auto* importValues = static_cast<_Float16*>(importSource->contents());
    std::array<_Float16, 128> rows;
    rows.fill(_Float16(-42.0f));
    for (int y = 0; y < 3; ++y) {
        for (int x = 0; x < 5; ++x) {
            rows[3 + y * (rowBytes / sizeof(_Float16)) + x] = _Float16(input[5 - x + y * 8]);
        }
    }
    std::copy(rows.begin(), rows.end(), importValues);
    Transfer importRows{exportRows.destination, {2, 0, {5, 3}, {32, 32 * 5}}, 0x10000010, 0x10000020, 15, 0};
    auto rowCommand = device->newCommandQueue()->commandBuffer();
    auto rowEncoder = rowCommand->computeCommandEncoder();
    rowEncoder->setComputePipelineState(pipeline);
    rowEncoder->setBuffer(source, 0, 0);
    rowEncoder->setBuffer(destination, 0, 1);
    rowEncoder->setBytes(&exportRows, sizeof(exportRows), 2);
    rowEncoder->dispatchThreadgroups({4, 1, 1}, {4, 1, 1});
    rowEncoder->endEncoding();
    auto importEncoder = rowCommand->computeCommandEncoder();
    importEncoder->setComputePipelineState(pipeline);
    importEncoder->setBuffer(importSource, 0, 0);
    importEncoder->setBuffer(roundTrip, 0, 1);
    importEncoder->setBytes(&importRows, sizeof(importRows), 2);
    importEncoder->dispatchThreadgroups({4, 1, 1}, {4, 1, 1});
    importEncoder->endEncoding();
    complete(rowCommand);
    check(std::equal(rows.begin(), rows.end(), output), "NDArray export byte strides and untouched padding");
    for (int y = 0; y < 3; ++y) {
        for (int x = 0; x < 5; ++x) {
            const float expected = input[5 - x + y * 8];
            check(roundTripValues[y * 5 + x] == float(_Float16(expected)), "NDArray import byte strides");
        }
    }
    std::fill_n(output, 128, _Float16(-42.0f));
    auto command = device->newCommandQueue()->commandBuffer();
    auto encoder = command->computeCommandEncoder();
    encoder->setComputePipelineState(pipeline);
    encoder->setBuffer(source, 0, 0);
    encoder->setBuffer(destination, 0, 1);
    encoder->setBytes(&parameters, sizeof(parameters), 2);
    encoder->dispatchThreadgroups({4, 1, 1}, {4, 1, 1});
    encoder->endEncoding();
    complete(command);
    std::array<_Float16, 128> reference;
    reference.fill(_Float16(-42.0f));
    for (int y = 0; y < 3; ++y) {
        for (int x = 0; x < 5; ++x) {
            reference[3 + x * 4 + y] = _Float16(input[5 - x + y * 8]);
        }
    }
    check(std::equal(reference.begin(), reference.end(), output), "strided Float32 to Float16 NDArray export");
    std::cout << "PASS strided NDArray buffer transfer\n";
}

struct ImageTransfer {
    Layout array;
    uint32_t type, channels, width, height, image, originX, originY, firstChannel, firstSlice, slices, roundToHalf, paddingFrom;
};

template<typename Pixel>
static void checkImages(const std::shared_ptr<Device>& device, const std::shared_ptr<ComputePipelineState>& upload,
                        const std::shared_ptr<ComputePipelineState>& download, bool array, PixelFormat format,
                        uint32_t components, uint32_t channels, uint32_t firstChannel, bool padded = false) {
    constexpr uint32_t width = 5, height = 3, textureWidth = 7, textureHeight = 5;
    constexpr uint32_t originX = 1, originY = 1;
    const uint32_t slices = (channels + firstChannel + 3) / 4;
    const uint32_t firstSlice = array ? 1 : 0;
    const uint32_t textureSlices = firstSlice + slices + (array ? 1 : 0);
    auto descriptor = TextureDescriptor::texture2DDescriptor(format, textureWidth, textureHeight, false);
    descriptor.textureType = array ? TextureType::e2DArray : TextureType::e2D;
    descriptor.arrayLength = textureSlices;
    descriptor.usage = TextureUsage::ShaderRead | TextureUsage::ShaderWrite;
    descriptor.resourceOptions = ResourceOptions::StorageModeShared;
    auto texture = device->newTexture(descriptor);
    check(texture != nullptr, "NDArray test texture allocation");
    const auto full = Region::make2D(0, 0, textureWidth, textureHeight);
    const size_t rowBytes = textureWidth * components * sizeof(Pixel);
    std::vector<Pixel> texels(textureWidth * textureHeight * components, Pixel(-17.0f));
    for (uint32_t slice = 0; slice < textureSlices; ++slice) {
        texture->replaceRegion(full, 0, slice, texels.data(), rowBytes, rowBytes * textureHeight);
    }

    const uint32_t planeSize = width * height * channels;
    auto source = device->newBuffer((2 * planeSize + 4) * sizeof(float), ResourceOptions::StorageModeShared);
    auto destination = device->newBuffer((2 * planeSize + 4) * sizeof(float), ResourceOptions::StorageModeShared);
    auto* input = static_cast<float*>(source->contents());
    auto* output = static_cast<float*>(destination->contents());
    for (uint32_t i = 0; i < 2 * planeSize + 4; ++i) {
        input[i] = float(i) / 37.0f;
        output[i] = -71.0f;
    }
    ImageTransfer parameters{{4, 64, {channels, width, height, 2},
                              {32, int32_t(32 * channels), int32_t(32 * width * channels), int32_t(32 * planeSize)}},
                             0x10000020, channels, width, height, 1, originX, originY, firstChannel, firstSlice, slices, uint32_t(sizeof(Pixel) == 2),
                             padded ? firstChannel + channels : 0};
    auto queue = device->newCommandQueue();
    auto dispatch = [&](const std::shared_ptr<ComputePipelineState>& pipeline, const std::shared_ptr<Buffer>& buffer) {
        auto command = queue->commandBuffer();
        auto encoder = command->computeCommandEncoder();
        encoder->setComputePipelineState(pipeline);
        encoder->setBuffer(buffer, 0, 0);
        encoder->setBytes(&parameters, sizeof(parameters), 1);
        encoder->setTexture(texture, 0);
        encoder->dispatchThreadgroups({2, 2, slices}, {3, 2, 1});
        encoder->endEncoding();
        complete(command);
    };
    dispatch(upload, source);
    for (uint32_t slice = 0; slice < textureSlices; ++slice) {
        texture->getBytes(full, 0, slice, texels.data(), rowBytes, rowBytes * textureHeight);
        for (uint32_t y = 0; y < textureHeight; ++y) {
            for (uint32_t x = 0; x < textureWidth; ++x) {
                for (uint32_t lane = 0; lane < components; ++lane) {
                    int channel = int(slice * 4 + lane) - int(firstSlice * 4 + firstChannel);
                    Pixel expected = Pixel(-17.0f);
                    const bool inRegion = x >= originX && x < originX + width && y >= originY && y < originY + height;
                    if (inRegion && channel >= 0 && uint32_t(channel) < channels) {
                        uint32_t pixel = (y - originY) * width + x - originX;
                        expected = Pixel(input[2 + planeSize + pixel * channels + uint32_t(channel)]);
                    } else if (inRegion && padded && slice == firstSlice + slices - 1 && channel >= int(channels)) {
                        expected = Pixel(0);
                    }
                    Pixel actual = texels[(y * textureWidth + x) * components + lane];
                    if (actual != expected) {
                        std::cerr << "format " << unsigned(format) << ", slice " << slice << ", pixel " << x << ',' << y
                                  << ", lane " << lane << ", expected " << float(expected) << ", read " << float(actual) << '\n';
                        throw std::runtime_error("NDArray image export changed the wrong texel");
                    }
                }
            }
        }
    }
    dispatch(download, destination);
    for (uint32_t i = 0; i < 2 * planeSize + 4; ++i) {
        float expected = i >= 2 + planeSize && i < 2 + 2 * planeSize ? float(Pixel(input[i])) : -71.0f;
        if (output[i] != expected) {
            std::cerr << "channels " << channels << ", texture type " << (array ? "array" : "2D")
                      << ", index " << i << ", expected " << expected << ", read " << output[i] << '\n';
            throw std::runtime_error("NDArray image import changed the wrong buffer value");
        }
    }
}

static void testImages(const std::shared_ptr<Device>& device, const std::string& directory) {
    using PF = PixelFormat;
    auto up2d = load(device, directory, "mps_ndarray_to_2d");
    auto down2d = load(device, directory, "mps_ndarray_from_2d");
    auto upArray = load(device, directory, "mps_ndarray_to_array");
    auto downArray = load(device, directory, "mps_ndarray_from_array");
    checkImages<float>(device, up2d, down2d, false, PF::R32Float, 1, 1, 0);
    checkImages<_Float16>(device, up2d, down2d, false, PF::RG16Float, 2, 2, 0);
    checkImages<float>(device, up2d, down2d, false, PF::RGBA32Float, 4, 3, 0);
    checkImages<float>(device, up2d, down2d, false, PF::RGBA32Float, 4, 3, 0, true);
    checkImages<_Float16>(device, up2d, down2d, false, PF::RGBA16Float, 4, 4, 0);
    checkImages<float>(device, upArray, downArray, true, PF::RG32Float, 2, 2, 0);
    checkImages<float>(device, upArray, downArray, true, PF::RGBA32Float, 4, 7, 1);
    checkImages<_Float16>(device, upArray, downArray, true, PF::RGBA16Float, 4, 5, 2);
    checkImages<_Float16>(device, upArray, downArray, true, PF::RGBA16Float, 4, 5, 0, true);
    std::cout << "PASS NDArray image transfers and preserved pixels\n";
}

int main(int argc, char** argv) {
    if (argc != 2) {
        return 2;
    }
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        auto device = Indium::createSystemDefaultDevice();
        check(device != nullptr, "no Vulkan device");
        DeviceEvents events(device);
        testKernelTypes(device, argv[1]);
        testFunctionIndices(device, argv[1]);
        testMatrix(device, argv[1]);
        testBuffer(device, argv[1]);
        testImages(device, argv[1]);
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
#endif
