// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Desktop bundle layout from libslic3r/PresetBundle.cpp.
// Only the two supported slots cross the review boundary. ZIP names never become disk paths.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <memory>
#include <set>
#include <string>
#include <vector>

#define NANOSVGRAST_IMPLEMENTATION
#include "nanosvg/nanosvgrast.h"
#undef NANOSVGRAST_IMPLEMENTATION

struct ipad_orca_bed_files {
    struct File {
        std::string option, extension, bytes;
    };
    std::vector<File> items;
    size_t total = 0;
};

ipad_orca_bed_files *ipad_orca_bed_files_new() { return new (std::nothrow) ipad_orca_bed_files; }
void ipad_orca_bed_files_free(ipad_orca_bed_files *files) { delete files; }

namespace ipad_profiles {
constexpr size_t max_bed_bytes = 16 * 1024 * 1024;
constexpr size_t max_svg_bytes = 2 * 1024 * 1024;
constexpr size_t max_triangles = 300000;
using Members = std::map<std::string, mz_uint>;

inline std::string bed_extension(const std::string &key, const std::string &member)
{
    const auto slash = member.find('/', 4);
    require(member.compare(0, 4, "bed/") == 0 && slash != std::string::npos && slash > 4 &&
            member.find_first_not_of("0123456789", 4) == slash, "Invalid bed asset directory.");
    const auto file = member.substr(slash + 1);
    if (key == "bed_custom_model" && file.compare(0, 5, "model") == 0 && file.size() == 9 &&
        boost::iends_with(file, ".stl")) return ".stl";
    if (key == "bed_custom_texture" && file.compare(0, 7, "texture") == 0 && file.size() == 11) {
        if (boost::iends_with(file, ".png")) return ".png";
        if (boost::iends_with(file, ".svg")) return ".svg";
    }
    throw std::runtime_error("Unsupported bed asset: " + member);
}

inline uint32_t big32(const char *p)
{
    const auto *b = reinterpret_cast<const unsigned char *>(p);
    return uint32_t(b[0]) << 24 | uint32_t(b[1]) << 16 | uint32_t(b[2]) << 8 | b[3];
}

inline void check_png(const std::string &data)
{
    require(data.size() >= 45 && !std::memcmp(data.data(), "\x89PNG\r\n\x1a\n", 8), "Invalid bed PNG.");
    bool image = false;
    for (size_t pos = 8; pos + 12 <= data.size();) {
        const size_t size = big32(data.data() + pos);
        require(size <= data.size() - pos - 12, "Truncated PNG chunk.");
        const char *type = data.data() + pos + 4;
        require(mz_crc32(0, reinterpret_cast<const unsigned char *>(type), size + 4) == big32(type + 4 + size),
                "Damaged PNG chunk.");
        if (pos == 8) {
            require(size == 13 && !std::memcmp(type, "IHDR", 4), "Missing PNG header.");
            const uint64_t w = big32(type + 4), h = big32(type + 8);
            require(w && h && w <= 16384 && h <= 16384 && w*h <= 33554432, "Unsupported bed texture dimensions.");
        }
        pos += size + 12;
        if (!std::memcmp(type, "IDAT", 4) && size) image = true;
        if (!std::memcmp(type, "IEND", 4) && !size && image && pos == data.size()) return;
    }
    throw std::runtime_error("Incomplete bed PNG.");
}

inline Slic3r::NSVGimage_ptr bed_svg(const std::string &data)
{
    require(data.size() <= max_svg_bytes && data.find('\0') == std::string::npos, "Invalid bed SVG size.");
    auto svg = Slic3r::nsvgParse(data, "px", 96);
    require(svg && svg->shapes && std::isfinite(svg->width) && std::isfinite(svg->height) &&
            svg->width >= 0.01f && svg->height >= 0.01f, "Invalid or empty bed SVG.");
    return svg;
}

inline void read_model(const std::string &path, Slic3r::TriangleMesh &mesh)
{
    require(files::file_size(path) <= max_bed_bytes && mesh.ReadSTLFile(path.c_str(), false) &&
            !mesh.empty() && mesh.its.indices.size() <= max_triangles, "Invalid or oversized bed STL.");
    for (const auto &v : mesh.its.vertices)
        require(v.allFinite() && v.cwiseAbs().maxCoeff() <= 100000.f, "Invalid coordinates in bed STL.");
}

inline Json review_bed(ipad_orca_bed_files &review, mz_zip_archive &zip, const Members &members,
                       const Json &slots, std::map<std::string, size_t> &read)
{
    require(slots.is_object(), "Invalid printer asset map.");
    auto list = Json::array();
    for (auto it = slots.begin(); it != slots.end(); ++it) {
        const auto &key = it.key();
        auto member = it.value().get<std::string>();
        std::replace(member.begin(), member.end(), '\\', '/');
        const auto extension = bed_extension(key, member);
        require(members.count(member), "Missing printer asset: " + member);
        if (!read.count(member)) {
            const auto idx = members.at(member);
            mz_zip_archive_file_stat stat{};
            require(mz_zip_reader_file_stat(&zip, idx, &stat) && stat.m_uncomp_size &&
                    stat.m_uncomp_size <= (extension == ".svg" ? max_svg_bytes : max_bed_bytes) &&
                    stat.m_uncomp_size <= 2 * max_bed_bytes - review.total, "Bed asset exceeds the import budget.");
            std::string data(stat.m_uncomp_size, '\0');
            require(mz_zip_reader_extract_to_mem(&zip, idx, data.data(), data.size(), 0), "Damaged bed asset.");
            if (extension == ".png") check_png(data);
            if (extension == ".svg") bed_svg(data);
            read.emplace(member, review.items.size());
            review.total += data.size();
            review.items.push_back({key, extension, std::move(data)});
        }
        const auto index = read.at(member);
        list.push_back({{"index", index}, {"option", key}, {"member", member}, {"bytes", review.items[index].bytes.size()}});
    }
    return list;
}
} // namespace ipad_profiles

// Packed xyz triangles in the viewer's centered, y-up frame. As in desktop Bed3D,
// the model origin is the bed center. This never enters the printable scene.
orca_result ipad_orca_bed_mesh(const char *path, orca_owned_string *out)
{
    return orcapad_guard("bed model", [&]() -> orca_result {
        using namespace ipad_profiles;
        require(path && out, "Missing bed model.");
        Slic3r::TriangleMesh mesh;
        read_model(path, mesh);
        // Keep the desktop offset for correctly positioned beds. A raised custom
        // STL must never obscure the texture, grid or the first toolpath layer.
        const float offset = std::max(0.45f, float(mesh.bounding_box().max.z()) + 0.2f);
        const size_t length = mesh.its.indices.size() * 9 * sizeof(float);
        auto *data = static_cast<float *>(std::malloc(length));
        if (!data) throw std::bad_alloc();
        auto *p = data;
        for (const auto &triangle : mesh.its.indices)
            for (int j = 0; j < 3; ++j) {
                const auto &v = mesh.its.vertices[triangle[j]];
                *p++ = v.x(); *p++ = v.z() - offset; *p++ = -v.y();
            }
        out->data = reinterpret_cast<char *>(data);
        out->length = length;
        return orcapad_ok();
    });
}

orca_result ipad_orca_bed_svg(const char *path, orca_owned_string *out, uint32_t *width, uint32_t *height)
{
    return orcapad_guard("bed texture", [&]() -> orca_result {
        using namespace ipad_profiles;
        require(path && out && width && height && files::file_size(path) <= max_svg_bytes, "Invalid SVG texture.");
        std::ifstream input(path, std::ios::binary);
        auto svg = bed_svg(std::string(std::istreambuf_iterator<char>(input), {}));
        std::unique_ptr<NSVGrasterizer, decltype(&nsvgDeleteRasterizer)> raster(nsvgCreateRasterizer(), nsvgDeleteRasterizer);
        if (!raster) throw std::bad_alloc();
        const float scale = 1536.f / std::max(svg->width, svg->height);
        *width = std::max(1u, uint32_t(std::round(svg->width * scale)));
        *height = std::max(1u, uint32_t(std::round(svg->height * scale)));
        const size_t length = *width * *height * 4;
        auto *data = static_cast<unsigned char *>(std::malloc(length));
        if (!data) throw std::bad_alloc();
        nsvgRasterize(raster.get(), svg.get(), 0, 0, scale, data, *width, *height, *width * 4);
        out->data = reinterpret_cast<char *>(data);
        out->length = length;
        return orcapad_ok();
    });
}
