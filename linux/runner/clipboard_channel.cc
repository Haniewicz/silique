// Native image clipboard channel for the Silique Linux runners.
//
// This one source file is compiled by both the GTK3 runner (linux/) and the
// GTK4 runner (linux-gtk4/). The public Flutter embedder API is shared; only
// the clipboard/imaging calls differ behind GTK_MAJOR_VERSION.
//
// Contract (see docs/desktop-clipboard.md):
//
//   silique.notes/clipboard
//     read        -> {} when the clipboard has no image
//                    {media: [{bytes, mimeType}], hasUnsupportedMedia: false}
//                    {media: [], hasUnsupportedMedia: true} when an image is
//                    present but cannot be read within the limits
//     writeImage  -> args {bytes: Uint8List, mimeType: "image/png"}; null
//
// The clipboard is only touched by an explicit Dart call. Image bytes are
// never written to disk and never logged.

#include "clipboard_channel.h"

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <gtk/gtk.h>
#if GTK_MAJOR_VERSION < 4
#include <gdk-pixbuf/gdk-pixbuf.h>
#endif

#include <cstdint>
#include <cstring>

namespace {

constexpr gchar kChannelName[] = "silique.notes/clipboard";
constexpr gsize kMaxImageBytes = 10u * 1024u * 1024u;
constexpr gint64 kMaxImagePixels = 16 * 1024 * 1024;
// 8-byte PNG signature.
constexpr guint8 kPngSignature[] = {0x89, 0x50, 0x4e, 0x47,
                                    0x0d, 0x0a, 0x1a, 0x0a};

bool IsPngSignature(const guint8* data, gsize size) {
  return data != nullptr && size >= sizeof(kPngSignature) &&
         std::memcmp(data, kPngSignature, sizeof(kPngSignature)) == 0;
}

// Validates the PNG signature and the first (IHDR) chunk and returns the
// dimensions. The rest of the stream is validated by the platform decoder
// before anything is written to the clipboard.
bool PngDimensions(const guint8* data, gsize size, gint64* width,
                   gint64* height) {
  if (!IsPngSignature(data, size) || size < 24) {
    return false;
  }
  // The first chunk must be a 13-byte IHDR chunk.
  if (data[8] != 0 || data[9] != 0 || data[10] != 0 || data[11] != 13 ||
      std::memcmp(data + 12, "IHDR", 4) != 0) {
    return false;
  }
  const guint32 w = (static_cast<guint32>(data[16]) << 24) |
                    (static_cast<guint32>(data[17]) << 16) |
                    (static_cast<guint32>(data[18]) << 8) |
                    static_cast<guint32>(data[19]);
  const guint32 h = (static_cast<guint32>(data[20]) << 24) |
                    (static_cast<guint32>(data[21]) << 16) |
                    (static_cast<guint32>(data[22]) << 8) |
                    static_cast<guint32>(data[23]);
  if (w == 0 || h == 0) {
    return false;
  }
  *width = static_cast<gint64>(w);
  *height = static_cast<gint64>(h);
  return true;
}

// Checks the 16 megapixel limit after both dimensions are known to be small
// enough for the multiplication not to overflow.
bool PngPixelsAllowed(gint64 width, gint64 height) {
  return width > 0 && height > 0 && width <= kMaxImagePixels &&
         height <= kMaxImagePixels && width * height <= kMaxImagePixels;
}

// Builds the read result for one PNG image.
FlValue* NewPngResult(const guint8* data, gsize size) {
  g_autoptr(FlValue) result = fl_value_new_map();
  g_autoptr(FlValue) media = fl_value_new_list();
  g_autoptr(FlValue) item = fl_value_new_map();
  fl_value_set_string_take(item, "bytes", fl_value_new_uint8_list(data, size));
  fl_value_set_string_take(item, "mimeType", fl_value_new_string("image/png"));
  fl_value_append_take(media, g_steal_pointer(&item));
  fl_value_set_string_take(result, "media", g_steal_pointer(&media));
  fl_value_set_string_take(result, "hasUnsupportedMedia",
                           fl_value_new_bool(false));
  return g_steal_pointer(&result);
}

// An image is present but unreadable, invalid, or over the limits. The Dart
// side must not fall back to a textual representation in this case.
FlValue* NewUnsupportedResult() {
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, "media", fl_value_new_list());
  fl_value_set_string_take(result, "hasUnsupportedMedia",
                           fl_value_new_bool(true));
  return g_steal_pointer(&result);
}

// No image on the clipboard. An empty map lets Dart use the text clipboard.
FlValue* NewEmptyResult() { return fl_value_new_map(); }

void RespondValue(FlMethodCall* call, FlValue* value) {
  // fl_method_call_respond_success() references the value, so release our
  // reference once the response has been created.
  g_autoptr(FlValue) owned = value;
  fl_method_call_respond_success(call, owned, nullptr);
}

void RespondNull(FlMethodCall* call) {
  fl_method_call_respond_success(call, nullptr, nullptr);
}

void RespondError(FlMethodCall* call, const gchar* code, const gchar* message) {
  fl_method_call_respond_error(call, code, message, nullptr, nullptr);
}

// Shared argument validation for writeImage. Responds with a method error and
// returns false when the arguments are unusable. The returned bytes point into
// the FlMethodCall arguments, which stay alive while the handler runs.
bool ReadPngArgument(FlMethodCall* call, const guint8** data, gsize* size) {
  FlValue* args = fl_method_call_get_args(call);
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    RespondError(call, "invalid_arguments",
                 "Expected a map with bytes and mimeType.");
    return false;
  }
  FlValue* mime = fl_value_lookup_string(args, "mimeType");
  if (mime == nullptr || fl_value_get_type(mime) != FL_VALUE_TYPE_STRING) {
    RespondError(call, "invalid_arguments",
                 "Expected a map with bytes and mimeType.");
    return false;
  }
  if (g_strcmp0(fl_value_get_string(mime), "image/png") != 0) {
    RespondError(call, "unsupported_mime", "Only image/png can be written.");
    return false;
  }
  FlValue* bytes = fl_value_lookup_string(args, "bytes");
  if (bytes == nullptr ||
      fl_value_get_type(bytes) != FL_VALUE_TYPE_UINT8_LIST) {
    RespondError(call, "invalid_arguments", "Missing PNG bytes.");
    return false;
  }
  const guint8* value = fl_value_get_uint8_list(bytes);
  const gsize length = fl_value_get_length(bytes);
  if (value == nullptr || length == 0) {
    RespondError(call, "invalid_image", "The clipboard image must be a PNG.");
    return false;
  }
  if (length > kMaxImageBytes) {
    RespondError(call, "too_large", "The image exceeds the 10 MiB limit.");
    return false;
  }
  gint64 width = 0;
  gint64 height = 0;
  if (!PngDimensions(value, length, &width, &height)) {
    RespondError(call, "invalid_image", "The clipboard image must be a PNG.");
    return false;
  }
  if (!PngPixelsAllowed(width, height)) {
    RespondError(call, "too_large",
                 "The image exceeds the 16 megapixel limit.");
    return false;
  }
  *data = value;
  *size = length;
  return true;
}

#if GTK_MAJOR_VERSION >= 4

struct ReadRequest {
  FlMethodCall* call;       // owned
  GdkClipboard* clipboard;  // owned
};

void ReadTextureCallback(GObject* source, GAsyncResult* result,
                         gpointer user_data) {
  ReadRequest* request = static_cast<ReadRequest*>(user_data);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GdkTexture) texture = gdk_clipboard_read_texture_finish(
      GDK_CLIPBOARD(source), result, &error);
  if (texture == nullptr) {
    // Formats advertised an image, but GTK could not decode/provide it.
    RespondValue(request->call, NewUnsupportedResult());
  } else {
    const gint width = gdk_texture_get_width(texture);
    const gint height = gdk_texture_get_height(texture);
    g_autoptr(GBytes) png = nullptr;
    if (PngPixelsAllowed(width, height)) {
      png = gdk_texture_save_to_png_bytes(texture);
    }
    gsize size = 0;
    const guint8* data =
        png != nullptr
            ? static_cast<const guint8*>(g_bytes_get_data(png, &size))
            : nullptr;
    if (data == nullptr || size == 0 || size > kMaxImageBytes ||
        !IsPngSignature(data, size)) {
      RespondValue(request->call, NewUnsupportedResult());
    } else {
      RespondValue(request->call, NewPngResult(data, size));
    }
  }
  g_object_unref(request->call);
  g_object_unref(request->clipboard);
  g_free(request);
}

void HandleRead(GdkClipboard* clipboard, FlMethodCall* call) {
  gboolean has_image = FALSE;
  GdkContentFormats* formats = gdk_clipboard_get_formats(clipboard);
  if (formats != nullptr) {
    if (gdk_content_formats_contain_gtype(formats, GDK_TYPE_TEXTURE)) {
      has_image = TRUE;
    }
    gsize n_mime_types = 0;
    const gchar* const* mime_types =
        gdk_content_formats_get_mime_types(formats, &n_mime_types);
    for (gsize i = 0; mime_types != nullptr && i < n_mime_types; ++i) {
      if (mime_types[i] != nullptr && g_str_has_prefix(mime_types[i], "image/")) {
        has_image = TRUE;
        break;
      }
    }
  }
  if (!has_image) {
    RespondValue(call, NewEmptyResult());
    return;
  }

  ReadRequest* request = g_new0(ReadRequest, 1);
  request->call = FL_METHOD_CALL(g_object_ref(call));
  request->clipboard = GDK_CLIPBOARD(g_object_ref(clipboard));
  gdk_clipboard_read_texture_async(clipboard, nullptr, ReadTextureCallback,
                                   request);
}

void HandleWrite(GdkClipboard* clipboard, FlMethodCall* call) {
  const guint8* data = nullptr;
  gsize size = 0;
  if (!ReadPngArgument(call, &data, &size)) {
    return;
  }
  // Decode before writing: this validates the complete PNG stream and gives
  // GTK a texture it can serialize as image/png, image/tiff, and image/jpeg
  // for consumers that do not understand image/png.
  g_autoptr(GBytes) png_bytes = g_bytes_new(data, size);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GdkTexture) texture =
      gdk_texture_new_from_bytes(png_bytes, &error);
  if (texture == nullptr) {
    RespondError(call, "invalid_image", "The clipboard image must be a PNG.");
    return;
  }
  // PngDimensions() already checked the header; the decoded texture is
  // authoritative.
  if (!PngPixelsAllowed(gdk_texture_get_width(texture),
                        gdk_texture_get_height(texture))) {
    RespondError(call, "too_large",
                 "The image exceeds the 16 megapixel limit.");
    return;
  }
  gdk_clipboard_set_texture(clipboard, texture);
  RespondNull(call);
}

void MethodCall(FlMethodChannel*, FlMethodCall* call, gpointer user_data) {
  GdkClipboard* clipboard = GDK_CLIPBOARD(user_data);
  if (clipboard == nullptr) {
    RespondError(call, "clipboard_unavailable",
                 "The system clipboard is unavailable.");
    return;
  }
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "read") == 0) {
    HandleRead(clipboard, call);
  } else if (g_strcmp0(method, "writeImage") == 0) {
    HandleWrite(clipboard, call);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

#else  // GTK3

GtkClipboard* GetClipboard() {
  return gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
}

void HandleRead(FlMethodCall* call) {
  GtkClipboard* clipboard = GetClipboard();
  if (clipboard == nullptr) {
    RespondValue(call, NewEmptyResult());
    return;
  }

  // Inspect the advertised targets first so a text-only clipboard never waits
  // for an image request. Any `image/*` target means the clipboard carries an
  // image even if GdkPixbuf cannot decode that particular format.
  gboolean has_image_target = FALSE;
  gboolean targets_known = FALSE;
  GdkAtom* targets = nullptr;
  gint n_targets = 0;
  if (gtk_clipboard_wait_for_targets(clipboard, &targets, &n_targets)) {
    targets_known = TRUE;
    for (gint i = 0; i < n_targets; ++i) {
      g_autofree gchar* name = gdk_atom_name(targets[i]);
      if (name != nullptr && g_str_has_prefix(name, "image/")) {
        has_image_target = TRUE;
        break;
      }
    }
  }
  g_free(targets);
  if (targets_known && !has_image_target) {
    RespondValue(call, NewEmptyResult());
    return;
  }

  g_autoptr(GdkPixbuf) pixbuf = gtk_clipboard_wait_for_image(clipboard);
  if (pixbuf == nullptr) {
    if (has_image_target) {
      RespondValue(call, NewUnsupportedResult());
    } else {
      // Target discovery itself failed; treat the clipboard as text-only.
      RespondValue(call, NewEmptyResult());
    }
    return;
  }

  const gint width = gdk_pixbuf_get_width(pixbuf);
  const gint height = gdk_pixbuf_get_height(pixbuf);
  if (!PngPixelsAllowed(width, height)) {
    RespondValue(call, NewUnsupportedResult());
    return;
  }

  g_autofree gchar* buffer = nullptr;
  gsize buffer_size = 0;
  g_autoptr(GError) error = nullptr;
  if (!gdk_pixbuf_save_to_bufferv(pixbuf, &buffer, &buffer_size, "png",
                                  nullptr, nullptr, &error)) {
    RespondValue(call, NewUnsupportedResult());
    return;
  }
  const guint8* data = reinterpret_cast<const guint8*>(buffer);
  if (data == nullptr || buffer_size == 0 || buffer_size > kMaxImageBytes ||
      !IsPngSignature(data, buffer_size)) {
    RespondValue(call, NewUnsupportedResult());
    return;
  }
  RespondValue(call, NewPngResult(data, buffer_size));
}

void HandleWrite(FlMethodCall* call) {
  const guint8* data = nullptr;
  gsize size = 0;
  if (!ReadPngArgument(call, &data, &size)) {
    return;
  }
  GtkClipboard* clipboard = GetClipboard();
  if (clipboard == nullptr) {
    RespondError(call, "clipboard_unavailable",
                 "The system clipboard is unavailable.");
    return;
  }
  // Decode before writing: this validates the complete PNG stream and lets
  // GtkClipboard publish the image for every format GdkPixbuf can produce.
  g_autoptr(GInputStream) stream = g_memory_input_stream_new_from_data(
      data, static_cast<gssize>(size), nullptr);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GdkPixbuf) pixbuf =
      gdk_pixbuf_new_from_stream(stream, nullptr, &error);
  if (pixbuf == nullptr) {
    RespondError(call, "invalid_image", "The clipboard image must be a PNG.");
    return;
  }
  if (!PngPixelsAllowed(gdk_pixbuf_get_width(pixbuf),
                        gdk_pixbuf_get_height(pixbuf))) {
    RespondError(call, "too_large",
                 "The image exceeds the 16 megapixel limit.");
    return;
  }
  // gtk_clipboard_set_image() takes its own reference to the pixbuf.
  gtk_clipboard_set_image(clipboard, pixbuf);
  RespondNull(call);
}

void MethodCall(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* method = fl_method_call_get_name(call);
  if (g_strcmp0(method, "read") == 0) {
    HandleRead(call);
  } else if (g_strcmp0(method, "writeImage") == 0) {
    HandleWrite(call);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

#endif  // GTK_MAJOR_VERSION >= 4

}  // namespace

void silique_clipboard_channel_register(FlView* view) {
  if (view == nullptr) {
    return;
  }
  FlEngine* engine = fl_view_get_engine(view);
  if (engine == nullptr) {
    return;
  }
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  if (messenger == nullptr) {
    return;
  }
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      messenger, kChannelName, FL_METHOD_CODEC(codec));
  if (channel == nullptr) {
    return;
  }
#if GTK_MAJOR_VERSION >= 4
  GdkClipboard* clipboard = gtk_widget_get_clipboard(GTK_WIDGET(view));
  if (clipboard != nullptr) {
    // Keep the clipboard alive for as long as the channel (i.e. the engine).
    fl_method_channel_set_method_call_handler(
        channel, MethodCall, g_object_ref(clipboard), g_object_unref);
  } else {
    fl_method_channel_set_method_call_handler(channel, MethodCall, nullptr,
                                               nullptr);
  }
#else
  fl_method_channel_set_method_call_handler(channel, MethodCall, nullptr,
                                             nullptr);
#endif
  // The binary messenger holds its own reference to the channel; our
  // reference is released by g_autoptr at the end of this function.
}
