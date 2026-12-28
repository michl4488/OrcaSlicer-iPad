// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-28. Read only the requested toolpath, never project assets.
#pragma once
#include <miniz.h>
#include <openssl/md5.h>
#include <algorithm>
#include <array>
#include <cstdio>
#include <cstdint>
#include <cstring>

namespace ipad_archive {
constexpr int limit = 256;
constexpr mz_uint64 max_plate = 512ULL << 20;
struct Member {
    int index = -1;
    int checksum = -1;
    mz_uint64 bytes = 0;
};

struct Sink {
    FILE *file;
    mz_uint64 expected;
    mz_uint64 written = 0;
    MD5_CTX digest{};
};

inline size_t append(void *context, mz_uint64 offset, const void *buf, size_t count)
{
    auto &sink = *static_cast<Sink *>(context);
    if (offset != sink.written || count > sink.expected - offset ||
        std::fwrite(buf, 1, count, sink.file) != count ||
        !MD5_Update(&sink.digest, buf, count)) return 0;
    sink.written += count;
    return count;
}

inline bool matches(mz_zip_archive *zip, int index, MD5_CTX &ctx)
{
    // Some desktop versions omit the sidecar. miniz also checks the stream CRC.
    if (index < 0) return true;
    unsigned char digest[MD5_DIGEST_LENGTH];
    char expected[32];
    if (!MD5_Final(digest, &ctx) ||
        !mz_zip_reader_extract_to_mem(zip, index, expected, sizeof(expected), 0)) return false;
    for (size_t i = 0; i < sizeof(expected); ++i) {
        const int digit = (digest[i / 2] >> (i % 2 ? 0 : 4)) & 15;
        if (expected[i] != "0123456789ABCDEF"[digit] && expected[i] != "0123456789abcdef"[digit])
            return false;
    }
    return true;
}
} // namespace ipad_archive

// Plate zero lists the original one-based plate numbers (zero size means absent).
// For extraction the caller supplies a new path in a private temporary directory.
extern "C" int32_t ipad_orca_plate_file(const char *source, int32_t plate, const char *target,
                                        int64_t *sizes, int32_t capacity)
{
    using namespace ipad_archive;
    if (!source || plate < 0 || plate > limit || (plate && !target) ||
        !sizes || capacity != limit) return -1;
    std::fill_n(sizes, limit, int64_t(0));
    mz_zip_archive zip{};
    if (!mz_zip_reader_init_file(&zip, source, MZ_ZIP_FLAG_DO_NOT_SORT_CENTRAL_DIRECTORY)) return -1;
    struct Close {
        mz_zip_archive *zip;
        ~Close() { mz_zip_reader_end(zip); }
    } close{&zip};
    const auto files = mz_zip_reader_get_num_files(&zip);
    if (files > 16384) return -2;
    std::array<Member, limit> slots{};
    int found = 0;
    for (mz_uint i = 0; i < files; ++i) {
        char name[96];
        const auto size = mz_zip_reader_get_filename(&zip, i, nullptr, 0);
        if (!size || size > sizeof(name)) continue;
        mz_zip_reader_get_filename(&zip, i, name, sizeof(name));
        constexpr char prefix[] = "Metadata/plate_";
        if (std::strncmp(name, prefix, sizeof(prefix) - 1)) continue;
        if (std::strlen(name) + 1 != size) return -1;
        const char *p = name + sizeof(prefix) - 1;
        if (*p < '1' || *p > '9') continue;
        int n = 0;
        while (*p >= '0' && *p <= '9') {
            if (n <= limit) n = 10 * n + (*p - '0');
            ++p;
        }
        const bool checksum = !std::strcmp(p, ".gcode.md5");
        if (!checksum && std::strcmp(p, ".gcode")) continue;
        if (n > limit) return -2;
        auto &slot = slots[n - 1];
        mz_zip_archive_file_stat stat{};
        if (!mz_zip_reader_file_stat(&zip, i, &stat) || stat.m_is_encrypted ||
            stat.m_is_directory || !stat.m_is_supported) return -1;
        if (checksum) {
            if (slot.checksum >= 0 || stat.m_uncomp_size != 32) return -3;
            slot.checksum = int(i);
        } else {
            if (slot.index >= 0 || !stat.m_uncomp_size) return -1;
            if (stat.m_uncomp_size > max_plate) return -2;
            slot.index = int(i);
            sizes[n - 1] = slot.bytes = stat.m_uncomp_size;
            ++found;
        }
    }
    if (!found) return -4;
    if (!plate) return 0;
    const auto &slot = slots[plate - 1];
    if (slot.index < 0) return -4;
    FILE *output = std::fopen(target, "wbx");
    if (!output) return -5;
    Sink sink{output, slot.bytes};
    const bool ok = MD5_Init(&sink.digest) &&
        mz_zip_reader_extract_to_callback(&zip, slot.index, append, &sink, 0) &&
        sink.written == slot.bytes && matches(&zip, slot.checksum, sink.digest);
    const bool written = std::fclose(output) == 0;
    if (ok && written) return 0;
    std::remove(target);
    return written ? -3 : -5;
}

// Read only the optional OrcaSlicer report. Reject ambiguous paths, unsupported
// compression, oversized output and failed CRCs. Never extract other XML members.
extern "C" int32_t ipad_orca_slice_info(const char *source, uint8_t *output, int32_t capacity)
{
    if (!source || !output || capacity <= 0) return -1;
    mz_zip_archive zip{};
    if (!mz_zip_reader_init_file(&zip, source, MZ_ZIP_FLAG_DO_NOT_SORT_CENTRAL_DIRECTORY)) return -1;
    struct Close {
        mz_zip_archive *zip;
        ~Close() { mz_zip_reader_end(zip); }
    } close{&zip};
    const auto files = mz_zip_reader_get_num_files(&zip);
    if (files > 16384) return -1;
    constexpr char path[] = "Metadata/slice_info.config";
    int index = -1;
    int32_t bytes = 0;
    for (mz_uint i = 0; i < files; ++i) {
        char name[sizeof(path)];
        if (mz_zip_reader_get_filename(&zip, i, nullptr, 0) != sizeof(path)) continue;
        if (mz_zip_reader_get_filename(&zip, i, name, sizeof(name)) != sizeof(path) ||
            std::memcmp(name, path, sizeof(path)) != 0) continue;
        mz_zip_archive_file_stat stat{};
        if (index >= 0 || !mz_zip_reader_file_stat(&zip, i, &stat) ||
            stat.m_is_directory ||
            stat.m_is_encrypted || !stat.m_is_supported || !stat.m_uncomp_size ||
            stat.m_uncomp_size > static_cast<mz_uint64>(capacity) ||
            stat.m_uncomp_size > 2 * 1024 * 1024) return -1;
        index = static_cast<int>(i);
        bytes = static_cast<int32_t>(stat.m_uncomp_size);
    }
    if (index < 0) return 0;
    return mz_zip_reader_extract_to_mem(&zip, index, output, bytes, 0) ? bytes : -1;
}
