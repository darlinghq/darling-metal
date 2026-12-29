// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

// Use the same Indium reflection reader and device event loop as the core test.
#define MPS_CORE_TEST_SUPPORT_ONLY
#include "../mps-core/main.cpp"
#include "../../src/MPSMatrixComputeTypes.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <chrono>
#include <cstring>
#include <iostream>
#include <limits>
#include <numeric>
#include <string>
#include <type_traits>

struct Binding {
    std::shared_ptr<Buffer> buffer;
    size_t offset = 0;
    MPSMatrixLayout layout{};
};

struct Context {
    std::shared_ptr<Device> device;
    std::shared_ptr<CommandQueue> queue;
    std::string directory;
    std::map<std::string, std::shared_ptr<ComputePipelineState>> pipelines;

    void run(const std::string& entry, MPSMatrixPass p, std::initializer_list<Binding> bindings,
             uint32_t width, uint32_t height = 1) {
        auto& pipeline = pipelines[entry];
        if (!pipeline) pipeline = load(device, directory, "mps_matrix_" + entry);
        auto command = queue->commandBuffer();
        auto encoder = command->computeCommandEncoder();
        encoder->setComputePipelineState(pipeline);
        uint32_t index = 0;
        for (const auto& binding : bindings) {
            uint32_t slot = index < 8 ? index : index + 1;
            p.layout[index++] = binding.layout;
            if (binding.buffer) {
                encoder->setBuffer(binding.buffer, binding.offset, slot);
            } else {
                const uint32_t zero = 0;
                encoder->setBytes(&zero, sizeof(zero), slot);
            }
        }
        encoder->setBytes(&p, sizeof(p), 8);
        encoder->dispatchThreadgroups({(width + 3) / 4, height, 1}, {4, 1, 1});
        encoder->endEncoding();
        complete(command);
    }
};

template <typename T> static constexpr uint32_t dataType() {
    if constexpr (std::is_same_v<T, float>) return 0x10000020;
    if constexpr (std::is_same_v<T, _Float16>) return 0x10000010;
    if constexpr (std::is_same_v<T, int32_t>) return 0x20000020;
    return 32;
}

template <typename T> struct Plane {
    constexpr static uint32_t batchCount = 3;
    constexpr static T sentinel = T(91);
    uint32_t rows, columns, stride, matrixStride;
    std::shared_ptr<Buffer> buffer;
    T* values;

    Plane(Context& ctx, uint32_t rows, uint32_t columns)
        : rows(rows), columns(columns), stride(columns + 3), matrixStride((rows + 2) * stride + 5),
          buffer(ctx.device->newBuffer((batchCount * matrixStride + 3) * sizeof(T), ResourceOptions::StorageModeShared)),
          values(static_cast<T*>(buffer->contents())) {
        std::fill_n(values, batchCount * matrixStride + 3, sentinel);
    }
    size_t offset(uint32_t batch, uint32_t row, uint32_t column) const {
        return 2 + size_t(batch) * matrixStride + (row + 1) * stride + column + 1;
    }
    T& at(uint32_t batch, uint32_t row, uint32_t column) const {
        return values[offset(batch, row, column)];
    }
    Binding bind(uint32_t batch = 1, uint32_t row = 0, uint32_t column = 0) const {
        return {buffer, offset(batch, row, column) * sizeof(T), {uint32_t(stride * sizeof(T)), dataType<T>()}};
    }
    void checkPadding() const {
        std::vector<bool> used(batchCount * matrixStride + 3);
        for (uint32_t b = 1; b < batchCount; ++b) {
            for (uint32_t r = 0; r < rows; ++r) {
                for (uint32_t c = 0; c < columns; ++c) used[offset(b, r, c)] = true;
            }
        }
        for (size_t i = 0; i < used.size(); ++i) {
            if (!used[i]) check(values[i] == sentinel, "matrix guard bytes or skipped batch changed");
        }
    }
};

static Binding workspace(Context& ctx, size_t count) {
    return {ctx.device->newBuffer(count * sizeof(uint32_t), ResourceOptions::StorageModeShared)};
}

template <typename T> static void near(T got, double expected, const char* message, double scale = 1.0) {
    double tolerance = (std::is_same_v<T, _Float16> ? 0.0025 : 0.00007) * scale * std::max(1.0, std::abs(expected));
    if (!(std::abs(double(got) - expected) <= tolerance)) {
        throw std::runtime_error(std::string(message) + " got " + std::to_string(double(got)) +
            ", expected " + std::to_string(expected));
    }
}

template <typename T> static void products(Context& ctx) {
    constexpr uint32_t rows = 3, columns = 5, k = 7;
    Plane<T> a(ctx, k, rows), b(ctx, columns, k), result(ctx, rows, columns), x(ctx, 1, k), y(ctx, 1, rows);
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < k; ++r) {
            x.at(batch, 0, r) = T((r + 1) * 0.25);
            for (uint32_t c = 0; c < rows; ++c) a.at(batch, r, c) = T((r + 1) * (c + batch) * 0.125);
        }
        for (uint32_t r = 0; r < columns; ++r) {
            for (uint32_t c = 0; c < k; ++c) b.at(batch, r, c) = T((r + 1) * 0.125 - c * 0.25);
        }
        MPSMatrixPass p{};
        p.rows = rows; p.columns = columns; p.interior = k;
        p.flags = 3; p.alpha = 1.5; p.beta = 0.25;
        ctx.run("product", p, {a.bind(batch), b.bind(batch), result.bind(batch)}, columns, rows);
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                double sum = 0;
                for (uint32_t i = 0; i < k; ++i) sum += double(a.at(batch, i, r)) * double(b.at(batch, c, i));
                near(result.at(batch, r, c), 1.5 * sum + 0.25 * result.sentinel, "transposed matrix multiply");
            }
        }
        p.rows = 1; p.columns = rows; p.flags = 7;
        ctx.run("product", p, {a.bind(batch), x.bind(batch), y.bind(batch)}, rows);
        for (uint32_t r = 0; r < rows; ++r) {
            double sum = 0;
            for (uint32_t i = 0; i < k; ++i) sum += double(a.at(batch, i, r)) * double(x.at(batch, 0, i));
            near(y.at(batch, 0, r), 1.5 * sum + 0.25 * y.sentinel, "transposed matrix-vector multiply");
        }
    }
    result.checkPadding();
    y.checkPadding();
}

template <typename T> static void reductions(Context& ctx) {
    constexpr uint32_t rows = 3, columns = 5, k = 3;
    Plane<T> x(ctx, rows, columns), output(ctx, rows, columns), gradient(ctx, rows, columns), dx(ctx, rows, columns);
    Plane<T> largest(ctx, rows, k);
    Plane<uint32_t> indices(ctx, rows, k);
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                x.at(batch, r, c) = T(12 + batch + ((r + 3 * c) % 4) * 0.25);
                gradient.at(batch, r, c) = T(0.25 * (r + c) - 0.5);
            }
        }
        MPSMatrixPass p{};
        p.rows = rows; p.columns = columns;
        for (uint32_t logarithmic : {0u, 1u}) {
            p.flags = logarithmic;
            ctx.run("softmax", p, {x.bind(batch), {}, output.bind(batch)}, rows);
            p.flags = logarithmic | 2;
            ctx.run("softmax", p, {gradient.bind(batch), output.bind(batch), dx.bind(batch)}, rows);
            for (uint32_t r = 0; r < rows; ++r) {
                std::array<double, columns> probability{};
                for (uint32_t c = 0; c < columns; ++c) probability[c] = std::exp(double(x.at(batch, r, c)));
                double sum = std::accumulate(probability.begin(), probability.end(), 0.0);
                for (double& value : probability) value /= sum;
                for (uint32_t j = 0; j < columns; ++j) {
                    near(output.at(batch, r, j), logarithmic ? std::log(probability[j]) : probability[j], "stable softmax");
                    double expected = 0;
                    for (uint32_t c = 0; c < columns; ++c) {
                        double jacobian = double(c == j) - probability[j];
                        expected += (logarithmic ? 1.0 : probability[c]) * jacobian * double(gradient.at(batch, r, c));
                    }
                    near(dx.at(batch, r, j), expected, "softmax Jacobian");
                }
            }
        }
        p.flags = 0; p.interior = k; p.index = 11;
        ctx.run("topk", p, {x.bind(batch), indices.bind(batch), largest.bind(batch)}, rows);
        for (uint32_t r = 0; r < rows; ++r) {
            std::array<uint32_t, columns> order{0, 1, 2, 3, 4};
            // of equal values the higher index comes first
            std::sort(order.begin(), order.end(), [&](uint32_t a, uint32_t b) {
                return x.at(batch, r, a) != x.at(batch, r, b) ? x.at(batch, r, a) > x.at(batch, r, b) : a > b;
            });
            for (uint32_t i = 0; i < k; ++i) {
                check(indices.at(batch, r, i) == order[i] + 11, "top-k index, tie or index offset");
                near(largest.at(batch, r, i), double(x.at(batch, r, order[i])), "top-k value");
            }
        }
    }
    output.checkPadding();
    dx.checkPadding();
    indices.checkPadding();
    largest.checkPadding();
}

template <typename T> static void factorization(Context& ctx) {
    constexpr uint32_t n = 3, systems = 3;
    Plane<T> source(ctx, n, n), factor(ctx, n, n), rhs(ctx, n, systems), solution(ctx, n, systems);
    Plane<uint32_t> pivots(ctx, 1, n);
    Plane<int32_t> status(ctx, 1, 1);
    auto work = workspace(ctx, n * std::max(n, systems));
    const double positive[n][n] = {{4, 2, -2}, {2, 5, 1}, {-2, 1, 6}};
    const double pivoted[n][n] = {{0, 3, 1}, {2, 4, 2}, {4, 1, 3}};
    auto loadMatrix = [&](uint32_t batch, const double (&matrix)[n][n]) {
        for (uint32_t r = 0; r < n; ++r) {
            for (uint32_t c = 0; c < n; ++c) source.at(batch, r, c) = T(matrix[r][c]);
        }
    };
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < n; ++r) {
            for (uint32_t c = 0; c < systems; ++c) rhs.at(batch, r, c) = T(r * 0.5 - c * 0.25 + batch);
        }
        for (uint32_t mode : {0u, 1u, 3u}) {
            bool lu = mode == 0;
            bool lower = mode == 3;
            loadMatrix(batch, lu ? pivoted : positive);
            MPSMatrixPass p{};
            p.rows = n; p.columns = n; p.flags = 8 | mode;
            ctx.run("factor", p, {source.bind(batch), factor.bind(batch), pivots.bind(batch), status.bind(batch), work}, 1);
            check(status.at(batch, 0, 0) == 0, "matrix decomposition status success");
            std::array<uint32_t, n> order{0, 1, 2};
            if (lu) {
                check(pivots.at(batch, 0, 0) == 2, "LU requires pivoting");
                for (uint32_t i = 0; i < n; ++i) std::swap(order[i], order.at(pivots.at(batch, 0, i)));
            }
            for (uint32_t r = 0; r < n; ++r) {
                for (uint32_t c = 0; c < n; ++c) {
                    double reconstructed = 0;
                    for (uint32_t k = 0; k < n; ++k) {
                        if (lu) {
                            double left = k == r ? 1 : (k < r ? double(factor.at(batch, r, k)) : 0);
                            double right = k <= c ? double(factor.at(batch, k, c)) : 0;
                            reconstructed += left * right;
                        } else if (k <= r && k <= c) {
                            reconstructed += lower ? double(factor.at(batch, r, k)) * double(factor.at(batch, c, k)) :
                                double(factor.at(batch, k, r)) * double(factor.at(batch, k, c));
                        }
                    }
                    near(T(reconstructed), double(source.at(batch, order[r], c)), "reconstruct decomposed matrix", 2);
                }
            }
            for (bool transposed : {false, true}) {
                p.columns = systems; p.alpha = 1; p.interior = lu ? 2 : 1;
                p.flags = lu ? (transposed ? 2 : 0) : (lower ? 0 : 1);
                ctx.run("solve", p, {factor.bind(batch), rhs.bind(batch), pivots.bind(batch), solution.bind(batch), work}, systems);
                for (uint32_t r = 0; r < n; ++r) {
                    for (uint32_t c = 0; c < systems; ++c) {
                        double product = 0;
                        for (uint32_t k = 0; k < n; ++k) {
                            product += double(source.at(batch, transposed ? k : r, transposed ? r : k)) *
                                double(solution.at(batch, k, c));
                        }
                        near(T(product), double(rhs.at(batch, r, c)), "factor solve residual", 3);
                    }
                }
            }
        }
        MPSMatrixPass p{};
        loadMatrix(batch, positive);
        p.rows = n; p.columns = systems; p.alpha = 0.5f; p.flags = 15;
        ctx.run("solve", p, {source.bind(batch), rhs.bind(batch), {}, solution.bind(batch), work}, systems);
        for (uint32_t r = 0; r < systems; ++r) {
            for (uint32_t c = 0; c < n; ++c) {
                double product = double(solution.at(batch, r, c));
                for (uint32_t k = c + 1; k < n; ++k) {
                    product += double(solution.at(batch, r, k)) * positive[c][k];
                }
                near(T(product), 0.5 * double(rhs.at(batch, r, c)), "right transposed unit triangular solve");
            }
        }
        p.columns = n;
        source.at(batch, 0, 0) = T(-1);
        p.flags = 11;
        ctx.run("factor", p, {source.bind(batch), factor.bind(batch), {}, status.bind(batch), work}, 1);
        check(status.at(batch, 0, 0) == -3, "non-positive-definite Cholesky status");
        for (uint32_t r = 0; r < n; ++r) source.at(batch, r, 0) = T(0);
        p.flags = 8;
        ctx.run("factor", p, {source.bind(batch), factor.bind(batch), pivots.bind(batch), status.bind(batch), work}, 1);
        check(status.at(batch, 0, 0) == -2, "singular LU status");
    }
    factor.checkPadding();
    pivots.checkPadding();
    status.checkPadding();
    solution.checkPadding();
}

// The smallest Cholesky solve as the framework binds it: order 2, one right side, matrices at
// row 2, column 1 of the first batch after the skipped one, and no pivot buffer.
template <typename T> static void smallCholeskySolve(Context& ctx) {
    constexpr uint32_t n = 2, row = 2, column = 1;
    Plane<T> factor(ctx, 4, 4), rhs(ctx, 4, 4), solution(ctx, 4, 4);
    auto work = workspace(ctx, n);
    factor.at(1, row, column) = T(2);
    factor.at(1, row, column + 1) = T(1);
    factor.at(1, row + 1, column) = T(1);
    factor.at(1, row + 1, column + 1) = T(4);
    rhs.at(1, row, column) = T(4);
    rhs.at(1, row + 1, column) = T(10);
    for (uint32_t flags : {0u, 1u}) {
        MPSMatrixPass p{};
        p.rows = n; p.columns = 1; p.interior = 1; p.flags = flags; p.alpha = 1;
        ctx.run("solve", p, {factor.bind(1, row, column), rhs.bind(1, row, column), {},
            solution.bind(1, row, column), work}, 1);
        // The factor is symmetric, so both triangles give the solution of L L^T x = (4, 10).
        near(solution.at(1, row, column), 0.75, "small Cholesky solve");
        near(solution.at(1, row + 1, column), 0.5, "small Cholesky solve");
    }
}

template <typename T> static void rectangularLU(Context& ctx) {
    constexpr uint32_t rows = 5, columns = 3;
    Plane<T> source(ctx, rows, columns), factors(ctx, rows, columns);
    Plane<uint32_t> pivots(ctx, 1, columns);
    Plane<int32_t> status(ctx, 1, 1);
    auto work = workspace(ctx, rows * columns);
    const double input[rows][columns]{{0, 3, 1}, {2, 4, 2}, {4, 1, 3}, {1, 2, 5}, {3, 2, -1}};
    MPSMatrixPass p{};
    p.rows = rows; p.columns = columns; p.flags = 8;
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) source.at(batch, r, c) = T(input[r][c] * batch);
        }
        ctx.run("factor", p, {source.bind(batch), factors.bind(batch), pivots.bind(batch), status.bind(batch), work}, 1);
        check(status.at(batch, 0, 0) == 0, "rectangular LU status");
        std::array<uint32_t, rows> order{0, 1, 2, 3, 4};
        for (uint32_t i = 0; i < columns; ++i) std::swap(order[i], order.at(pivots.at(batch, 0, i)));
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                double product = 0;
                for (uint32_t k = 0; k <= c; ++k) {
                    double l = (r == k) ? 1 : (r > k ? double(factors.at(batch, r, k)) : 0);
                    product += l * double(factors.at(batch, k, c));
                }
                near(T(product), input[order[r]][c] * batch, "rectangular LU reconstruction", 4);
            }
        }
    }
    factors.checkPadding();
    pivots.checkPadding();
    status.checkPadding();
}

static double neuronFormula(uint32_t type, double x) {
    constexpr double a = 0.75, b = 1.25, c = 1.5;
    switch (type) {
        case 0: return x;
        case 1: case 10: return std::max(x, a * x);
        case 2: return a * x + b;
        case 3: return 1 / (1 + std::exp(-x));
        case 4: return std::clamp(a * x + b, 0.0, 1.0);
        case 5: return a * std::tanh(b * x);
        case 6: return std::abs(x);
        case 7: return a * std::log1p(std::exp(b * x));
        case 8: return x / (1 + std::abs(x));
        case 9: return x >= 0 ? x : a * std::expm1(x);
        case 11: return std::min(b, std::max(x, a * x));
        case 12: return std::pow(a * x + b, c);
        case 13: return std::pow(c, a * x + b);
        case 14: return std::log(a * x + b) / std::log(c);
        case 15: return 0.5 * x * std::erfc(-x / std::sqrt(2.0));
        default: throw std::logic_error("unexpected neuron type");
    }
}

template <typename T> static void neurons(Context& ctx) {
    constexpr uint32_t rows = 3, columns = 3;
    Plane<T> input(ctx, rows, columns), forward(ctx, rows, columns), gradient(ctx, rows, columns), dx(ctx, rows, columns);
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                input.at(batch, r, c) = T((r == 0 ? -1.0f : 0.25f * r) + 0.125f * c * batch);
                gradient.at(batch, r, c) = T(r + c + 1);
            }
        }
    }
    for (uint32_t neuron = 0; neuron < 16; ++neuron) {
        uint32_t batch = 1 + neuron % 2;
        MPSMatrixPass p{};
        p.rows = rows; p.columns = columns; p.alpha = 1; p.neuron = neuron;
        p.a = 0.75; p.b = 1.25; p.c = 1.5;
        ctx.run("activation", p, {input.bind(batch), {}, forward.bind(batch), {}, {}, {}, {}, {}, {}}, columns);
        p.flags = 1;
        ctx.run("activation", p, {input.bind(batch), gradient.bind(batch), dx.bind(batch), {}, {}, {}, {}, {}, {}}, columns);
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                double x = double(input.at(batch, r, c));
                constexpr double h = 0.00001;
                double derivative = (neuronFormula(neuron, x + h) - neuronFormula(neuron, x - h)) / (2 * h);
                near(forward.at(batch, r, c), neuronFormula(neuron, x), "neuron value");
                near(dx.at(batch, r, c), derivative * double(gradient.at(batch, r, c)), "neuron finite-difference gradient");
            }
        }
    }
    forward.checkPadding();
    dx.checkPadding();
}

template <typename T, uint32_t columns> static void layers(Context& ctx) {
    constexpr uint32_t rows = 3, outputs = 3;
    Plane<T> input(ctx, rows, columns), xGradient(ctx, rows, columns), incoming(ctx, rows, columns);
    Plane<T> output(ctx, rows, columns), beta(ctx, 1, columns), gamma(ctx, 1, columns);
    Plane<T> mean(ctx, 1, columns), variance(ctx, 1, columns), db(ctx, 1, columns), dg(ctx, 1, columns);
    Plane<T> weight(ctx, columns, outputs), fc(ctx, rows, outputs), incomingFC(ctx, rows, outputs);
    Plane<T> dw(ctx, columns, outputs), fcBias(ctx, 1, outputs), fcDB(ctx, 1, outputs);
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t c = 0; c < columns; ++c) {
            beta.at(batch, 0, c) = T((int(c) - 2) * 0.125);
            gamma.at(batch, 0, c) = T(0.5 + 0.125 * c);
            for (uint32_t r = 0; r < rows; ++r) {
                input.at(batch, r, c) = T((int(r) - 1) * int(c + batch) * 0.25);
                incoming.at(batch, r, c) = T((r * r + c) * 0.125);
            }
            for (uint32_t j = 0; j < outputs; ++j) weight.at(batch, c, j) = T((int(c) - int(j)) * 0.125);
        }
        for (uint32_t j = 0; j < outputs; ++j) {
            fcBias.at(batch, 0, j) = T(j * 0.25);
            for (uint32_t r = 0; r < rows; ++r) incomingFC.at(batch, r, j) = T((r + 2 * j) * 0.25);
        }
        MPSMatrixPass p{};
        p.rows = rows; p.columns = columns; p.alpha = 1.5; p.neuron = 10;
        ctx.run("activation", p, {input.bind(batch), {}, output.bind(batch), beta.bind(batch), gamma.bind(batch),
            {}, {}, {}, {}}, columns);
        p.flags = 1;
        ctx.run("activation", p, {input.bind(batch), incoming.bind(batch), xGradient.bind(batch), beta.bind(batch),
            gamma.bind(batch), db.bind(batch), {}, {}, {}}, columns);
        for (uint32_t c = 0; c < columns; ++c) {
            double biasDerivative = 0;
            for (uint32_t r = 0; r < rows; ++r) {
                double x = 1.5 * double(input.at(batch, r, c)) + double(beta.at(batch, 0, c));
                double slope = x >= 0 ? 1 : double(gamma.at(batch, 0, c));
                near(output.at(batch, r, c), x * slope, "PReLU forward");
                // at exactly 0 the gradient takes the negative slope
                double derivative = (x > 0 ? slope : double(gamma.at(batch, 0, c))) * double(incoming.at(batch, r, c));
                near(xGradient.at(batch, r, c), 1.5 * derivative, "PReLU data gradient");
                biasDerivative += derivative;
            }
            near(db.at(batch, 0, c), biasDerivative, "PReLU bias gradient");
        }
        p.flags = 2; p.index = 1; p.beta = 0.125; p.neuron = 3;
        ctx.run("activation", p, {input.bind(batch), {}, output.bind(batch), beta.bind(batch), gamma.bind(batch),
            mean.bind(batch), variance.bind(batch), {}, {}}, columns);
        p.flags = 3; p.index = 0;
        ctx.run("activation", p, {input.bind(batch), incoming.bind(batch), xGradient.bind(batch), beta.bind(batch),
            gamma.bind(batch), mean.bind(batch), variance.bind(batch), db.bind(batch), dg.bind(batch)}, columns);
        for (uint32_t c = 0; c < columns; ++c) {
            std::array<double, rows> signal{};
            for (uint32_t r = 0; r < rows; ++r) signal[r] = double(input.at(batch, r, c));
            double g = double(gamma.at(batch, 0, c)), b = double(beta.at(batch, 0, c));
            auto forward = [&](const std::array<double, rows>& sample, double scale, double bias) {
                double mu = std::accumulate(sample.begin(), sample.end(), 0.0) / rows;
                double var = 0;
                for (double x : sample) var += std::pow(x - mu, 2) / rows;
                std::array<double, rows> y{};
                for (uint32_t r = 0; r < rows; ++r) {
                    double z = scale * (sample[r] - mu) / std::sqrt(var + 0.125) + bias;
                    y[r] = 1.0 / (1.0 + std::exp(-z));
                }
                return y;
            };
            auto loss = [&](const std::array<double, rows>& sample, double scale, double bias) {
                auto y = forward(sample, scale, bias);
                double l = 0;
                for (uint32_t r = 0; r < rows; ++r) l += y[r] * double(incoming.at(batch, r, c));
                return l;
            };
            auto expected = forward(signal, g, b);
            constexpr double h = 0.0001;
            double mu = std::accumulate(signal.begin(), signal.end(), 0.0) / rows;
            double var = 0;
            for (double x : signal) var += std::pow(x - mu, 2) / rows;
            near(mean.at(batch, 0, c), mu, "batch mean");
            near(variance.at(batch, 0, c), var, "batch variance");
            for (uint32_t r = 0; r < rows; ++r) {
                near(output.at(batch, r, c), expected[r], "batch normalization forward");
                auto plus = signal, minus = signal;
                plus[r] += h;
                minus[r] -= h;
                near(xGradient.at(batch, r, c), (loss(plus, g, b) - loss(minus, g, b)) / (2 * h), "batch data gradient");
            }
            near(dg.at(batch, 0, c), (loss(signal, g + h, b) - loss(signal, g - h, b)) / (2 * h), "batch gamma gradient");
            near(db.at(batch, 0, c), (loss(signal, g, b + h) - loss(signal, g, b - h)) / (2 * h), "batch beta gradient");
        }

        p = {};
        p.rows = rows; p.columns = outputs; p.interior = columns; p.alpha = 0.75f; p.neuron = 2; p.a = 2; p.b = 1;
        ctx.run("fully_connected", p, {input.bind(batch), weight.bind(batch), fc.bind(batch), fcBias.bind(batch)}, outputs, rows);
        p.columns = columns; p.interior = outputs; p.flags = 1;
        ctx.run("fully_connected", p, {incomingFC.bind(batch), weight.bind(batch), xGradient.bind(batch), {}}, columns, rows);
        p.rows = columns; p.columns = outputs; p.interior = rows; p.flags = 2;
        ctx.run("fully_connected", p, {input.bind(batch), incomingFC.bind(batch), dw.bind(batch), fcDB.bind(batch)}, outputs, columns);
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t j = 0; j < outputs; ++j) {
                double z = double(fcBias.at(batch, 0, j));
                for (uint32_t c = 0; c < columns; ++c) z += 0.75 * double(input.at(batch, r, c)) * double(weight.at(batch, c, j));
                near(fc.at(batch, r, j), 2 * z + 1, "fully connected forward");
            }
            for (uint32_t c = 0; c < columns; ++c) {
                double derivative = 0;
                for (uint32_t j = 0; j < outputs; ++j) {
                    derivative += 0.75 * double(incomingFC.at(batch, r, j)) * double(weight.at(batch, c, j));
                }
                near(xGradient.at(batch, r, c), derivative, "fully connected data gradient");
            }
        }
        for (uint32_t j = 0; j < outputs; ++j) {
            double biasDerivative = 0;
            for (uint32_t r = 0; r < rows; ++r) biasDerivative += double(incomingFC.at(batch, r, j));
            near(fcDB.at(batch, 0, j), biasDerivative, "fully connected bias gradient");
            for (uint32_t c = 0; c < columns; ++c) {
                double derivative = 0;
                for (uint32_t r = 0; r < rows; ++r) {
                    derivative += 0.75 * double(incomingFC.at(batch, r, j)) * double(input.at(batch, r, c));
                }
                near(dw.at(batch, c, j), derivative, "fully connected weight gradient");
            }
        }
    }
    output.checkPadding();
    xGradient.checkPadding();
    dg.checkPadding();
    db.checkPadding();
    fc.checkPadding();
    fcDB.checkPadding();
    dw.checkPadding();
}

template <typename T> static void combination(Context& ctx) {
    constexpr uint32_t rows = 3, columns = 5;
    Plane<T> x(ctx, 7, 7), y(ctx, 7, 7), copied(ctx, 7, 7), sum(ctx, rows, columns);
    Plane<uint32_t> offsets(ctx, 1, 4), rowPerm(ctx, 1, columns), colPerm(ctx, 1, rows);
    Plane<float> scale(ctx, 1, 2);
    Plane<T> bias(ctx, 1, columns);
    auto work = workspace(ctx, rows * columns);
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < 7; ++r) {
            for (uint32_t c = 0; c < 7; ++c) {
                x.at(batch, r, c) = T(batch + r * 2 + c);
                y.at(batch, r, c) = T(batch + r * 3 - c * 0.25);
            }
        }
        offsets.at(batch, 0, 0) = 1; offsets.at(batch, 0, 1) = 2;
        offsets.at(batch, 0, 2) = 2; offsets.at(batch, 0, 3) = 1;
        for (uint32_t c = 0; c < rows; ++c) colPerm.at(batch, 0, c) = rows - 1 - c;
        for (uint32_t c = 0; c < columns; ++c) {
            rowPerm.at(batch, 0, c) = columns - 1 - c;
            bias.at(batch, 0, c) = T(c * 0.25);
        }
        MPSMatrixPass p{};
        p.rows = rows; p.columns = columns; p.interior = 7; p.index = 7;
        p.flags = 3; p.layout[8] = {7, 7};
        ctx.run("copy", p, {x.bind(batch), copied.bind(batch), offsets.bind(batch), rowPerm.bind(batch), colPerm.bind(batch), work}, 1);
        for (uint32_t r = 0; r < 7; ++r) {
            for (uint32_t c = 0; c < 7; ++c) {
                bool touched = r >= 2 && r < 7 && c >= 1 && c < 4;
                auto expected = touched ? x.at(batch, 1 + (4 - (r - 2)), 2 + (2 - (c - 1))) : copied.sentinel;
                check(copied.at(batch, r, c) == expected, "matrix copy offsets, transpose and permutation");
            }
        }
        scale.at(batch, 0, 0) = T(0.5);
        scale.at(batch, 0, 1) = T(-1.5);
        p.flags = 3; p.neuron = 2; p.a = 2; p.b = 3;
        ctx.run("sum", p, {x.bind(batch), sum.bind(batch), scale.bind(batch), offsets.bind(batch), bias.bind(batch), work}, columns, rows);
        p.flags = 5;
        ctx.run("sum", p, {y.bind(batch), sum.bind(batch), scale.bind(batch, 0, 1), offsets.bind(batch, 0, 2),
            bias.bind(batch), work}, columns, rows);
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                double value = 0.5 * double(x.at(batch, c + 1, r + 2)) - 1.5 * double(y.at(batch, c + 2, r + 1));
                near(sum.at(batch, r, c), 2 * (value + double(bias.at(batch, 0, c))) + 3, "weighted affine sum");
            }
        }
    }
    copied.checkPadding();
    sum.checkPadding();
}

static Binding mtgpSeed(Context& ctx) {
    auto state = workspace(ctx, 352);
    auto* words = static_cast<uint32_t*>(state.buffer->contents());
    words[0] = 0;
    for (uint32_t i = 1; i < 351; ++i) words[i] = 1812433253u * (words[i - 1] ^ (words[i - 1] >> 30)) + i;
    words[351] = 0;
    return state;
}

template <typename T> static void random(Context& ctx) {
    constexpr uint32_t rows = 105, columns = 79, elements = rows * columns;
    Plane<T> output(ctx, rows, columns);
    for (const std::string generator : {"philox", "mtgp32"}) {
        Binding state = generator == "mtgp32" ? mtgpSeed(ctx) : Binding{};
        for (uint32_t distribution : {1u, 2u, 3u, 4u}) {
            MPSMatrixPass p{};
            p.rows = rows; p.columns = columns;
            p.flags = distribution <= 2 ? 2 : 3;
            p.alpha = 0.75f; p.beta = 1.5f;
            if (distribution == 1) { p.a = 0; p.b = 1; }
            if (distribution == 2) { p.a = -2; p.b = 4; }
            if (distribution == 3) { p.a = -INFINITY; p.b = INFINITY; }
            if (distribution == 4) { p.a = -0.75; p.b = 2.25; }
            for (uint32_t batch : {1u, 2u}) {
                p.interior = ((distribution - 1) * 2 + (batch - 1)) * elements;
                bool parallel = generator == "philox";
                ctx.run(generator, p, {output.bind(batch), state}, parallel ? columns : 1, parallel ? rows : 1);
                double sum = 0, squared = 0;
                for (uint32_t r = 0; r < rows; ++r) {
                    for (uint32_t c = 0; c < columns; ++c) {
                        double x = double(output.at(batch, r, c));
                        check(x >= p.a && x <= p.b, "random output bounds");
                        sum += x;
                        squared += x * x;
                    }
                }
                double mean = sum / elements, var = squared / elements - mean * mean;
                const double means[] = {0.5, 1.0, 0.75, 0.75};
                const double variances[] = {1.0 / 12.0, 3.0, 2.25, 2.25 * (1.0 - 0.483941449 / 0.682689492)};
                double expectedVariance = variances[distribution - 1];
                check(std::abs(mean - means[distribution - 1]) < 0.065 * std::sqrt(expectedVariance), "random mean");
                check(std::abs(var - expectedVariance) < 0.08 * expectedVariance, "random variance");
            }
            unsigned differences = 0;
            for (uint32_t r = 0; r < rows; ++r) {
                for (uint32_t c = 0; c < columns; ++c) differences += output.at(1, r, c) != output.at(2, r, c);
            }
            check(differences > elements / 2, "random stream restarts between encodes");
        }
    }
    MPSMatrixPass tail{};
    tail.rows = 3; tail.columns = 5; tail.flags = 3;
    tail.alpha = 0.75f; tail.beta = 1.5f; tail.a = 7.0f; tail.b = 7.125f;
    ctx.run("philox", tail, {output.bind(1), {}}, tail.columns, tail.rows);
    ctx.run("mtgp32", tail, {output.bind(2), mtgpSeed(ctx)}, 1);
    for (uint32_t batch : {1u, 2u}) {
        for (uint32_t r = 0; r < tail.rows; ++r) {
            for (uint32_t c = 0; c < tail.columns; ++c) {
                double x = double(output.at(batch, r, c));
                check(x >= tail.a && x <= tail.b, "narrow normal tail bounds");
            }
        }
    }
    output.checkPadding();
}

static void rawRandomMoments(Context& ctx) {
    constexpr uint32_t rows = 83, columns = 57;
    Plane<uint32_t> result(ctx, rows, columns);
    MPSMatrixPass p{};
    p.rows = rows; p.columns = columns; p.flags = 1;
    for (const std::string generator : {"philox", "mtgp32"}) {
        const bool parallel = generator == "philox";
        ctx.run(generator, p, {result.bind(), parallel ? Binding{} : mtgpSeed(ctx)},
                parallel ? columns : 1, parallel ? rows : 1);
        double sum = 0, squares = 0;
        for (uint32_t r = 0; r < rows; ++r) {
            for (uint32_t c = 0; c < columns; ++c) {
                double x = std::ldexp(double(result.at(1, r, c)), -32);
                sum += x;
                squares += x * x;
            }
        }
        double mean = sum / (rows * columns), variance = squares / (rows * columns) - mean * mean;
        check(std::abs(mean - 0.5) < 0.02 && std::abs(variance - 1.0 / 12.0) < 0.008,
            "normalized moments of the default UInt32 words");
    }
    result.checkPadding();
}

static std::array<uint32_t, 4> philoxBlock(uint64_t encode, uint32_t block, uint64_t key) {
    std::array<uint32_t, 4> counter{uint32_t(encode), uint32_t(encode >> 32), 0, block};
    uint32_t lo = uint32_t(key), hi = uint32_t(key >> 32);
    for (unsigned round = 0; round < 10; ++round) {
        uint64_t first = uint64_t(counter[0]) * UINT64_C(0xd2511f53);
        uint64_t second = uint64_t(counter[2]) * UINT64_C(0xcd9e8d57);
        counter = {uint32_t(second >> 32) ^ counter[1] ^ lo, uint32_t(second),
                   uint32_t(first >> 32) ^ counter[3] ^ hi, uint32_t(first)};
        lo += 0x9e3779b9u;
        hi += 0xbb67ae85u;
    }
    return counter;
}

static void randomVectors(Context& ctx) {
    Plane<uint32_t> result(ctx, 1, 7);
    MPSMatrixPass p{};
    p.rows = 1; p.columns = 4; p.flags = 1;
    ctx.run("philox", p, {result.bind(1), {}}, 4);
    // Random123 tests/kat_vectors, Philox4x32-10 with zero counter and key.
    const std::array<uint32_t, 4> expected{0x6627e8d5u, 0xe169c58du, 0xbc57ac4cu, 0x9b00dbd8u};
    for (uint32_t i = 0; i < expected.size(); ++i) {
        check(result.at(1, 0, i) == expected[i], "Random123 Philox4x32-10 known answer");
    }
    p.interior = 3; p.columns = 4;
    ctx.run("philox", p, {result.bind(2), {}}, 4);
    check(result.at(2, 0, 0) == philoxBlock(3, 0, 0)[0], "Philox encode number in the counter");

    constexpr uint64_t sample = 0x00000013fffffffeULL, key = 0xb876abd80438ad6cULL;
    p.interior = uint32_t(sample); p.index = uint32_t(sample >> 32);
    p.layout[6] = {uint32_t(key), uint32_t(key >> 32)};
    p.columns = 7;
    ctx.run("philox", p, {result.bind(2), {}}, 7);
    for (uint32_t i = 0; i < p.columns; ++i) {
        check(result.at(2, 0, i) == philoxBlock(sample, i / 4, key)[i % 4], "Philox counter words");
    }

    auto continuous = mtgpSeed(ctx), split = mtgpSeed(ctx);
    p.interior = 0; p.columns = 7;
    ctx.run("mtgp32", p, {result.bind(1), continuous}, 1);
    p.columns = 3;
    ctx.run("mtgp32", p, {result.bind(2), split}, 1);
    p.columns = 4;
    ctx.run("mtgp32", p, {result.bind(2, 0, 3), split}, 1);
    for (uint32_t i = 0; i < 7; ++i) check(result.at(1, 0, i) == result.at(2, 0, i), "MTGP32 split state");
    result.checkPadding();
}

#include "corrections.inc"
#include "benchmark.inc"

int main(int argc, char** argv) {
    if (argc != 2 && argc != 3) return 2;
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        auto device = Indium::createSystemDefaultDevice();
        check(device != nullptr, "no Vulkan device");
        DeviceEvents events(device);
        Context ctx{device, device->newCommandQueue(), argv[1], {}};
        if (argc == 3 && std::string(argv[2]) == "--corrections") {
            if (correctionChecks(ctx)) throw std::runtime_error("matrix correction checks");
        } else if (argc == 3 && std::string(argv[2]) == "--benchmark") {
            benchmark(ctx);
        } else {
            check(argc == 2, "unknown matrix test option");
            products<float>(ctx); products<_Float16>(ctx); blockedProduct(ctx);
            std::cout << "PASS products\n";
            reductions<float>(ctx); reductions<_Float16>(ctx);
            std::cout << "PASS softmax, log softmax, gradients and top-k\n";
            smallCholeskySolve<float>(ctx); factorization<float>(ctx); smallCholeskySolve<_Float16>(ctx); factorization<_Float16>(ctx);
            rectangularLU<float>(ctx); rectangularLU<_Float16>(ctx);
            std::cout << "PASS factorizations, status and solves\n";
            neurons<float>(ctx); neurons<_Float16>(ctx);
            layers<float, 1>(ctx); layers<_Float16, 2>(ctx);
            layers<float, 3>(ctx); layers<_Float16, 4>(ctx);
            layers<float, 5>(ctx); layers<_Float16, 5>(ctx);
            std::cout << "PASS neuron, batch normalization, fully connected and gradients\n";
            combination<float>(ctx); combination<_Float16>(ctx);
            std::cout << "PASS copies and weighted sums\n";
            randomVectors(ctx); rawRandomMoments(ctx);
            random<float>(ctx); random<_Float16>(ctx);
            std::cout << "PASS random vectors, distributions and continuation\n";
            if (correctionChecks(ctx)) throw std::runtime_error("matrix correction checks");
        }
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
