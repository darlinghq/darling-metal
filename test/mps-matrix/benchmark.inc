// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

static void runFloatProduct(Context& ctx, const std::shared_ptr<ComputePipelineState>& kernel,
                            const MPSMatrixPass& p, Binding a, Binding b, Binding c, bool blocked) {
    auto command = ctx.queue->commandBuffer();
    auto encoder = command->computeCommandEncoder();
    encoder->setComputePipelineState(kernel);
    encoder->setBuffer(a.buffer, a.offset, 0);
    encoder->setBuffer(b.buffer, b.offset, 1);
    encoder->setBuffer(c.buffer, c.offset, 2);
    const uint32_t values[] = {p.rows, p.columns, p.interior, a.layout.stride / 4, b.layout.stride / 4,
                              c.layout.stride / 4, p.flags & 1u, (p.flags >> 1) & 1u};
    for (uint32_t i = 0; i < std::size(values); ++i) encoder->setBytes(&values[i], sizeof(values[i]), i + 3);
    encoder->setBytes(&p.alpha, sizeof(p.alpha), 11);
    encoder->setBytes(&p.beta, sizeof(p.beta), 12);
    uint32_t columns = blocked ? (p.columns + 3) / 4 : p.columns;
    uint32_t rows = blocked ? (p.rows + 1) / 2 : p.rows;
    uint32_t group = std::min(columns, 8u);
    encoder->dispatchThreadgroups({(columns + group - 1) / group, rows, 1}, {group, 1, 1});
    encoder->endEncoding();
    complete(command);
}

static void blockedProduct(Context& ctx) {
    constexpr uint32_t rows = 5, columns = 7, k = 9;
    auto kernel = load(ctx.device, ctx.directory, "mps_matrix_product_blocked");
    for (uint32_t flags = 0; flags < 4; ++flags) {
        Plane<float> a(ctx, (flags & 1) ? k : rows, (flags & 1) ? rows : k);
        Plane<float> b(ctx, (flags & 2) ? columns : k, (flags & 2) ? k : columns);
        Plane<float> result(ctx, rows, columns);
        for (uint32_t batch : {1u, 2u}) {
            for (uint32_t r = 0; r < a.rows; ++r)
                for (uint32_t c = 0; c < a.columns; ++c) a.at(batch, r, c) = (r + 3 * c + batch) * 0.125f;
            for (uint32_t r = 0; r < b.rows; ++r)
                for (uint32_t c = 0; c < b.columns; ++c) b.at(batch, r, c) = 0.5f - (2 * r + c) * 0.125f;
            MPSMatrixPass p{};
            p.rows = rows; p.columns = columns; p.interior = k;
            p.flags = flags; p.alpha = 0.75f; p.beta = 0.25f;
            runFloatProduct(ctx, kernel, p, a.bind(batch), b.bind(batch), result.bind(batch), true);
            for (uint32_t r = 0; r < rows; ++r) {
                for (uint32_t c = 0; c < columns; ++c) {
                    double dot = 0;
                    for (uint32_t i = 0; i < k; ++i) {
                        dot += double((flags & 1) ? a.at(batch, i, r) : a.at(batch, r, i)) *
                               double((flags & 2) ? b.at(batch, c, i) : b.at(batch, i, c));
                    }
                    near(result.at(batch, r, c), 0.75 * dot + 0.25 * result.sentinel, "blocked product");
                }
            }
        }
        result.checkPadding();
    }
}

template <typename F> static double milliseconds(F work) {
    auto start = std::chrono::steady_clock::now();
    work();
    return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
}

static void benchmark(Context& ctx) {
    {
        constexpr uint32_t n = 1024;
        Plane<float> a(ctx, n, n), b(ctx, n, n), result(ctx, n, n);
        for (uint32_t r = 0; r < n; ++r) {
            for (uint32_t c = 0; c < n; ++c) {
                a.at(1, r, c) = float((r * 3 + c) % 17) / 16;
                b.at(1, r, c) = float((r + 5 * c) % 13) / 16 - 0.25f;
            }
        }
        MPSMatrixPass p{};
        p.rows = p.columns = p.interior = n; p.alpha = 1;
        for (bool blocked : {false, true}) {
            auto kernel = load(ctx.device, ctx.directory, blocked ? "mps_matrix_product_blocked" : "darling_mps_matrix_multiply");
            auto run = [&] { runFloatProduct(ctx, kernel, p, a.bind(), b.bind(), result.bind(), blocked); };
            run();
            std::array<double, 3> samples{};
            for (double& sample : samples) sample = milliseconds(run);
            std::sort(samples.begin(), samples.end());
            for (uint32_t r : {0u, 19u, n - 1}) {
                for (uint32_t c : {0u, 17u, n - 1}) {
                    double dot = 0;
                    for (uint32_t i = 0; i < n; ++i) dot += double(a.at(1, r, i)) * b.at(1, i, c);
                    near(result.at(1, r, c), dot, "large product");
                }
            }
            std::cout << (blocked ? "Blocked" : "Scalar") << " product 1024x1024 median " << samples[1]
                      << " ms [" << samples[0] << ", " << samples[1] << ", " << samples[2] << "]\n";
        }
    }
    {
        constexpr uint32_t n = 512;
        Plane<float> a(ctx, n, n), factor(ctx, n, n), rhs(ctx, n, n), result(ctx, n, n);
        Plane<uint32_t> pivots(ctx, 1, n);
        Plane<int32_t> status(ctx, 1, 1);
        auto work = workspace(ctx, n * n);
        for (uint32_t r = 0; r < n; ++r) {
            for (uint32_t c = 0; c < n; ++c) {
                a.at(1, r, c) = r == c ? 4.0f : ((r + 1 == c || c + 1 == r) ? 0.5f : 0.0f);
                rhs.at(1, r, c) = float((r + c) % 9);
            }
        }
        for (bool cholesky : {true, false}) {
            MPSMatrixPass p{};
            p.rows = p.columns = n; p.flags = cholesky ? 11 : 8;
            double elapsed = milliseconds([&] {
                ctx.run("factor", p, {a.bind(), factor.bind(), pivots.bind(), status.bind(), work}, 1);
            });
            check(status.at(1, 0, 0) == 0, "large decomposition status");
            near(factor.at(1, 0, 0), cholesky ? 2 : 4, "large decomposition first pivot");
            float last = factor.at(1, n - 1, n - 1);
            check(cholesky ? last > 1.9f && last < 2.0f : last > 3.9f && last < 4.0f,
                "large decomposition last pivot");
            std::cout << (cholesky ? "Cholesky" : "LU") << " decomposition 512x512 " << elapsed << " ms\n";
            p.interior = cholesky ? 1 : 2; p.flags = 0; p.alpha = 1;
            elapsed = milliseconds([&] {
                ctx.run("solve", p, {factor.bind(), rhs.bind(), pivots.bind(), result.bind(), work}, n);
            });
            for (uint32_t r : {0u, 45u, n - 1}) {
                float residual = a.at(1, r, r) * result.at(1, r, 1);
                if (r) residual += a.at(1, r, r - 1) * result.at(1, r - 1, 1);
                if (r + 1 < n) residual += a.at(1, r, r + 1) * result.at(1, r + 1, 1);
                near(residual, rhs.at(1, r, 1), "large solve residual");
            }
            std::cout << (cholesky ? "Cholesky" : "LU") << " solve 512x512 " << elapsed << " ms\n";
        }
        MPSMatrixPass triangular{};
        triangular.rows = triangular.columns = n; triangular.flags = 1; triangular.alpha = 1;
        double elapsed = milliseconds([&] {
            ctx.run("solve", triangular, {a.bind(), rhs.bind(), {}, result.bind(), work}, n);
        });
        near(result.at(1, n - 1, 1), rhs.at(1, n - 1, 1) / 4, "large triangular solve");
        std::cout << "Triangular solve 512x512 " << elapsed << " ms\n";
    }
    {
        constexpr uint32_t n = 1000, k = 16;
        Plane<float> a(ctx, n, n), result(ctx, n, k);
        Plane<uint32_t> indices(ctx, n, k);
        for (uint32_t r = 0; r < n; ++r)
            for (uint32_t c = 0; c < n; ++c) a.at(1, r, c) = float((c * 17 + r) % n);
        MPSMatrixPass p{};
        p.rows = p.columns = n; p.interior = k;
        double elapsed = milliseconds([&] {
            ctx.run("topk", p, {a.bind(), indices.bind(), result.bind()}, n);
        });
        check(result.at(1, n - 1, 0) == n - 1 && result.at(1, n - 1, k - 1) == n - k, "large top-k");
        std::cout << "Top-k (k=16) 1000000 elements " << elapsed << " ms\n";
        p.flags = 2; p.a = 0; p.b = 1;
        for (const std::string generator : {"philox", "mtgp32"}) {
            bool parallel = generator == "philox";
            Binding state = parallel ? Binding{} : mtgpSeed(ctx);
            elapsed = milliseconds([&] {
                ctx.run(generator, p, {a.bind(), state}, parallel ? n : 1, parallel ? n : 1);
            });
            check(a.at(1, n - 1, n - 1) >= 0 && a.at(1, n - 1, n - 1) < 1, "large random fill");
            std::cout << generator << " uniform 1000000 elements " << elapsed << " ms\n";
        }
    }
}
