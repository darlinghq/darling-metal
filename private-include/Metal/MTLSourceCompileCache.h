// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#ifndef _METAL_MTLSOURCECOMPILECACHE_H_
#define _METAL_MTLSOURCECOMPILECACHE_H_

#include <cstddef>
#include <cstdint>
#include <list>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/**
 * Remembers what mslc made of a source, in memory, so that
 * -[MTLDevice newLibraryWithSource:options:error:] does not compile the same text again.
 *
 * mslc's result depends only on the source bytes and the macros defined before them: the entry
 * point, the stage and the options are the same for every call, and a call that names no
 * include directories can read no other file. A caller that gives mslc anything else to read
 * (a source path, include directories) must not use this cache. The key is the bytes
 * themselves rather than a digest of them, so two different sources can never share an entry.
 *
 * Each call still makes a library of its own from the entry: the cache holds the compiler's
 * output (the SPIR-V module and the reflection document), not libraries. Only successful
 * compiles are kept, so a failing source reports its diagnostic every time. Entries are
 * dropped least recently used first once their total size passes the budget.
 */
class MTLSourceCompileCache {
public:
	struct Entry {
		std::vector<uint8_t> spirv;  // empty for a source with no functions
		std::string reflection;      // mslc's document, empty if it made none
		std::unordered_map<std::string, std::vector<uint8_t>> entryPointSpirv;
	};

	explicit MTLSourceCompileCache(size_t budgetBytes = 64 * 1024 * 1024): _budget(budgetBytes) {};

	/**
	 * What identifies a compile: the source and the macros, in the order they are defined.
	 * Lengths go before every field, so no two different inputs make the same key.
	 */
	static std::string key(const char* source, size_t sourceLength,
		const std::vector<std::pair<std::string, std::string>>& macros,
		bool argumentBuffersTier2 = false)
	{
		std::string key;
		auto field = [&key](const char* bytes, size_t length) {
			key.append(reinterpret_cast<const char*>(&length), sizeof(length));
			if (length != 0) {
				key.append(bytes, length);
			}
		};
		field(reinterpret_cast<const char*>(&argumentBuffersTier2), sizeof(argumentBuffersTier2));
		field(source, sourceLength);
		for (const auto& [name, value]: macros) {
			field(name.data(), name.size());
			field(value.data(), value.size());
		}
		return key;
	};

	/**
	 * The entry for `key`, made by `compile` if there is none. `compile` returns the entry, or
	 * null when the compile failed (nothing is kept then) and the caller reports why in its own
	 * way. It runs without the cache's lock held, so compiles of different sources overlap; two
	 * threads that miss on one source both compile it, and both get the entry stored first.
	 */
	template<typename Compile>
	std::shared_ptr<const Entry> findOrCompile(const std::string& key, Compile&& compile) {
		if (auto found = find(key)) {
			return found;
		}
		std::shared_ptr<const Entry> made = compile();
		if (!made) {
			return nullptr;
		}
		return insert(key, std::move(made));
	};

	size_t hits() const {
		std::scoped_lock lock(_mutex);
		return _hits;
	};

	size_t misses() const {
		std::scoped_lock lock(_mutex);
		return _misses;
	};

	size_t entryCount() const {
		std::scoped_lock lock(_mutex);
		return _slots.size();
	};

private:
	using Recent = std::list<const std::string*>;

	struct Slot {
		std::shared_ptr<const Entry> entry;
		Recent::iterator position;
	};

	static size_t sizeOf(const std::string& key, const Entry& entry) {
		size_t size = key.size() + entry.spirv.size() + entry.reflection.size();
		for (const auto& [name, module]: entry.entryPointSpirv) size += name.size() + module.size();
		return size;
	};

	std::shared_ptr<const Entry> find(const std::string& key) {
		std::scoped_lock lock(_mutex);
		auto found = _slots.find(key);
		if (found == _slots.end()) {
			++_misses;
			return nullptr;
		}
		++_hits;
		_recent.splice(_recent.begin(), _recent, found->second.position);
		return found->second.entry;
	};

	std::shared_ptr<const Entry> insert(const std::string& key, std::shared_ptr<const Entry> entry) {
		std::scoped_lock lock(_mutex);
		if (auto found = _slots.find(key); found != _slots.end()) {
			_recent.splice(_recent.begin(), _recent, found->second.position);
			return found->second.entry;
		}

		size_t size = sizeOf(key, *entry);
		if (_budget == 0 || size > _budget) {
			return entry;
		}

		auto inserted = _slots.emplace(key, Slot { entry, _recent.end() }).first;
		try {
			_recent.push_front(&inserted->first);
		} catch (...) {
			_slots.erase(inserted);
			throw;
		}
		inserted->second.position = _recent.begin();
		_size += size;

		// the entry just made is the most recent one and stays (oversized entries returned above)
		while (_size > _budget && _recent.size() > 1) {
			auto oldest = _slots.find(*_recent.back());
			_size -= sizeOf(oldest->first, *oldest->second.entry);
			_recent.pop_back();
			_slots.erase(oldest);
		}
		return entry;
	};

	mutable std::mutex _mutex;
	size_t _budget;
	size_t _size = 0;
	size_t _hits = 0;
	size_t _misses = 0;
	// node-based, so the key pointers in _recent stay valid until their entry is erased
	std::unordered_map<std::string, Slot> _slots;
	Recent _recent;  // most recently used first
};

#endif // _METAL_MTLSOURCECOMPILECACHE_H_
