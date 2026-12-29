// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#pragma once

#include <condition_variable>
#include <cstddef>
#include <mutex>

class MTLCompilationTasks {
public:
	explicit MTLCompilationTasks(std::size_t maximum): _maximum(maximum) {}

	void setMaximized(bool maximized) {
		{
			std::lock_guard lock(_mutex);
			_maximized = maximized;
		}
		_available.notify_all();
	}

	bool maximized() const {
		std::lock_guard lock(_mutex);
		return _maximized;
	}

	std::size_t limit() const {
		std::lock_guard lock(_mutex);
		return _maximized ? _maximum : 1;
	}

	class Task {
	public:
		// Compiling a function can compile a library it links against, on the same thread. That is part of the same
		// task: waiting for a second place would wait for itself.
		explicit Task(MTLCompilationTasks& tasks): _tasks(tasks), _outer(_held) {
			if (_outer == &tasks) return;
			std::unique_lock lock(_tasks._mutex);
			_tasks._available.wait(lock, [&] {
				return _tasks._running < (_tasks._maximized ? _tasks._maximum : 1);
			});
			++_tasks._running;
			_held = &tasks;
		}

		Task(const Task&) = delete;
		Task& operator=(const Task&) = delete;

		~Task() {
			if (_outer == &_tasks) return;
			_held = _outer;
			{
				std::lock_guard lock(_tasks._mutex);
				--_tasks._running;
			}
			_tasks._available.notify_one();
		}

	private:
		MTLCompilationTasks& _tasks;
		const MTLCompilationTasks* _outer;
		static inline thread_local const MTLCompilationTasks* _held = nullptr;
	};

private:
	const std::size_t _maximum;
	mutable std::mutex _mutex;
	std::condition_variable _available;
	std::size_t _running = 0;
	bool _maximized = false;
};
