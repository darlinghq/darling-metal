// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#define MPS_CORE_TEST_SUPPORT_ONLY
#include "../mps-core/main.cpp"
#include "MPSCNNLossTypes.h"
#include "MPSNNOptimizerTypes.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <numeric>
#include <stdexcept>
#include <thread>
#include <vector>

using namespace Indium;

static void require(bool condition, const char* message) {
    if (!condition)
        throw std::runtime_error(message);
}

static void near(double actual, double expected, double tolerance, const char* what) {
    if (!(std::abs(actual - expected) <= tolerance * std::max(1.0, std::abs(expected))))
        throw std::runtime_error(std::string(what) + ": got " + std::to_string(actual) + ", expected " + std::to_string(expected));
}

class Harness {
public:
    Harness(std::shared_ptr<Device> device, std::string path)
        : device(device), queue(device->newCommandQueue()), directory(std::move(path)) {}

    std::shared_ptr<Device> device;
    std::shared_ptr<CommandQueue> queue;

    template<class P>
    void dispatch(const std::string& entry, const P& p, Size grid,
        const std::vector<std::shared_ptr<Texture>>& textures,
        const std::vector<std::shared_ptr<Buffer>>& buffers = {}) {
        auto& pipeline = pipelines[entry];
        if (!pipeline)
            pipeline = load(device, directory, entry);
        auto cb = queue->commandBuffer();
        auto encoder = cb->computeCommandEncoder();
        encoder->setComputePipelineState(pipeline);
        encoder->setBytes(&p, sizeof(p), 0);
        for (size_t i = 0; i < textures.size(); ++i)
            encoder->setTexture(textures[i], i);
        for (size_t i = 0; i < buffers.size(); ++i)
            encoder->setBuffer(buffers[i], 0, i + 1);
        encoder->dispatchThreadgroups({(grid.width + 3) / 4, grid.height, grid.depth}, {4, 1, 1});
        encoder->endEncoding();
        complete(cb);
    }

    std::shared_ptr<Buffer> buffer(size_t bytes) {
        auto buffer = device->newBuffer(bytes, ResourceOptions::StorageModeShared);
        require(buffer && buffer->contents(), "could not allocate a shared buffer");
        return buffer;
    }

private:
    std::string directory;
    std::map<std::string, std::shared_ptr<ComputePipelineState>> pipelines;

};

static constexpr float sentinel = -19.0f;

struct Image {
    uint32_t width, height, channels, layers, slices;
    bool half;
    std::shared_ptr<Texture> texture;
    std::vector<double> data;

    Image(Harness& harness, uint32_t w, uint32_t h, uint32_t c, uint32_t count, bool half)
        : width(w), height(h), channels(c), layers(count), slices((c + 3) / 4), half(half),
          data(size_t(w) * h * c * count, sentinel) {
        TextureDescriptor descriptor{};
        descriptor.textureType = TextureType::e2DArray;
        descriptor.pixelFormat = half ? PixelFormat::RGBA16Float : PixelFormat::RGBA32Float;
        descriptor.width = w;
        descriptor.height = h;
        descriptor.depth = 1;
        descriptor.arrayLength = count * slices;
        descriptor.mipmapLevelCount = 1;
        descriptor.sampleCount = 1;
        descriptor.usage = TextureUsage::ShaderRead | TextureUsage::ShaderWrite;
        texture = harness.device->newTexture(descriptor);
        require(texture != nullptr, "could not allocate an image array");
    }

    template<class T>
    void transfer(bool upload) {
        std::vector<T> bytes(width * height * 4);
        size_t row = width * 4 * sizeof(T);
        Region region = Region::make2D(0, 0, width, height);
        for (uint32_t image = 0; image < layers; ++image) {
            for (uint32_t slice = 0; slice < slices; ++slice) {
                uint32_t layer = image * slices + slice;
                if (!upload)
                    texture->getBytes(region, 0, layer, bytes.data(), row, row * height);
                for (uint32_t pixel = 0; pixel < width * height; ++pixel) {
                    for (uint32_t lane = 0; lane < 4; ++lane) {
                        uint32_t channel = slice * 4 + lane;
                        size_t i = (image * width * height + pixel) * channels + channel;
                        if (upload)
                            bytes[pixel * 4 + lane] = channel < channels ? T(data[i]) : T(0);
                        else if (channel < channels)
                            data[i] = double(bytes[pixel * 4 + lane]);
                    }
                }
                if (upload)
                    texture->replaceRegion(region, 0, layer, bytes.data(), row, row * height);
            }
        }
    }

    void upload() {
        if (half) transfer<_Float16>(true);
        else transfer<float>(true);
    }

    void read() {
        if (half) transfer<_Float16>(false);
        else transfer<float>(false);
    }

    CNNImageInfo source() const { return {width, height, channels, 0, 0, 0, slices, 0, 0, 0, 1, 1, 1, 1, 1, 1}; }
    CNNOutputInfo destination() const { return {0, 0, 0, width, height, layers, channels, 0, 0, slices, half, channels}; }
};

static Size grid(CNNOutputInfo out) {
    return {out.width, out.height, out.count * ((out.channelStart % 4 + out.channels + 3) / 4)};
}

enum Loss { MAE, MSE, Softmax, Sigmoid, Categorical, Hinge, Huber, Cosine, Log, KL };
enum Reduction { Elements, Sum, Mean, Nonzero };

static double label(double target, unsigned loss, double smoothing, size_t classes) {
    if (loss == Softmax)
        return (1 - smoothing) * target + smoothing / classes;
    if (loss == Sigmoid)
        return target + (0.5 - target) * smoothing;
    return target;
}

static double pointLoss(unsigned loss, double prediction, double target, double delta, double epsilon, double logSum, size_t c) {
    const double residual = prediction - target;
    switch (loss) {
        case MAE: return std::abs(residual);
        case MSE: return std::pow(residual, 2);
        case Softmax: return target * (logSum - prediction);
        case Sigmoid: return std::log1p(std::exp(prediction)) - target * prediction;
        case Categorical: return -target * std::log(prediction);
        case Hinge: return std::max(0.0, 1 - (2 * target - 1) * prediction);
        case Huber: {
            double quadratic = std::min(delta, std::abs(residual));
            return quadratic * quadratic / 2 + delta * std::max(0.0, std::abs(residual) - delta);
        }
        case Cosine: return (c == 0 ? 1 : 0) - prediction * target;
        case Log: return -target * std::log(prediction + epsilon) - (1 - target) * std::log(1 + epsilon - prediction);
        default: return target * std::log(target / std::exp(prediction));
    }
}

static std::vector<double> losses(const CNNLossPass& p, const std::vector<double>& y,
    const std::vector<double>& t, const std::vector<double>& w) {
    std::vector<double> result(y.size());
    size_t channels = p.prediction.channels;
    for (size_t start = 0; start < y.size(); start += channels) {
        double denominator = 0;
        for (size_t c = 0; c < channels; ++c)
            denominator += std::exp(y[start + c]);
        for (size_t c = 0; c < channels; ++c) {
            size_t i = start + c;
            result[i] = p.weight * w[i] * pointLoss(p.type, y[i], label(t[i], p.type, p.smoothing, p.classes),
                p.delta, p.epsilon, std::log(denominator), c);
        }
    }
    return result;
}

static double reduced(const CNNLossPass& p, const std::vector<double>& values, const std::vector<double>& weights,
    size_t begin, size_t end) {
    size_t divisor = 1;
    if (p.reduction == Mean)
        divisor = (end - begin) / (p.type == Softmax ? p.prediction.channels : 1);
    else if (p.reduction == Nonzero)
        divisor = std::max<size_t>(1, std::count_if(weights.begin() + begin, weights.begin() + end,
            [](double weight) { return weight != 0; }));
    return std::accumulate(values.begin() + begin, values.begin() + end, 0.0) / divisor;
}

static void checkLoss(Harness& h, unsigned loss, unsigned reduction, uint32_t channels, bool half, bool across) {
    constexpr uint32_t width = 3, height = 2, arraySize = 2;
    Image y(h, width, height, channels, arraySize, half), target(h, width, height, channels, arraySize, half);
    Image weights(h, width, height, channels, arraySize, half);
    Image value(h, reduction ? 1 : width, reduction ? 1 : height, reduction ? 1 : channels, arraySize, half);
    Image gradient(h, width, height, channels, arraySize, half);
    for (size_t i = 0; i < y.data.size(); ++i) {
        bool probability = loss == Log || loss == Categorical;
        y.data[i] = probability ? (2 + (3 * i % 11)) / 16.0 : (int(5 * i % 19) - 9) / 8.0;
        target.data[i] = loss == Hinge ? i % 2 : (1 + (7 * i % 11)) / 16.0;
        weights.data[i] = i % 5 == 0 ? 0 : (2 + i % 7) / 8.0;
    }
    y.upload(); target.upload(); weights.upload(); value.upload(); gradient.upload();
    const auto partials = h.buffer(2 * sizeof(float));
    CNNLossPass p{};
    p.type = loss;
    p.reduction = reduction;
    p.mode = reduction ? 1 : 0;
    p.prediction = y.source();
    p.labels = target.source();
    p.weights = weights.source();
    p.incoming = value.source();
    p.dst = value.destination();
    p.images = arraySize;
    p.slots = across ? 1 : 0;
    p.weightPresent = 1;
    p.weight = 0.75f;
    p.smoothing = 0.125f;
    p.classes = channels;
    p.delta = 0.4375f;
    p.epsilon = 0.0001f;
    if (across)
        h.dispatch("nnLossPartial", p, {1, 1, 1}, {y.texture, target.texture, weights.texture}, {partials});
    h.dispatch("nnLoss", p, grid(p.dst), {y.texture, target.texture, weights.texture, target.texture, value.texture}, {partials});
    value.read();

    const size_t perImage = width * height * channels;
    auto reference = losses(p, y.data, target.data, weights.data);
    for (size_t i = 0; i < value.data.size(); ++i) {
        double expected = reduction == Elements ? reference[i] :
            across ? (i == 0 ? reduced(p, reference, weights.data, 0, reference.size()) : 0) :
            reduced(p, reference, weights.data, i * perImage, (i + 1) * perImage);
        near(value.data[i], expected, half ? 0.001 : 0.00002, "loss");
    }

    std::fill(value.data.begin(), value.data.end(), 1);
    value.upload();
    p.dst = gradient.destination();
    p.gradPresent = 1;
    for (unsigned mode : {2, 3}) {
        p.mode = mode;
        h.dispatch("nnLoss", p, grid(p.dst), {y.texture, target.texture, weights.texture, value.texture, gradient.texture}, {partials});
        gradient.read();
        auto& input = mode == 2 ? y.data : target.data;
        for (size_t i = 0; i < gradient.data.size(); ++i) {
            // MAE and hinge use a zero subgradient at the corner.
            if ((loss == MAE && y.data[i] == target.data[i]) ||
                (loss == Hinge && 1 + (1 - 2 * target.data[i]) * y.data[i] == 0)) {
                near(gradient.data[i], 0, 0, "loss subgradient");
                continue;
            }
            double saved = input[i], step = 1e-5;
            size_t begin = across ? 0 : (i / perImage) * perImage;
            size_t end = across ? y.data.size() : begin + perImage;
            input[i] = saved + step;
            double hi = reduced(p, losses(p, y.data, target.data, weights.data), weights.data, begin, end);
            input[i] = saved - step;
            double lo = reduced(p, losses(p, y.data, target.data, weights.data), weights.data, begin, end);
            input[i] = saved;
            near(gradient.data[i], (hi - lo) / (2 * step), half ? 0.002 : 0.0001, "finite difference");
        }
    }
}

static void checkInitialGradient(Harness& h, bool half) {
    Image image(h, 5, 3, 7, 2, half);
    image.upload();
    CNNOutputInfo out = image.destination();
    out.x = 1;
    out.y = 1;
    out.image = 1;
    out.width = 3;
    out.height = 1;
    out.count = 1;
    out.channelStart = 4;
    out.channels = 2;
    h.dispatch("nnInitialGradient", CNNGradientFillPass{out, 1}, grid(out), {image.texture});
    image.read();
    for (uint32_t n = 0; n < image.layers; ++n)
        for (uint32_t y = 0; y < image.height; ++y)
            for (uint32_t x = 0; x < image.width; ++x)
                for (uint32_t c = 0; c < image.channels; ++c) {
                    size_t i = ((n * image.height + y) * image.width + x) * image.channels + c;
                    bool written = n == 1 && y == 1 && x >= 1 && x < 4 && c >= 4 && c < 6;
                    near(image.data[i], written ? 1 : sentinel, 0, "initial gradient clip");
                }
}

struct OptimizerBuffer {
    MPSNNOptimizerLayout layout;
    std::shared_ptr<Buffer> bytes;
    bool half;

    OptimizerBuffer(Harness& h, uint32_t offset, uint32_t row, uint32_t matrix, bool half)
        : layout{offset, row, matrix, half ? 0x10000010u : 0x10000020u}, bytes(h.buffer(256)), half(half) {
        std::memset(bytes->contents(), 0xa5, bytes->length());
    }

    size_t index(uint32_t x, uint32_t y, uint32_t z) const {
        return layout.offset + layout.rowBytes * y + layout.matrixBytes * z + (half ? 2 : 4) * x;
    }

    void write(uint32_t x, uint32_t y, uint32_t z, double value) {
        auto* out = static_cast<unsigned char*>(bytes->contents()) + index(x, y, z);
        if (half) {
            _Float16 encoded = _Float16(value);
            std::memcpy(out, &encoded, sizeof(encoded));
        } else {
            float encoded = float(value);
            std::memcpy(out, &encoded, sizeof(encoded));
        }
    }

    double read(uint32_t x, uint32_t y, uint32_t z) const {
        const auto* in = static_cast<const unsigned char*>(bytes->contents()) + index(x, y, z);
        if (half) {
            _Float16 value;
            std::memcpy(&value, in, sizeof(value));
            return double(value);
        }
        float value;
        std::memcpy(&value, in, sizeof(value));
        return value;
    }
};

enum Optimizer { SGD, RMSProp, Adam };

static void checkOptimizer(Harness& h, Optimizer kind, bool momentum, bool nesterov, bool maximum, bool half) {
    std::array<OptimizerBuffer, 6> buffers{
        OptimizerBuffer(h, 6, 24, 57, half), OptimizerBuffer(h, 8, 24, 54, half),
        OptimizerBuffer(h, 12, 20, 52, half), OptimizerBuffer(h, 2, 20, 55, half),
        OptimizerBuffer(h, 8, 28, 62, half), OptimizerBuffer(h, 4, 20, 54, half),
    };
    constexpr uint32_t columns = 5, rows = 2, matrices = 2;
    constexpr double eta = 0.03125;
    MPSNNOptimizerPass p{};
    p.columns = columns;
    p.rows = rows;
    p.matrices = matrices;
    p.kind = kind;
    p.clip = 1;
    p.nesterov = nesterov;
    p.minimum = -0.375f;
    p.maximum = 0.625f;
    p.rescale = 0.5f;
    p.penalty = 0.25f;
    p.first = 0.75f;
    p.second = 0.875f;
    p.epsilon = 0.03125f;
    std::vector<std::shared_ptr<Buffer>> bindings;
    for (size_t i = 0; i < buffers.size(); ++i) {
        p.layout[i] = buffers[i].layout;
        bindings.push_back(buffers[i].bytes);
    }
    if (!momentum) p.layout[3].type = 0;
    if (kind == SGD) p.layout[4].type = 0;
    if (!maximum) p.layout[5].type = 0;

    for (uint32_t z = 0; z < matrices; ++z)
        for (uint32_t y = 0; y < rows; ++y)
            for (uint32_t x = 0; x < columns; ++x) {
                buffers[1].write(x, y, z, (int(x) - 2) * 0.25 + z * 0.125);
                for (uint32_t i = 3; i < buffers.size(); ++i)
                    buffers[i].write(x, y, z, 0);
            }

    for (unsigned step = 1; step <= 3; ++step) {
        p.regularization = step - 1;
        double rate = eta;
        if (kind == Adam)
            rate *= std::sqrt(1 - std::pow(double(p.second), step)) / (1 - std::pow(double(p.first), step));
        p.rate = float(rate);
        std::vector<std::array<double, 4>> expected;
        for (uint32_t z = 0; z < matrices; ++z)
            for (uint32_t y = 0; y < rows; ++y)
                for (uint32_t x = 0; x < columns; ++x) {
                    double raw = (int(7 * x + 5 * y + 3 * z + step) % 17 - 8) * 0.125;
                    buffers[0].write(x, y, z, raw);
                    double value = buffers[1].read(x, y, z);
                    double g = std::clamp(raw, -0.375, 0.625) * 0.5;
                    if (p.regularization == 1) g += 0.25 * ((value > 0) - (value < 0));
                    if (p.regularization == 2) g += 0.25 * value;
                    double m = buffers[3].read(x, y, z), v = buffers[4].read(x, y, z), vMax = buffers[5].read(x, y, z);
                    double update = eta * g;
                    if (kind == SGD && momentum) {
                        m = 0.75 * m + (nesterov ? g : eta * g);
                        update = nesterov ? eta * (g + 0.75 * m) : m;
                    } else if (kind == RMSProp) {
                        v = (3 * v + g * g) / 4;
                        update = eta * g / (std::sqrt(v) + 0.03125);
                    } else if (kind == Adam) {
                        m = (3 * m + g) / 4;
                        v = (7 * v + g * g) / 8;
                        vMax = std::max(v, vMax);
                        update = rate * m / (std::sqrt(maximum ? vMax : v) + 0.03125);
                    }
                    expected.push_back({value - update, m, v, vMax});
                }
        h.dispatch("nnOptimizer", p, {columns, rows, matrices}, {}, bindings);
        size_t index = 0;
        for (uint32_t z = 0; z < matrices; ++z)
            for (uint32_t y = 0; y < rows; ++y)
                for (uint32_t x = 0; x < columns; ++x, ++index) {
                    for (size_t i = 0; i < 4; ++i) {
                        if (i && !p.layout[i + 2].type)
                            continue;
                        const double reference = expected[index][i];
                        near(buffers[i + 2].read(x, y, z), half ? double(_Float16(reference)) : reference,
                            half ? 0.0005 : 0.000001, "optimizer result or accumulator");
                    }
                    buffers[1].write(x, y, z, buffers[2].read(x, y, z));
                }
        for (uint32_t i = 0; i < 12; ++i)
            require(static_cast<const unsigned char*>(buffers[2].bytes->contents())[i] == 0xa5, "optimizer wrote before its offset");
    }
}

int main(int argc, char** argv) {
    if (argc != 2)
        return 2;
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        auto device = Indium::createSystemDefaultDevice();
        require(device != nullptr, "no Metal device");
        DeviceEvents events(device);
        Harness harness(device, argv[1]);
        for (bool half : {false, true}) {
            checkInitialGradient(harness, half);
            for (unsigned loss = MAE; loss <= KL; ++loss) {
                for (unsigned reduction = Elements; reduction <= Nonzero; ++reduction) {
                    if (loss == Cosine && reduction != Sum)
                        continue;
                    uint32_t channels = 1 + (loss + reduction) % 7;
                    checkLoss(harness, loss, reduction, channels, half, reduction && reduction != Sum);
                }
            }
            checkOptimizer(harness, SGD, false, false, false, half);
            checkOptimizer(harness, SGD, true, false, false, half);
            checkOptimizer(harness, SGD, true, true, false, half);
            checkOptimizer(harness, RMSProp, false, false, false, half);
            checkOptimizer(harness, Adam, true, false, false, half);
            checkOptimizer(harness, Adam, true, false, true, half);
            std::cout << "Float" << (half ? 16 : 32) << " losses, finite differences and optimizer updates passed\n";
        }
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
