// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include <indium/indium.hpp>
#include "../../src/MPSNDArrayKernelLayout.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <thread>
#include <vector>

using namespace Indium;

static constexpr uint32_t f32 = 0x10000020, f16 = 0x10000010, i32 = 0x20000020, i4 = 0x20000004;
static_assert(sizeof(MPSNDArrayKernelLayout) == 272);
static_assert(sizeof(MPSNDArrayKernelPass) == 2632);

static void check(bool passed, const char* message) {
    if (!passed) {
        throw std::runtime_error(message);
    }
}

class Fixture {
public:
    Fixture(const std::shared_ptr<Device>& device, const std::string& directory)
        : device(device), indexed(load(directory, "mps_ndarray_indexed")),
          arithmetic(load(directory, "mps_ndarray_arithmetic")), dense(load(directory, "mps_ndarray_product_dense")),
          quantized(load(directory, "mps_ndarray_product_quantized")), bucketBuilder(load(directory, "mps_ndarray_gather_buckets")),
          broadcast(load(directory, "mps_ndarray_broadcast_add")), queue(device->newCommandQueue()),
          events([this] {
              while (running) {
                  this->device->pollEvents(UINT64_MAX);
              }
          }) {}
    ~Fixture() {
        running = false;
        device->wakeupEventLoop();
        events.join();
    }

    std::shared_ptr<Device> device;
    std::shared_ptr<Buffer> buffer(size_t size) const {
        return device->newBuffer(size, ResourceOptions{});
    }

    double run(MPSNDArrayKernelPass pass, std::array<std::shared_ptr<Buffer>, 9> buffers, bool math = false,
             uint32_t predicateValue = 1, bool broadcastAddition = false, bool warmup = false) const {
        auto command = queue->commandBuffer();
        auto encoder = command->computeCommandEncoder();
        auto predicate = buffer(8);
        static_cast<uint32_t*>(predicate->contents())[1] = predicateValue;
        size_t slots = broadcastAddition ? 2 : (math ? 8 : 3);
        bool overlaps = std::find(buffers.begin(), buffers.begin() + slots, buffers[8]) != buffers.begin() + slots;
        MPSNDArrayPlanKernel(&pass, overlaps);
        auto pipeline = broadcastAddition ? broadcast : (math ? arithmetic : indexed);
        if (broadcastAddition) {
            uint32_t columns = pass.layout[8].lengths[0];
            pass.rowBlocks = (columns + 3) / 4;
            pass.workCount = pass.layout[8].lengths[1] * pass.rowBlocks;
        }
        if (pass.product == MPSNDArrayProductDense) pipeline = dense;
        if (pass.product == MPSNDArrayProductQuantized) pipeline = quantized;
        auto output = buffers[8];
        if (overlaps) {
            buffers[8] = buffer(output->length());
        }
        std::shared_ptr<Buffer> buckets;
        if (!math && pass.operation == MPSNDArrayKernelGatherGradient) {
            buckets = buffer((size_t(pass.layout[8].lengths[pass.axis]) + pass.layout[1].lengths[0]) * sizeof(uint32_t));
            encoder->setComputePipelineState(bucketBuilder);
            encoder->setBuffer(buffers[1], 0, 1);
            encoder->setBytes(&pass, sizeof(pass), 9);
            encoder->setBuffer(predicate, sizeof(uint32_t), 10);
            encoder->setBuffer(buckets, 0, 11);
            encoder->dispatchThreadgroups(Size{1, 1, 1}, Size{1, 1, 1});
            encoder->memoryBarrier(BarrierScope::Buffers);
        }
        dispatch(encoder, pipeline, buffers, pass, predicate, buckets, slots, warmup);
        if (overlaps) {
            encoder->memoryBarrier(BarrierScope::Buffers);
            MPSNDArrayKernelPass copy{};
            copy.count = pass.count;
            copy.serial = pass.serial;
            copy.predicate = pass.predicate;
            copy.layout[0] = copy.layout[8] = pass.layout[8];
            copy.type[0] = copy.type[8] = pass.type[8];
            MPSNDArrayPlanKernel(&copy, false);
            std::array<std::shared_ptr<Buffer>, 9> copyBuffers{};
            copyBuffers[0] = buffers[8];
            copyBuffers[8] = output;
            dispatch(encoder, indexed, copyBuffers, copy, predicate, nullptr, 3, warmup);
        }
        encoder->endEncoding();
        const auto start = std::chrono::steady_clock::now();
        command->commit();
        command->waitUntilCompleted();
        return std::chrono::duration<double>(std::chrono::steady_clock::now() - start).count();
    }

private:
    static void dispatch(const std::shared_ptr<ComputeCommandEncoder>& encoder,
                         const std::shared_ptr<ComputePipelineState>& pipeline,
                         const std::array<std::shared_ptr<Buffer>, 9>& buffers, const MPSNDArrayKernelPass& pass,
                         const std::shared_ptr<Buffer>& predicate, const std::shared_ptr<Buffer>& buckets, size_t slots, bool warmup) {
        encoder->setComputePipelineState(pipeline);
        for (size_t s = 0; s < slots; ++s) {
            encoder->setBuffer(buffers[s] ? buffers[s] : buffers[8], 0, s);
        }
        encoder->setBuffer(buffers[8], 0, 8);
        encoder->setBytes(&pass, sizeof(pass), 9);
        encoder->setBuffer(predicate, sizeof(uint32_t), 10);
        if (slots == 3) {
            encoder->setBuffer(buckets ? buckets : buffers[8], 0, 11);
        }
        size_t side = MPSNDArrayKernelGridSide;
        size_t work = warmup ? 1u : pass.workCount;
        size_t width = std::min(work, side);
        size_t rows = (work + side - 1) / side;
        size_t groupWidth = pipeline->threadExecutionWidth();
        encoder->dispatchThreadgroups(Size{(width + groupWidth - 1) / groupWidth,
            std::min(rows, side), (rows + side - 1) / side}, Size{groupWidth, 1, 1});
    }

    std::shared_ptr<ComputePipelineState> load(const std::string& directory, const std::string& name) const {
        std::ifstream binary(directory + "/" + name + ".spv", std::ios::binary);
        std::ifstream bindings(directory + "/" + name + ".bindings");
        std::vector<char> spirv{std::istreambuf_iterator<char>(binary), std::istreambuf_iterator<char>()};
        check(!spirv.empty() && bindings.good(), "missing compiled shader");
        LibraryReflection reflection;
        auto& function = reflection.functions[name];
        function.functionType = FunctionType::Kernel;
        BindingDescriptor binding;
        binding.type = BindingType::Buffer;
        while (bindings >> binding.index >> binding.internalIndex) {
            function.bindings.push_back(binding);
        }
        std::string error;
        auto library = device->newLibrary(spirv.data(), spirv.size(), reflection, &error);
        if (!library) {
            throw std::runtime_error(error);
        }
        auto kernel = library->newFunction(name);
        check(bool(kernel), "cannot make the compute function");
        auto pipeline = device->newComputePipelineState(kernel);
        check(bool(pipeline), "cannot make the compute pipeline");
        return pipeline;
    }

    std::shared_ptr<ComputePipelineState> indexed, arithmetic, dense, quantized, bucketBuilder, broadcast;
    std::shared_ptr<CommandQueue> queue;
    std::atomic<bool> running{true};
    std::thread events;
};

struct Tensor {
    MPSNDArrayKernelLayout layout{};
    uint32_t type;
    size_t count = 1;
    std::shared_ptr<Buffer> buffer;

    Tensor(const Fixture& fixture, uint32_t type, std::initializer_list<uint32_t> lengths,
           int offset = 0, std::initializer_list<int> strides = {}) : type(type) {
        layout.rank = lengths.size();
        layout.offset = offset;
        int stride = type & 65535;
        int finalBit = offset + stride;
        auto originalStride = strides.begin();
        size_t dimension = 0;
        for (uint32_t length : lengths) {
            layout.lengths[dimension] = length;
            layout.strides[dimension] = strides.size() ? *originalStride++ : stride;
            finalBit += (length - 1) * layout.strides[dimension++];
            stride *= length;
            count *= length;
        }
        buffer = fixture.buffer((finalBit + 7) / 8 + 4);
        std::memset(buffer->contents(), 0xcc, buffer->length());
    }

    uint64_t offset(size_t i) const {
        uint64_t address = layout.offset;
        for (uint32_t d = 0; d < layout.rank; ++d) {
            address += (i % layout.lengths[d]) * layout.strides[d];
            i /= layout.lengths[d];
        }
        return address;
    }

    template<class T> void put(size_t i, T value) {
        std::memcpy(static_cast<uint8_t*>(buffer->contents()) + offset(i) / 8, &value, sizeof(value));
    }

    template<class T> T get(size_t i) const {
        T value;
        std::memcpy(&value, static_cast<const uint8_t*>(buffer->contents()) + offset(i) / 8, sizeof(value));
        return value;
    }

    void putNibble(size_t i, uint8_t value) {
        int bit = offset(i);
        auto& byte = static_cast<uint8_t*>(buffer->contents())[bit / 8];
        byte = (byte & ~(15u << (bit % 8))) | (value << (bit % 8));
    }
};

struct Pass {
    MPSNDArrayKernelPass settings{};
    std::array<std::shared_ptr<Buffer>, 9> buffers;
    void bind(size_t slot, const Tensor& tensor) {
        settings.layout[slot] = tensor.layout;
        settings.type[slot] = tensor.type;
        buffers[slot] = tensor.buffer;
        if (slot == 8) {
            settings.count = tensor.count;
            settings.serial = (tensor.type & 65535u) < 8u;
        }
    }
};

static void identity(const Fixture& fixture) {
    Tensor source(fixture, f32, {3, 5}, 64, {160, 32});
    Tensor destination(fixture, f16, {5, 3}, 48, {16, 128});
    Pass copy;
    copy.bind(0, source);
    copy.bind(8, destination);
    for (size_t i = 0; i < source.count; ++i) {
        source.put(i, float(i) - 7.25f);
    }
    copy.settings.predicate = 1;
    fixture.run(copy.settings, copy.buffers, false, 0);
    check(destination.get<uint16_t>(0) == 0xcccc, "zero predicate changed the destination");
    fixture.run(copy.settings, copy.buffers);
    for (size_t i = 0; i < source.count; ++i) {
        check(float(destination.get<_Float16>(i)) == float(i) - 7.25f, "identity of a transposed view");
    }
    const auto* bytes = static_cast<const uint8_t*>(destination.buffer->contents());
    check(bytes[5] == 0xcc && bytes[16] == 0xcc, "identity overwrote view padding");

    Tensor packed(fixture, 4, {7}, 4);
    Tensor packedCopy(fixture, 4, {7}, 4);
    for (size_t i = 0; i < 7; ++i) {
        packed.putNibble(i, i);
    }
    copy.bind(0, packed);
    copy.bind(8, packedCopy);
    fixture.run(copy.settings, copy.buffers);
    check(std::memcmp(packed.buffer->contents(), packedCopy.buffer->contents(), 4) == 0, "packed identity");
    check((static_cast<uint8_t*>(packedCopy.buffer->contents())[0] & 15u) == 12u, "packed leading lane changed");

    Tensor longArray(fixture, 32, {32771});
    Tensor longCopy(fixture, 32, {32771});
    longArray.put(32770, uint32_t(0xfcdedcba));
    copy.bind(0, longArray);
    copy.bind(8, longCopy);
    fixture.run(copy.settings, copy.buffers);
    check(longCopy.get<uint32_t>(32770) == 0xfcdedcba, "identity past the first dispatch row");

    Tensor scalar(fixture, 64, {});
    Tensor scalarCopy(fixture, 64, {});
    scalar.put(0, uint64_t(0xe182665443210123));
    copy.bind(0, scalar);
    copy.bind(8, scalarCopy);
    fixture.run(copy.settings, copy.buffers);
    check(scalarCopy.get<uint64_t>(0) == 0xe182665443210123, "64-bit scalar identity");

    uint64_t byteOffset = (uint64_t(1) << 28) + 32;
    scalar.buffer = fixture.buffer(byteOffset + sizeof(uint64_t));
    scalar.layout.offset = byteOffset * 8;
    scalar.put(0, uint64_t(0x1020304050607080));
    copy.bind(0, scalar);
    fixture.run(copy.settings, copy.buffers);
    check(scalarCopy.get<uint64_t>(0) == 0x1020304050607080, "identity at a bit offset above INT32_MAX");
}

static void gather(const Fixture& fixture) {
    Tensor data(fixture, f32, {3, 4, 2}, 32, {32, 128, 512});
    Tensor indices(fixture, i32, {5}, 32, {64});
    Tensor result(fixture, f32, {3, 5, 2}, 64, {32, 128, 640});
    const int positions[] = {2, 0, 2, -1, 4};
    for (size_t i = 0; i < data.count; ++i) {
        data.put(i, float(i + 11));
    }
    for (size_t i = 0; i < indices.count; ++i) {
        indices.put(i, positions[i]);
    }
    Pass pass;
    pass.settings.operation = MPSNDArrayKernelGather;
    pass.settings.axis = 1;
    pass.bind(0, data);
    pass.bind(1, indices);
    pass.bind(8, result);
    fixture.run(pass.settings, pass.buffers);
    Tensor gradient(fixture, f16, {3, 5, 2}, 16, {16, 64, 320});
    Tensor back(fixture, f32, {3, 4, 2});
    std::array<float, 24> expected{};
    for (int batch = 0; batch < 2; ++batch) {
        for (int index = 0; index < 5; ++index) {
            for (int x = 0; x < 3; ++x) {
                int item = (batch * 5 + index) * 3 + x;
                int position = positions[index];
                int source = (batch * 4 + position) * 3 + x;
                bool valid = position >= 0 && position < 4;
                check(result.get<float>(item) == (valid ? source + 11.0f : 0.0f), "strided gather or invalid index");
                gradient.put(item, _Float16(item + 1));
                if (valid) {
                    expected[source] += item + 1;
                }
            }
        }
    }
    pass.settings.operation = MPSNDArrayKernelGatherGradient;
    pass.bind(2, gradient);
    pass.bind(8, back);
    fixture.run(pass.settings, pass.buffers);
    for (size_t i = 0; i < back.count; ++i) {
        check(back.get<float>(i) == expected[i], "repeated-index gather derivative");
    }
}

static void slice(const Fixture& fixture) {
    Tensor data(fixture, 8, {5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3});
    Tensor result(fixture, 8, {4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2});
    for (size_t i = 0; i < data.count; ++i) {
        data.put(i, uint8_t(100 + i));
    }
    Pass pass;
    std::fill_n(pass.settings.step, 16, 1);
    pass.settings.step[0] = -2;
    pass.settings.step[15] = 2;
    pass.settings.operation = MPSNDArrayKernelSlice;
    pass.bind(0, data);
    pass.bind(8, result);
    fixture.run(pass.settings, pass.buffers);
    Tensor gradient(fixture, 8, {4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2});
    Tensor back(fixture, 8, {5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 3});
    std::array<uint8_t, 15> expected{};
    for (int batch = 0; batch < 2; ++batch) {
        for (int x = 0; x < 4; ++x) {
            int item = batch * 4 + x;
            int source = batch * 10 + 4 - 2 * x;
            check(result.get<uint8_t>(item) == (x < 3 ? 100 + source : 0), "rank-16 reverse slice");
            gradient.put(item, uint8_t(item + 1));
            if (x < 3) {
                expected[source] = item + 1;
            }
        }
    }
    pass.settings.operation = MPSNDArrayKernelSliceGradient;
    pass.bind(2, gradient);
    pass.bind(8, back);
    fixture.run(pass.settings, pass.buffers);
    for (size_t i = 0; i < back.count; ++i) {
        check(back.get<uint8_t>(i) == expected[i], "rank-16 slice derivative");
    }
}

static void matrix(const Fixture& fixture) {
    constexpr int inner = 3, rows = 5, columns = 7, batches = 2, planes = 3;
    Tensor a(fixture, f16, {inner, rows, 1, planes}, 16, {128, 16, 512, 512});
    Tensor b(fixture, f32, {columns, inner, batches, 1}, 64, {32, 256, 768, 1536});
    Tensor c(fixture, f32, {columns, rows, 1, 1});
    Tensor out(fixture, f32, {columns, rows, batches, planes}, 128, {256, 32, 1792, 3584});
    auto left = [](int row, int k, int plane) { return row - 2 * k + plane; };
    auto right = [](int col, int k, int batch) { return col + k - 3 * batch; };
    for (int p = 0; p < planes; ++p) {
        for (int row = 0; row < rows; ++row) {
            for (int k = 0; k < inner; ++k) {
                a.put((p * rows + row) * inner + k, _Float16(left(row, k, p)));
            }
        }
    }
    for (int batch = 0; batch < batches; ++batch) {
        for (int k = 0; k < inner; ++k) {
            for (int col = 0; col < columns; ++col) {
                b.put((batch * inner + k) * columns + col, float(right(col, k, batch)));
            }
        }
    }
    for (size_t i = 0; i < c.count; ++i) {
        c.put(i, float(i + 1));
    }
    Pass pass;
    pass.settings.multiply = 1;
    pass.settings.alpha = 0.5f;
    pass.settings.beta = -2.0f;
    pass.settings.addend = 1;
    pass.bind(0, a);
    pass.bind(1, b);
    pass.bind(2, c);
    pass.bind(8, out);
    check(MPSNDArraySelectProduct(&pass.settings, false) == MPSNDArrayProductDense, "padded transposed batch selects dense product");
    fixture.run(pass.settings, pass.buffers, true);
    for (int plane = 0; plane < planes; ++plane) {
        for (int batch = 0; batch < batches; ++batch) {
            for (int row = 0; row < rows; ++row) {
                for (int col = 0; col < columns; ++col) {
                    int dot = 0;
                    for (int k = 0; k < inner; ++k) {
                        dot += left(row, k, plane) * right(col, k, batch);
                    }
                    int i = ((plane * batches + batch) * rows + row) * columns + col;
                    check(out.get<float>(i) == 0.5f * dot - 2.0f * (row * columns + col + 1),
                          "matrix dot product, batch broadcast or alpha/beta");
                }
            }
        }
    }
}

static void denseViews(const Fixture& fixture) {
    Tensor a(fixture, f32, {5, 4}, 32, {32, 224});
    Tensor b(fixture, f32, {8, 5}, 96, {32, 320});
    Tensor bTransposed(fixture, f32, {8, 5}, 32, {224, 32});
    Tensor out(fixture, f32, {8, 4}, 64, {32, 320});
    for (int row = 0; row < 4; ++row) {
        for (int k = 0; k < 5; ++k) {
            a.put(row * 5 + k, float(row + 2 * k));
        }
    }
    for (int k = 0; k < 5; ++k) {
        for (int col = 0; col < 8; ++col) {
            float value = float(k - col);
            b.put(k * 8 + col, value);
            bTransposed.put(k * 8 + col, value);
        }
    }
    for (const Tensor* right : {&b, &bTransposed}) {
        Pass pass;
        pass.settings.multiply = 1;
        pass.settings.alpha = 1;
        pass.bind(0, a);
        pass.bind(1, *right);
        pass.bind(8, out);
        check(MPSNDArraySelectProduct(&pass.settings, false) == MPSNDArrayProductDense, "Float32 row layout selects dense product");
        fixture.run(pass.settings, pass.buffers, true);
        for (int row = 0; row < 4; ++row) {
            for (int col = 0; col < 8; ++col) {
                float expected = 0;
                for (int k = 0; k < 5; ++k) {
                    expected += (row + 2 * k) * (k - col);
                }
                check(out.get<float>(row * 8 + col) == expected, "Float32 padded or transposed dense product");
            }
        }
        check(static_cast<const uint8_t*>(out.buffer->contents())[40] == 0xcc, "dense product preserves row padding");
    }
}

static void broadcastAddition(const Fixture& fixture) {
    Tensor a(fixture, f32, {7, 3}, 96, {64, 512});
    Tensor b(fixture, f32, {1, 3}, 32, {32, 128});
    Tensor out(fixture, f32, {7, 3}, 64, {32, 256});
    for (size_t row = 0; row < 3; ++row) {
        b.put(row, float(2 * row + 1));
        for (size_t col = 0; col < 7; ++col) {
            a.put(row * 7 + col, float(col));
        }
    }
    Pass pass;
    pass.bind(0, a);
    pass.bind(1, b);
    pass.bind(8, out);
    fixture.run(pass.settings, pass.buffers, false, 1, true);
    for (size_t row = 0; row < 3; ++row) {
        for (size_t col = 0; col < 7; ++col) {
            check(out.get<float>(row * 7 + col) == col + 2 * row + 1, "broadcast row and tail");
        }
    }
}

static void matrixFallback(const Fixture& fixture) {
    // Both matrix axes skip elements of the backing allocation.
    Tensor view(fixture, f32, {3, 3}, 96, {64, 288});
    Tensor b(fixture, f32, {3, 3}, 32, {32, 128});
    Tensor out(fixture, f32, {3, 3}, 64, {32, 160});
    for (int i = 0; i < 9; ++i) {
        view.put(i, float(i + 1));
        b.put(i, float(i - 3));
    }
    const auto verify = [](const Tensor& output) {
        for (int row = 0; row < 3; ++row) {
            for (int col = 0; col < 3; ++col) {
                float expected = 0;
                for (int k = 0; k < 3; ++k) expected += (3 * row + k + 1) * (3 * k + col - 3);
                check(output.get<float>(row * 3 + col) == expected, "fallback product");
            }
        }
    };
    Pass pass;
    pass.settings.multiply = 1;
    pass.settings.alpha = 1;
    pass.bind(0, view);
    pass.bind(1, b);
    pass.bind(8, out);
    check(MPSNDArraySelectProduct(&pass.settings, false) == MPSNDArrayProductGeneral, "stepped view selects general product");
    fixture.run(pass.settings, pass.buffers, true);
    verify(out);

    Tensor overlapping(fixture, f32, {3, 3}, 32, {32, 128});
    for (int i = 0; i < 9; ++i) overlapping.put(i, float(i + 1));
    pass.bind(0, overlapping);
    pass.bind(8, overlapping);
    check(MPSNDArraySelectProduct(&pass.settings, false) == MPSNDArrayProductDense, "nonoverlapping dense layout would be eligible");
    check(MPSNDArraySelectProduct(&pass.settings, true) == MPSNDArrayProductGeneral, "overlap selects the scratch path");
    fixture.run(pass.settings, pass.buffers, true);
    verify(overlapping);
}

static void orderedGradient(const Fixture& fixture) {
    Tensor data(fixture, f32, {2}), indices(fixture, i32, {5}), gradient(fixture, f32, {5});
    Tensor result(fixture, f32, {2});
    const float values[] = {1e20f, 1, -1e20f, 2, 64};
    for (int i = 0; i < 5; ++i) {
        indices.put(i, int32_t(i == 4 ? -1 : 0));
        gradient.put(i, values[i]);
    }
    Pass pass;
    pass.settings.operation = MPSNDArrayKernelGatherGradient;
    pass.bind(0, data);
    pass.bind(1, indices);
    pass.bind(2, gradient);
    pass.bind(8, result);
    fixture.run(pass.settings, pass.buffers);
    check(result.get<float>(0) == 2 && result.get<float>(1) == 0, "bucket preserves input addition order");
    pass.settings.predicate = 1;
    result.put(0, 94.0f);
    fixture.run(pass.settings, pass.buffers, false, 0);
    check(result.get<float>(0) == 94.0f, "predicated bucket gradient preserves destination");
}

static void quantization(const Fixture& fixture) {
    Tensor q(fixture, i4, {6, 3}, 4, {4, 32});
    Tensor scale(fixture, f16, {3, 1});
    Tensor zero(fixture, 8, {1});
    Tensor minimum(fixture, f32, {1, 3});
    Tensor out(fixture, f32, {6, 3}, 32, {32, 224});
    for (size_t i = 0; i < q.count; ++i) {
        q.putNibble(i, (i + 1) % 16);
    }
    for (int i = 0; i < 3; ++i) {
        scale.put(i, _Float16(i + 1));
        minimum.put(i, float(2 * i));
    }
    zero.put(0, uint8_t(1));
    Pass pass;
    pass.settings.scheme[0] = MPSNDArrayKernelAffine;
    pass.settings.flags[0] = MPSNDArrayKernelImplicitZeroPoint | MPSNDArrayKernelZeroPoint | MPSNDArrayKernelMinValue;
    pass.bind(0, q);
    pass.bind(2, scale);
    pass.bind(3, zero);
    pass.bind(4, minimum);
    pass.bind(8, out);
    fixture.run(pass.settings, pass.buffers, true);
    for (int row = 0; row < 3; ++row) {
        for (int x = 0; x < 6; ++x) {
            int i = row * 6 + x;
            float expected = ((i + 1) % 16 - 8 - 1) * (x / 2 + 1) + 2 * row;
            check(out.get<float>(i) == expected, "grouped affine Int4 dequantization");
        }
    }

    Tensor indices(fixture, 8, {5, 1, 2});
    // Group dimensions match the input's from dimension 0 up, skipping the vector axis.
    Tensor table(fixture, f16, {3, 256, 1, 2});
    Tensor vectorOut(fixture, f16, {5, 3, 2}, 16, {16, 96, 320});
    for (int group = 0; group < 2; ++group) {
        for (int x = 0; x < 5; ++x) {
            indices.put(x + 5 * group, uint8_t(3 + 17 * x + 7 * group));
        }
        for (int entry = 0; entry < 256; ++entry) {
            for (int c = 0; c < 3; ++c) {
                table.put((group * 256 + entry) * 3 + c, _Float16(entry + 256 * group + c));
            }
        }
    }
    Pass vector;
    vector.settings.scheme[0] = MPSNDArrayKernelVectorLUT;
    vector.settings.vectorAxis[0] = 1;
    vector.bind(0, indices);
    vector.bind(2, table);
    vector.bind(8, vectorOut);
    fixture.run(vector.settings, vector.buffers, true);
    for (int group = 0; group < 2; ++group) {
        for (int c = 0; c < 3; ++c) {
            for (int x = 0; x < 5; ++x) {
                int i = (group * 3 + c) * 5 + x;
                check(float(vectorOut.get<_Float16>(i)) == 3 + 17 * x + 263 * group + c, "vector lookup");
            }
        }
    }

    Tensor aq(fixture, 4, {3, 2}, 0, {4, 16});
    Tensor lut(fixture, f32, {16});
    Tensor bq(fixture, i4, {5, 3}, 0, {16, 4});
    Tensor bs(fixture, f32, {5, 1}, 32);
    Tensor product(fixture, f32, {5, 2});
    Tensor values(fixture, f32, {3, 2});
    for (int i = 0; i < 6; ++i) {
        aq.putNibble(i, 2 * i + 1);
    }
    for (int i = 0; i < 16; ++i) {
        lut.put(i, float(i - 6));
    }
    for (int col = 0; col < 5; ++col) {
        bs.put(col, float(col + 1));
        for (int k = 0; k < 3; ++k) {
            bq.putNibble(k * 5 + col, uint8_t((col - k) & 15));
        }
    }
    Pass scalar;
    scalar.settings.scheme[0] = MPSNDArrayKernelLUT;
    scalar.bind(0, aq);
    scalar.bind(2, lut);
    scalar.bind(8, values);
    fixture.run(scalar.settings, scalar.buffers, true);
    for (int i = 0; i < 6; ++i) {
        check(values.get<float>(i) == 2 * i - 5, "scalar lookup");
    }
    {
        Tensor codes(fixture, 8, {4, 4}), grouped(fixture, f32, {256, 2}), found(fixture, f32, {4, 4});
        for (int i = 0; i < 16; ++i) codes.put(i, uint8_t(i % 4));
        for (int i = 0; i < 512; ++i) grouped.put(i, float(i % 256 + 100 * (i / 256)));
        Pass groups;
        groups.settings.scheme[0] = MPSNDArrayKernelLUT;
        groups.bind(0, codes);
        groups.bind(2, grouped);
        groups.bind(8, found);
        fixture.run(groups.settings, groups.buffers, true);
        for (int i = 0; i < 16; ++i) check(found.get<float>(i) == i % 4 + 100 * (i % 4 / 2), "lookup groups");
    }
    scalar.settings.multiply = 1;
    scalar.settings.alpha = -1;
    scalar.settings.scheme[1] = MPSNDArrayKernelAffine;
    scalar.bind(1, bq);
    scalar.bind(5, bs);
    scalar.bind(8, product);
    fixture.run(scalar.settings, scalar.buffers, true);
    for (int row = 0; row < 2; ++row) {
        for (int col = 0; col < 5; ++col) {
            float dot = 0;
            for (int k = 0; k < 3; ++k) {
                dot += (2 * (row * 3 + k) - 5) * (col - k) * (col + 1);
            }
            check(product.get<float>(row * 5 + col) == -dot, "LUT/affine quantized product");
        }
    }

    Tensor leftScale(fixture, f32, {1});
    Tensor leftZero(fixture, 8, {1});
    Tensor leftMin(fixture, f32, {1});
    Tensor rightZero(fixture, 8, {1});
    Tensor rightMin(fixture, f32, {1});
    leftScale.put(0, 0.5f);
    leftZero.put(0, uint8_t(3));
    leftMin.put(0, 4.0f);
    rightZero.put(0, uint8_t(1));
    rightMin.put(0, -3.0f);
    Pass both;
    both.settings.multiply = 1;
    both.settings.alpha = 1.0f;
    both.settings.scheme[0] = both.settings.scheme[1] = MPSNDArrayKernelAffine;
    both.settings.flags[0] = both.settings.flags[1] = MPSNDArrayKernelZeroPoint | MPSNDArrayKernelMinValue;
    both.bind(0, aq);
    both.bind(1, bq);
    both.bind(2, leftScale);
    both.bind(3, leftZero);
    both.bind(4, leftMin);
    both.bind(5, bs);
    both.bind(6, rightZero);
    both.bind(7, rightMin);
    both.bind(8, product);
    fixture.run(both.settings, both.buffers, true);
    for (int row = 0; row < 2; ++row) {
        for (int col = 0; col < 5; ++col) {
            float dot = 0;
            for (int k = 0; k < 3; ++k) {
                float left = row * 3 + k + 3;
                float right = (col - k - 1) * (col + 1) - 3;
                dot += left * right;
            }
            check(product.get<float>(row * 5 + col) == dot, "eight-source affine product");
        }
    }

}

#include "benchmark.inc"

int main(int argc, char** argv) {
    if (argc != 2 && argc != 3) {
        return 2;
    }
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        auto device = Indium::createSystemDefaultDevice();
        check(bool(device), "no Vulkan device");
        Fixture fixture(device, argv[1]);
        if (argc == 3) {
            benchmark(fixture, argv[2]);
        } else {
            identity(fixture);
            std::cout << "PASS identity, reshape layouts and predicate\n";
            gather(fixture);
            orderedGradient(fixture);
            std::cout << "PASS gather and ordered gather gradient\n";
            slice(fixture);
            std::cout << "PASS strided slice and strided slice gradient\n";
            matrix(fixture);
            denseViews(fixture);
            matrixFallback(fixture);
            std::cout << "PASS blocked and fallback matrix multiplication\n";
            quantization(fixture);
            std::cout << "PASS affine, scalar and vector lookup, and quantized multiplication\n";
            broadcastAddition(fixture);
            std::cout << "PASS broadcast row walk\n";
        }
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
