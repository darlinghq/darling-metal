// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#define MPS_CORE_TEST_SUPPORT_ONLY
#include "../mps-core/main.cpp"
#include "reference.h"

#include <chrono>
#include <cstring>

using GPUBuffer = std::shared_ptr<Buffer>;
using GPUCommand = std::shared_ptr<CommandBuffer>;

struct Harness {
    std::shared_ptr<Device> device;
    std::shared_ptr<CommandQueue> queue;
    std::string directory;
    std::map<std::string, std::shared_ptr<ComputePipelineState>> pipelines;
    unsigned dispatches = 0;

    GPUBuffer bytes(size_t size, const void* values = nullptr) {
        auto result = device->newBuffer(size, ResourceOptions::StorageModeShared);
        check(result != nullptr, "RNN test buffer allocation");
        if (values) std::memcpy(result->contents(), values, size);
        return result;
    }

    GPUBuffer floats(size_t count) { return bytes(count * sizeof(float)); }
    GPUBuffer upload(const Values& input) {
        std::vector<float> converted(input.begin(), input.end());
        return bytes(converted.size() * sizeof(float), converted.data());
    }

    template<class P>
    void run(const GPUCommand& command, const std::string& entry, const P& p, Size grid,
             std::initializer_list<GPUBuffer> buffers, std::shared_ptr<Texture> texture = {}, unsigned byteOffset = 0) {
        if (!grid.width || !grid.height || !grid.depth) return;
        if (grid.width > RNNDispatchWidth && grid.height == 1 && grid.depth == 1) {
            grid.height = (grid.width + RNNDispatchWidth - 1) / RNNDispatchWidth;
            grid.width = RNNDispatchWidth;
        }
        auto& pipeline = pipelines[entry];
        if (!pipeline) pipeline = load(device, directory, entry);
        auto encoder = command->computeCommandEncoder();
        encoder->setComputePipelineState(pipeline);
        encoder->setBytes(&p, sizeof(p), 0);
        unsigned index = 1;
        for (const auto& buffer : buffers) {
            encoder->setBuffer(buffer, index == 1 ? byteOffset : 0, index);
            ++index;
        }
        if (texture) encoder->setTexture(texture, 0);
        encoder->dispatchThreadgroups({(grid.width + 31) / 32, grid.height, grid.depth}, {32, 1, 1});
        encoder->endEncoding();
        ++dispatches;
    }
};

static void near(double got, double expected, double relative, double absolute, const char* message) {
    if (!(std::abs(got - expected) <= absolute + relative * std::abs(expected))) {
        throw std::runtime_error(std::string(message) + " got " + std::to_string(got) +
            ", expected " + std::to_string(expected));
    }
}

static double maxGradientError = 0;
static unsigned gradientChecks = 0;

static void checkGradient(double got, double expected, const char* message) {
    ++gradientChecks;
    if (expected != 0) maxGradientError = std::max(maxGradientError, std::abs((got - expected) / expected));
    near(got, expected, 1e-3, expected == 0 ? 1e-8 : 0, message);
}

static void compare(const GPUBuffer& buffer, const Values& values, const char* message, unsigned offset = 0) {
    auto actual = static_cast<const float*>(buffer->contents()) + offset;
    for (unsigned i = 0; i < values.size(); ++i) near(actual[i], values[i], 4e-5, 2e-6, message);
}

struct GPUModel {
    const Model& model;
    GPUBuffer config, weights;

    GPUModel(Harness& h, const Model& m) : model(m), config(h.bytes(sizeof(m.config), &m.config)), weights(h.upload(m.weights)) {}

    GPUBuffer forward(Harness& h, const GPUCommand& command, RNNStep p, GPUBuffer input, GPUBuffer previous) const {
        unsigned plane = p.sites * model.config.output;
        auto tape = h.floats(plane * RNNTapePlanes);
        h.run(command, "rnnForward", p, {plane, 1, 1}, {config, weights, input, previous ? previous : tape, tape});
        if (model.config.cell != RNNSingleGate) {
            h.run(command, "rnnFinish", p, {p.active * model.config.output, 1, 1},
                {config, weights, input, previous ? previous : tape, tape});
        }
        return tape;
    }
};

struct Matrix {
    static constexpr float guard = -17;
    unsigned rows, cols, stride, offset, width;
    GPUBuffer storage;

    Matrix(Harness& h, unsigned rows, unsigned cols, bool half)
        : rows(rows), cols(cols), stride(cols + 3), offset(stride + 1), width(half ? 2 : 4),
          storage(h.bytes((offset + (rows + 1) * stride) * width)) {
        for (unsigned i = 0; i < offset + (rows + 1) * stride; ++i) set(i, guard);
    }
    double get(unsigned at) const {
        if (width == 2) return static_cast<const _Float16*>(storage->contents())[at];
        return static_cast<const float*>(storage->contents())[at];
    }
    void set(unsigned at, double v) {
        if (width == 2) static_cast<_Float16*>(storage->contents())[at] = _Float16(v);
        else static_cast<float*>(storage->contents())[at] = float(v);
    }
    void setValues(const Values& v) {
        for (unsigned row = 0; row < rows; ++row)
            for (unsigned col = 0; col < cols; ++col) set(offset + row * stride + col, v[row * cols + col]);
    }
    void transfer(Harness& h, const GPUCommand& command, const GPUBuffer& packed, unsigned mode, unsigned active) const {
        RNNMatrixTransfer p{active, cols, stride * width, width == 2 ? 0x10000010u : 0x10000020u, 0, cols, mode};
        h.run(command, "rnnMatrixTransfer", p, {active * cols, 1, 1}, {storage, packed}, {}, offset * width);
    }
    void verify(const Values& expected, unsigned active, const char* name, bool gradients = false) const {
        for (unsigned i = 0; i < offset + (rows + 1) * stride; ++i) {
            unsigned row = (i - offset) / stride, col = (i - offset) % stride;
            if (i < offset || row >= active || col >= cols) check(get(i) == guard, "RNN matrix padding changed");
            else near(get(i), expected[row * cols + col], gradients ? 0.001 : 0.00005,
                width == 2 ? 0.0005 : 2e-6, name);
        }
    }
};

struct Case {
    Geometry geometry;
    std::vector<unsigned> active;
    Sequence inputs, incoming;

    Case(const Model& m, unsigned length, unsigned batch, bool half, bool variable)
        : geometry{1, 1, batch}, active(length, batch), inputs(length), incoming(length) {
        for (unsigned t = 0; t < length; ++t) {
            if (variable && t) active[t] = std::max(1u, batch - std::min(t, batch - 1u));
            inputs[t].resize(batch * m.config.input);
            incoming[t].resize(batch * m.config.output);
            for (unsigned i = 0; i < inputs[t].size(); ++i) {
                double value = float(0.2 + ((19 * i + t * 11) % 32) / 105.0);
                inputs[t][i] = half ? float(_Float16(value)) : value;
            }
            for (unsigned i = 0; i < incoming[t].size(); ++i) {
                double value = float(0.3 + ((13 * i + t * 7) % 29) / 70.0);
                incoming[t][i] = half ? float(_Float16(value)) : value;
            }
        }
    }
};

struct Evaluation {
    std::vector<GPUBuffer> tapes, inputs;
    std::vector<Matrix> outputs;
};

static Evaluation forward(Harness& h, const GPUCommand& command, const GPUModel& gpu, const Case& test,
                          bool half, GPUBuffer initial = {}, const std::vector<GPUBuffer>* layerInputs = nullptr) {
    Evaluation result;
    auto previous = initial;
    const auto& c = gpu.model.config;
    for (unsigned t = 0; t < test.inputs.size(); ++t) {
        unsigned rows = test.geometry.images;
        GPUBuffer packed;
        if (layerInputs) packed = (*layerInputs)[t];
        else {
            Matrix input(h, rows, c.input, half);
            input.setValues(test.inputs[t]);
            packed = h.floats(rows * c.input);
            input.transfer(h, command, packed, RNNLoadMatrix, test.active[t]);
        }
        RNNStep p{1, 1, rows, test.active[t], previous ? rows : 0, 0, 0};
        auto tape = gpu.forward(h, command, p, packed, previous);
        result.inputs.push_back(packed);
        result.tapes.push_back(tape);
        result.outputs.emplace_back(h, rows, c.output, half);
        result.outputs.back().transfer(h, command, tape, RNNStoreMatrix, test.active[t]);
        previous = tape;
    }
    return result;
}

struct Gradients {
    GPUBuffer weights, initial;
    std::vector<Matrix> inputs;
};

static Gradients backward(Harness& h, const GPUCommand& command, const GPUModel& gpu, const Case& test,
                          const Evaluation& evaluation, bool half, GPUBuffer initial = {}, bool reuseInput = false,
                          const std::vector<Matrix>* layerGradients = nullptr) {
    const auto& c = gpu.model.config;
    unsigned rows = test.geometry.images, plane = rows * c.output;
    Gradients result;
    result.weights = h.floats(c.count);
    auto delta = h.floats(plane * 5), dy = h.floats(plane), dx = h.floats(rows * c.input);
    auto x = h.floats(rows * c.input);
    GPUBuffer carry;
    for (unsigned i = unsigned(test.inputs.size()); i > 0; --i) {
        unsigned t = i - 1;
        if (layerGradients) (*layerGradients)[t].transfer(h, command, dy, RNNLoadMatrix, test.active[t]);
        else {
            Matrix incoming(h, rows, c.output, half);
            incoming.setValues(test.incoming[t]);
            incoming.transfer(h, command, dy, RNNLoadMatrix, test.active[t]);
        }
        const auto& tape = evaluation.tapes[t];
        auto old = t ? evaluation.tapes[t - 1] : initial;
        RNNStep p{1, 1, rows, test.active[t], old ? rows : 0, 0, carry ? 1u : 0u};
        auto toPrevious = h.floats(plane * 2);
        auto fromNext = carry ? carry : toPrevious;
        h.run(command, "rnnBackStart", p, {p.active * c.output, 1, 1}, {gpu.config, gpu.weights, tape, dy, fromNext, delta});
        if (c.cell != RNNSingleGate) {
            h.run(command, "rnnBackGates", p, {p.active * c.output, 1, 1},
                {gpu.config, gpu.weights, tape, old ? old : tape, dy, fromNext, delta});
        }
        h.run(command, "rnnBackPropagate", p, {std::max(plane, p.active * c.input), 1, 1},
            {gpu.config, gpu.weights, tape, dy, fromNext, delta, toPrevious, dx});
        result.inputs.emplace_back(h, rows, c.input, half);
        result.inputs.back().transfer(h, command, dx, RNNStoreMatrix, p.active);
        p.carry = carry ? 1u : 0u;
        if (!reuseInput) {
            Matrix source(h, rows, c.input, half);
            source.setValues(test.inputs[t]);
            source.transfer(h, command, x, RNNLoadMatrix, p.active);
        }
        h.run(command, "rnnBackWeights", p, {c.count, 1, 1},
            {gpu.config, reuseInput ? evaluation.inputs[t] : x, old ? old : tape, tape, delta, result.weights});
        carry = toPrevious;
    }
    std::reverse(result.inputs.begin(), result.inputs.end());
    result.initial = carry;
    return result;
}

static double objective(const Model& model, const Case& test, const RecurrentValue& initial) {
    auto state = reference(model, test.inputs, test.geometry, test.active, false, initial);
    double loss = 0;
    for (unsigned t = 0; t < test.inputs.size(); ++t) {
        loss += std::inner_product(state[t].hidden.begin(), state[t].hidden.begin() + test.active[t] * model.config.output,
            test.incoming[t].begin(), 0.0);
    }
    return loss;
}

template<class Function>
static double finiteDifference(double& value, const Function& function) {
    constexpr double step = 1e-5;
    double initial = value;
    value = initial + step;
    double plus = function();
    value = initial - step;
    double minus = function();
    value = initial;
    return (plus - minus) / (2 * step);
}

static void checkTraining(Harness& h, Model model, unsigned length, unsigned rows, bool half, bool variable) {
    Case test(model, length, rows, half, variable);
    const auto& c = model.config;
    RecurrentValue initial{Values(rows * c.output, 0.071f), Values(rows * c.output, 0.139f)};
    Values packed = initial.hidden;
    packed.insert(packed.end(), initial.cell.begin(), initial.cell.end());
    auto previous = h.upload(packed);
    GPUModel gpu(h, model);
    auto command = h.queue->commandBuffer();
    auto result = forward(h, command, gpu, test, half, previous);
    auto training = backward(h, command, gpu, test, result, half, previous);
    complete(command);

    auto expected = reference(model, test.inputs, test.geometry, test.active, false, initial);
    for (unsigned t = 0; t < length; ++t) {
        result.outputs[t].verify(expected[t].hidden, test.active[t], "matrix sequence output");
        compare(result.tapes[t], expected[t].hidden, "full-batch recurrent state");
        if (c.cell == RNNLSTM) compare(result.tapes[t], expected[t].cell, "LSTM memory state", rows * c.output);
    }
    auto loss = [&] { return objective(model, test, initial); };
    auto actual = static_cast<const float*>(training.weights->contents());
    for (unsigned i = 0; i < model.weights.size(); ++i) {
        checkGradient(actual[i], finiteDifference(model.weights[i], loss), "weight gradient finite difference");
    }
    for (unsigned t = 0; t < length; ++t) {
        Values dx(test.inputs[t].size());
        for (unsigned i = 0; i < test.active[t] * c.input; ++i) dx[i] = finiteDifference(test.inputs[t][i], loss);
        training.inputs[t].verify(dx, test.active[t], "input gradient finite difference", true);
    }
    const auto* derivatives = static_cast<const float*>(training.initial->contents());
    for (unsigned i = 0; i < initial.hidden.size(); ++i) {
        near(derivatives[i], finiteDifference(initial.hidden[i], loss), 1e-3, 1e-8, "initial hidden gradient");
        if (c.cell == RNNLSTM) near(derivatives[initial.hidden.size() + i],
            finiteDifference(initial.cell[i], loss), 1e-3, 1e-8, "initial cell gradient");
    }
}

static std::vector<GPUBuffer> chain(Harness& h, const GPUCommand& command, const GPUModel& gpu,
                                    const std::vector<GPUBuffer>& inputs, Geometry g,
                                    const std::vector<unsigned>& active, bool reverse) {
    std::vector<GPUBuffer> output(inputs.size());
    GPUBuffer previous;
    for (unsigned i = 0; i < inputs.size(); ++i) {
        unsigned t = reverse ? unsigned(inputs.size()) - i - 1 : i;
        RNNStep p{g.width, g.height, g.sites(), active[t], previous ? g.sites() : 0, 0, 0};
        previous = gpu.forward(h, command, p, inputs[t], previous);
        output[t] = previous;
    }
    return output;
}

static Sequence hidden(const std::vector<RecurrentValue>& reference) {
    Sequence result;
    for (const auto& step : reference) result.push_back(step.hidden);
    return result;
}

static void checkStack(Harness& h, bool half, unsigned length, unsigned batch) {
    Model first(RNNGRU, 3, 5, half, false, true), second(RNNLSTM, 5, 5, half, true, false, 1, true);
    GPUModel gpuFirst(h, first), gpuSecond(h, second);
    Case test(first, length, batch, half, true);
    auto command = h.queue->commandBuffer();
    std::vector<GPUBuffer> packed;
    for (const auto& input : test.inputs) packed.push_back(h.upload(input));
    auto forward = chain(h, command, gpuSecond, chain(h, command, gpuFirst, packed, test.geometry, test.active, false),
        test.geometry, test.active, false);
    auto backward = chain(h, command, gpuSecond, chain(h, command, gpuFirst, packed, test.geometry, test.active, true),
        test.geometry, test.active, true);
    auto f = hidden(reference(second, hidden(reference(first, test.inputs, test.geometry, test.active)), test.geometry, test.active));
    auto b = hidden(reference(second, hidden(reference(first, test.inputs, test.geometry, test.active, true)), test.geometry, test.active, true));
    std::vector<GPUBuffer> added, concatenated;
    for (unsigned t = 0; t < test.inputs.size(); ++t) {
        unsigned count = test.active[t];
        added.push_back(h.floats(count * 5));
        concatenated.push_back(h.floats(count * 10));
        h.run(command, "rnnCombine", RNNCombine{count, 5, 5, 1}, {count * 5, 1, 1},
            {forward[t], backward[t], added.back()});
        h.run(command, "rnnCombine", RNNCombine{count, 5, 5, 2}, {count * 10, 1, 1},
            {forward[t], backward[t], concatenated.back()});
    }
    complete(command);
    for (unsigned t = 0; t < test.inputs.size(); ++t) {
        unsigned count = test.active[t];
        f[t].resize(count * 5);
        b[t].resize(count * 5);
        compare(forward[t], f[t], "forward stack");
        compare(backward[t], b[t], "backward stack");
        Values sum(count * 5), joined;
        for (unsigned row = 0; row < count; ++row) {
            for (unsigned i = row * 5; i < (row + 1) * 5; ++i) sum[i] = f[t][i] + b[t][i];
            joined.insert(joined.end(), f[t].begin() + row * 5, f[t].begin() + (row + 1) * 5);
            joined.insert(joined.end(), b[t].begin() + row * 5, b[t].begin() + (row + 1) * 5);
        }
        compare(added[t], sum, "bidirectional sum");
        compare(concatenated[t], joined, "bidirectional concatenation");
    }
}

static void checkStackTraining(Harness& h, bool half) {
    Model lower(RNNGRU, 2, 3, half), upper(RNNLSTM, 3, 2, half, true);
    GPUModel first(h, lower), second(h, upper);
    Case source(lower, 5, 3, half, true), target(upper, 5, 3, half, true);
    auto command = h.queue->commandBuffer();
    auto firstForward = forward(h, command, first, source, half);
    auto secondForward = forward(h, command, second, target, false, {}, &firstForward.tapes);
    auto secondBackward = backward(h, command, second, target, secondForward, false, {}, true);
    auto firstBackward = backward(h, command, first, source, firstForward, false, {}, true, &secondBackward.inputs);
    complete(command);

    auto loss = [&] {
        target.inputs = hidden(reference(lower, source.inputs, source.geometry, source.active));
        return objective(upper, target, {});
    };
    for (auto item : {std::make_pair(&lower, firstBackward.weights), std::make_pair(&upper, secondBackward.weights)}) {
        auto actual = static_cast<const float*>(item.second->contents());
        for (unsigned i = 0; i < item.first->weights.size(); ++i) {
            checkGradient(actual[i], finiteDifference(item.first->weights[i], loss), "stacked weight gradient");
        }
    }
}

static void checkTransfers(Harness& h, bool half) {
    Matrix matrix(h, 2, 3, half);
    Values values{0.25, 0.5, 1.25, -0.5, -0.25, -1.25};
    auto packed = h.upload(values);
    auto command = h.queue->commandBuffer();
    matrix.transfer(h, command, packed, RNNZeroMatrix, 1);
    matrix.transfer(h, command, packed, RNNAddMatrix, 1);
    matrix.transfer(h, command, packed, RNNAddMatrix, 1);
    complete(command);
    for (double& value : values) value *= 2.0;
    matrix.verify(values, 1, "zero and accumulate weight gradients");
}

struct Image {
    Geometry geometry;
    unsigned channels, slices, components;
    bool half;
    std::shared_ptr<Texture> texture;

    Image(Harness& h, Geometry g, unsigned channels, bool half)
        : geometry(g), channels(channels), slices((channels + 3) / 4), components(channels < 3 ? channels : 4), half(half) {
        const PixelFormat formats[2][4] = {
            {PixelFormat::R32Float, PixelFormat::RG32Float, PixelFormat::Invalid, PixelFormat::RGBA32Float},
            {PixelFormat::R16Float, PixelFormat::RG16Float, PixelFormat::Invalid, PixelFormat::RGBA16Float},
        };
        auto descriptor = TextureDescriptor::texture2DDescriptor(formats[half][components - 1], g.width, g.height, false);
        descriptor.textureType = TextureType::e2DArray;
        descriptor.arrayLength = g.images * slices;
        descriptor.usage = TextureUsage::ShaderRead | TextureUsage::ShaderWrite;
        texture = h.device->newTexture(descriptor);
        check(texture != nullptr, "RNN image texture");
    }

    template<class T>
    void transfer(Values& v, bool upload) const {
        auto [width, height, images] = geometry;
        auto region = Region::make2D(0, 0, width, height);
        unsigned size = width * height, rowBytes = width * components * sizeof(T);
        std::vector<T> texels(size * components);
        for (unsigned batch = 0; batch < images; ++batch) {
            for (unsigned slice = 0; slice < slices; ++slice) {
                unsigned layer = batch * slices + slice;
                if (!upload) texture->getBytes(region, 0, layer, texels.data(), rowBytes, rowBytes * height);
                for (unsigned i = 0; i < size; ++i) {
                    for (unsigned lane = 0; lane < components; ++lane) {
                        unsigned channel = 4 * slice + lane;
                        T& texel = texels[i * components + lane];
                        if (channel < channels) {
                            double& value = v[(batch * size + i) * channels + channel];
                            if (upload) texel = T(value);
                            else value = double(texel);
                        } else if (upload) texel = T(0);
                    }
                }
                if (upload) texture->replaceRegion(region, 0, layer, texels.data(), rowBytes, rowBytes * height);
            }
        }
    }

    void transfer(Values& values, bool upload) const {
        if (half) transfer<_Float16>(values, upload);
        else transfer<float>(values, upload);
    }
};

static void checkImages(Harness& h, unsigned channels, bool half, unsigned cell) {
    const Geometry g{5, 3, 2};
    Model model(cell, channels, channels, true, false, false, 3);
    GPUModel gpu(h, model);
    Image source(h, g, channels, half), output(h, g, channels, half);
    Values input(g.sites() * channels), shifted(input.size()), destination(input.size(), Matrix::guard);
    for (unsigned i = 0; i < input.size(); ++i) {
        float value = float(0.01 * ((i * 11) % 31));
        input[i] = half ? float(_Float16(value)) : value;
    }
    for (unsigned n = 0; n < g.images; ++n) {
        for (unsigned y = 0; y < g.height; ++y) {
            for (unsigned x = 0; x + 1 < g.width; ++x) {
                unsigned site = (n * g.height + y) * g.width + x;
                std::copy_n(input.begin() + (site + 1) * channels, channels, shifted.begin() + site * channels);
            }
        }
    }
    source.transfer(input, true);
    output.transfer(destination, true);
    RNNImageTransfer p{};
    p.width = g.width; p.height = g.height; p.images = g.images; p.channels = channels;
    p.source = {g.width, g.height, channels, 0, 0, 0, source.slices, 0, 1, 0, 1, 1, 1, 1, 1, 1};
    p.destination = {1, 1, 1, 3, 2, 1, channels, 0, 0, output.slices, half, channels};
    auto command = h.queue->commandBuffer();
    auto packed = h.floats(input.size());
    h.run(command, "rnnImageLoad", p, {g.width, g.height, g.images * channels}, {packed}, source.texture);
    auto tapes = chain(h, command, gpu, {packed, packed}, g, {g.sites(), g.sites()}, false);
    h.run(command, "rnnImageStore", p, {3, 2, output.slices}, {tapes.back()}, output.texture);
    complete(command);
    compare(packed, shifted, "image packing with source offset");
    auto expected = reference(model, {shifted, shifted}, g, {g.sites(), g.sites()});
    compare(tapes[1], expected[1].hidden, "image recurrent convolution");
    if (cell == RNNLSTM) compare(tapes[1], expected[1].cell, "image peephole convolution", g.sites() * channels);
    output.transfer(destination, false);
    for (unsigned n = 0; n < g.images; ++n) {
        for (unsigned y = 0; y < g.height; ++y) {
            for (unsigned x = 0; x < g.width; ++x) {
                for (unsigned c = 0; c < channels; ++c) {
                    unsigned i = ((n * g.height + y) * g.width + x) * channels + c;
                    bool clipped = n == 1 && y >= 1 && x >= 1 && x < 4;
                    near(destination[i], clipped ? expected[1].hidden[i] : Matrix::guard,
                        clipped ? (half ? 0.00055 : 0.00005) : 0, clipped ? 2e-6 : 0, "RNN image clip");
                }
            }
        }
    }
}

static void timing(Harness& h) {
    constexpr unsigned steps = 64, batch = 32, features = 256;
    Model model(RNNLSTM, features, features);
    for (double& weight : model.weights) weight *= 0.04;
    Case test(model, steps, batch, false, false);
    GPUModel gpu(h, model);
    auto time = [&](const char* description, bool train) {
        unsigned before = h.dispatches;
        auto begin = std::chrono::steady_clock::now();
        auto command = h.queue->commandBuffer();
        auto output = forward(h, command, gpu, test, false);
        unsigned forwardPasses = h.dispatches - before;
        Gradients gradients;
        if (train) gradients = backward(h, command, gpu, test, output, false);
        complete(command);
        auto elapsed = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - begin).count();
        std::cout << description << ": " << elapsed << " ms, " << forwardPasses / steps << " forward dispatches/step";
        if (train) std::cout << ", " << (h.dispatches - before - forwardPasses) / steps << " backward dispatches/step";
        std::cout << '\n';
        check(output.outputs.back().get(output.outputs.back().offset) > 0, "LSTM timing output");
    };
    time("LSTM inference", false);
    time("LSTM training", true);
}

int main(int argc, char** argv) {
    if (argc < 2 || argc > 3) return 2;
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        auto device = Indium::createSystemDefaultDevice();
        check(device != nullptr, "no Vulkan device");
        DeviceEvents events(device);
        Harness harness{device, device->newCommandQueue(), argv[1], {}};
        for (bool half : {false, true}) {
            for (unsigned length : {1u, 2u, 5u}) {
                for (unsigned batch : {1u, 3u}) {
                    checkTraining(harness, Model(RNNSingleGate, 2, 5, half), length, batch, half, batch > 1);
                    checkTraining(harness, Model(RNNGRU, 2, 5, half), length, batch, half, batch > 1);
                    checkTraining(harness, Model(RNNGRU, 3, 3, half, false, true, 1, true, true),
                        length, batch, half, batch > 1);
                    checkTraining(harness, Model(RNNLSTM, 2, 5, half), length, batch, half, batch > 1);
                    checkTraining(harness, Model(RNNLSTM, 3, 3, half, true), length, batch, half, batch > 1);
                    checkStack(harness, half, length, batch);
                }
            }
            Model classic(RNNGRU, 3, 3, half);
            classic.config.pnorm = 1.0f;
            classic.config.weights[10].offset = UINT32_MAX;
            Case test(classic, 2, 3, half, false);
            GPUModel gpuClassic(harness, classic);
            auto command = harness.queue->commandBuffer();
            auto result = forward(harness, command, gpuClassic, test, half);
            complete(command);
            auto expected = reference(classic, test.inputs, test.geometry, test.active);
            compare(result.tapes[1], expected[1].hidden, "classic GRU without input-gate weights");
            checkStackTraining(harness, half);
            checkTransfers(harness, half);
            for (unsigned channels : {1u, 2u, 3u, 4u, 5u}) {
                for (unsigned cell : {RNNSingleGate, RNNGRU, RNNLSTM}) checkImages(harness, channels, half, cell);
            }
        }
        std::cout << "PASS RNN matrix sequences, bidirectional stacks, image convolutions and finite differences\n";
        std::cout << gradientChecks << " weight finite differences, maximum relative error " << maxGradientError << '\n';
        if (argc == 3 && std::string(argv[2]) == "--timing") timing(harness);
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
