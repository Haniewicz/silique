#ifndef RUNNER_CLIPBOARD_IMAGE_H_
#define RUNNER_CLIPBOARD_IMAGE_H_

// Pure image helpers for the Windows image clipboard channel.
//
// This header deliberately depends only on the C++ standard library so the
// PNG framing and DIB-to-BMP header logic can be compiled and exercised on any
// host. The Win32 clipboard plumbing lives in flutter_window.cpp.

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace silique::clipboard {

inline constexpr std::size_t kMaxImageBytes = 10u * 1024u * 1024u;
inline constexpr std::uint64_t kMaxImagePixels = 16u * 1024u * 1024u;

struct PngInfo {
  std::uint64_t width = 0;
  std::uint64_t height = 0;
  // Number of bytes from the PNG signature through the IEND chunk.
  std::size_t length = 0;
};

inline std::uint32_t ReadU32Le(const std::uint8_t* p) {
  return static_cast<std::uint32_t>(p[0]) |
         (static_cast<std::uint32_t>(p[1]) << 8) |
         (static_cast<std::uint32_t>(p[2]) << 16) |
         (static_cast<std::uint32_t>(p[3]) << 24);
}

inline std::uint16_t ReadU16Le(const std::uint8_t* p) {
  return static_cast<std::uint16_t>(
      static_cast<std::uint16_t>(p[0]) |
      static_cast<std::uint16_t>(static_cast<std::uint16_t>(p[1]) << 8));
}

inline std::uint32_t ReadU32Be(const std::uint8_t* p) {
  return (static_cast<std::uint32_t>(p[0]) << 24) |
         (static_cast<std::uint32_t>(p[1]) << 16) |
         (static_cast<std::uint32_t>(p[2]) << 8) |
         static_cast<std::uint32_t>(p[3]);
}

inline void WriteU32Le(std::uint8_t* p, std::uint32_t value) {
  p[0] = static_cast<std::uint8_t>(value & 0xffu);
  p[1] = static_cast<std::uint8_t>((value >> 8) & 0xffu);
  p[2] = static_cast<std::uint8_t>((value >> 16) & 0xffu);
  p[3] = static_cast<std::uint8_t>((value >> 24) & 0xffu);
}

// Validates the PNG signature, the first (IHDR) chunk, and the chunk framing
// through IEND. Fills |info| with dimensions and the exact image byte length.
// It does not enforce the byte/pixel limits; callers do that with
// PngWithinLimits().
inline bool ParsePng(const std::uint8_t* data, std::size_t size,
                     PngInfo* info) {
  if (data == nullptr || info == nullptr) {
    return false;
  }
  static constexpr std::uint8_t kSignature[8] = {0x89, 0x50, 0x4e, 0x47,
                                                 0x0d, 0x0a, 0x1a, 0x0a};
  if (size < sizeof(kSignature) ||
      std::memcmp(data, kSignature, sizeof(kSignature)) != 0) {
    return false;
  }
  PngInfo parsed;
  std::size_t pos = sizeof(kSignature);
  bool first_chunk = true;
  while (size - pos >= 12) {
    const std::uint32_t chunk_length = ReadU32Be(data + pos);
    const std::size_t chunk_size = static_cast<std::size_t>(chunk_length);
    if (chunk_size > size - pos - 12) {
      return false;
    }
    const std::uint8_t* type = data + pos + 4;
    if (first_chunk) {
      if (chunk_length != 13 || std::memcmp(type, "IHDR", 4) != 0) {
        return false;
      }
      parsed.width = ReadU32Be(data + pos + 8);
      parsed.height = ReadU32Be(data + pos + 12);
      if (parsed.width == 0 || parsed.height == 0) {
        return false;
      }
      first_chunk = false;
    }
    pos += 12 + chunk_size;
    if (std::memcmp(type, "IEND", 4) == 0) {
      if (chunk_length != 0) {
        return false;
      }
      parsed.length = pos;
      *info = parsed;
      return true;
    }
  }
  return false;
}

inline bool PngWithinLimits(const PngInfo& info) {
  return info.width > 0 && info.height > 0 &&
         info.width <= kMaxImagePixels && info.height <= kMaxImagePixels &&
         info.width * info.height <= kMaxImagePixels && info.length > 0 &&
         info.length <= kMaxImageBytes;
}

// Converts a clipboard CF_DIB/CF_DIBV5 payload into a self-contained BMP file
// (BITMAPFILEHEADER followed by the unmodified DIB bytes). The BMP is returned
// as image/bmp by the `read` method; Flutter's decoder accepts it and the Dart
// side re-encodes it when the image is stored.
//
// Supported DIB layouts: BITMAPINFOHEADER (40), BITMAPV2/V3/V4/V5 headers with
// inline masks, BI_RGB, BI_BITFIELDS and BI_ALPHABITFIELDS, palettes for 1/4/8
// bpp, and 16/24/32 bpp pixels. JPEG/PNG-compressed DIBs are rejected.
inline bool BuildBmpFromDib(const std::uint8_t* dib, std::size_t dib_size,
                            std::vector<std::uint8_t>* bmp) {
  if (dib == nullptr || bmp == nullptr || dib_size < 40) {
    return false;
  }
  const std::uint32_t header_size = ReadU32Le(dib);
  if (header_size < 40 || header_size > dib_size) {
    return false;
  }
  const std::int32_t raw_width = static_cast<std::int32_t>(ReadU32Le(dib + 4));
  const std::int32_t raw_height =
      static_cast<std::int32_t>(ReadU32Le(dib + 8));
  const std::uint16_t bit_count = ReadU16Le(dib + 14);
  const std::uint32_t compression = ReadU32Le(dib + 16);
  const std::uint32_t colors_used = ReadU32Le(dib + 32);
  if (raw_width <= 0 || raw_height == 0) {
    return false;
  }
  const std::uint64_t width = static_cast<std::uint64_t>(raw_width);
  const std::int64_t signed_height = raw_height;
  const std::uint64_t height = static_cast<std::uint64_t>(
      signed_height < 0 ? -signed_height : signed_height);
  if (width > kMaxImagePixels || height > kMaxImagePixels ||
      width * height > kMaxImagePixels) {
    return false;
  }
  if (bit_count != 1 && bit_count != 4 && bit_count != 8 &&
      bit_count != 16 && bit_count != 24 && bit_count != 32) {
    return false;
  }
  // BI_RGB = 0, BI_BITFIELDS = 3, BI_ALPHABITFIELDS = 6. BI_JPEG/BI_PNG and
  // unknown compression schemes are not BMP pixel layouts.
  if (compression != 0 && compression != 3 && compression != 6) {
    return false;
  }
  if (compression != 0 && header_size != 40 && header_size < 52) {
    // V2/V3/V4/V5 headers carry the masks inside the header; a header between
    // 40 and 52 bytes with bitfields has nowhere for them to live.
    return false;
  }
  std::uint64_t masks_size = 0;
  if (header_size == 40 && compression == 3) {
    masks_size = 12;
  } else if (header_size == 40 && compression == 6) {
    masks_size = 16;
  }
  std::uint64_t palette_entries = 0;
  if (colors_used != 0) {
    // A nonzero biClrUsed means the color table is present even for >8 bpp
    // (some encoders store an explicit DIB palette with 16/32 bpp pixels).
    palette_entries = static_cast<std::uint64_t>(colors_used);
  } else if (bit_count <= 8) {
    palette_entries = std::uint64_t{1} << bit_count;
  }
  const std::uint64_t pixel_offset =
      14u + static_cast<std::uint64_t>(header_size) + masks_size +
      palette_entries * 4u;
  if (pixel_offset > 14u + static_cast<std::uint64_t>(dib_size)) {
    return false;
  }
  const std::uint64_t total_size =
      14u + static_cast<std::uint64_t>(dib_size);
  if (total_size > kMaxImageBytes) {
    return false;
  }
  bmp->assign(static_cast<std::size_t>(total_size), std::uint8_t{0});
  (*bmp)[0] = static_cast<std::uint8_t>('B');
  (*bmp)[1] = static_cast<std::uint8_t>('M');
  WriteU32Le(bmp->data() + 2, static_cast<std::uint32_t>(total_size));
  WriteU32Le(bmp->data() + 10, static_cast<std::uint32_t>(pixel_offset));
  std::memcpy(bmp->data() + 14, dib, dib_size);
  return true;
}

}  // namespace silique::clipboard

#endif  // RUNNER_CLIPBOARD_IMAGE_H_
