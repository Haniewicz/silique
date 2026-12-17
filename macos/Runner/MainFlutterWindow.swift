import Cocoa
import FlutterMacOS
import Security

// BEGIN native language helper
/// App-owned copy only. Do not override AppleLanguages: Cocoa/Keychain/Sparkle
/// own their dialogs and localization; credential identifiers remain unchanged.
enum SiliqueLanguage {
  static let preferenceKey = "silique.interfaceLanguage"

  @discardableResult
  static func setLanguage(_ code: String) -> Bool {
    guard code == "en" || code == "pl" else { return false }
    UserDefaults.standard.set(code, forKey: preferenceKey)
    return true
  }

  static func text(_ english: String, _ polish: String) -> String {
    // Missing/invalid preferences intentionally default to English, not the OS.
    return UserDefaults.standard.string(forKey: preferenceKey) == "pl" ? polish : english
  }
}
// END native language helper

// BEGIN native image clipboard helper
/// Native image clipboard (`silique.notes/clipboard`).
///
/// `read` is only called by an explicit paste and `writeImage` only by an
/// explicit image copy. Nothing here reads the pasteboard in the background,
/// writes image data to disk, or logs image content.
enum SiliqueImageClipboard {
  static let maxBytes = 10 * 1024 * 1024
  static let maxPixels = 16 * 1024 * 1024
  private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]

  private struct PngInfo {
    let width: Int
    let height: Int
  }

  /// Validates the PNG signature and first (IHDR) chunk.
  private static func pngInfo(_ data: Data) -> PngInfo? {
    let bytes = [UInt8](data.prefix(24))
    guard bytes.count == 24, Array(bytes.prefix(8)) == pngSignature else { return nil }
    // The first chunk must be the 13-byte IHDR chunk.
    guard bytes[8] == 0, bytes[9] == 0, bytes[10] == 0, bytes[11] == 13,
      bytes[12] == 0x49, bytes[13] == 0x48, bytes[14] == 0x44, bytes[15] == 0x52
    else { return nil }
    func bigEndian(_ offset: Int) -> Int {
      (Int(bytes[offset]) << 24) | (Int(bytes[offset + 1]) << 16)
        | (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
    }
    let width = bigEndian(16)
    let height = bigEndian(20)
    guard width > 0, height > 0 else { return nil }
    return PngInfo(width: width, height: height)
  }

  private static func pixelsAllowed(_ width: Int, _ height: Int) -> Bool {
    width > 0 && height > 0 && width <= maxPixels && height <= maxPixels
      && width * height <= maxPixels
  }

  private static func pngWithinLimits(_ data: Data) -> Data? {
    guard data.count > 0, data.count <= maxBytes, let info = pngInfo(data),
      pixelsAllowed(info.width, info.height)
    else { return nil }
    return data
  }

  /// Converts PNG/TIFF bytes held by NSBitmapImageRep into a bounded PNG.
  private static func pngFromBitmap(_ data: Data) -> Data? {
    guard let bitmap = NSBitmapImageRep(data: data),
      pixelsAllowed(bitmap.pixelsWide, bitmap.pixelsHigh),
      let png = bitmap.representation(using: .png, properties: [:])
    else { return nil }
    return pngWithinLimits(png)
  }

  private static func pngFromImage(_ image: NSImage) -> Data? {
    for representation in image.representations {
      if representation.pixelsWide > 0, representation.pixelsHigh > 0,
        !pixelsAllowed(representation.pixelsWide, representation.pixelsHigh)
      {
        return nil
      }
    }
    guard let tiff = image.tiffRepresentation else { return nil }
    return pngFromBitmap(tiff)
  }

  private static func hasImageType(_ pasteboard: NSPasteboard) -> Bool {
    let imageTypes = Set(NSImage.imageTypes)
    return (pasteboard.types ?? []).contains { imageTypes.contains($0.rawValue) }
  }

  private static func mediaResult(_ png: Data) -> [String: Any] {
    let item: [String: Any] = [
      "bytes": FlutterStandardTypedData(bytes: png),
      "mimeType": "image/png",
    ]
    return ["media": [item], "hasUnsupportedMedia": false]
  }

  private static func unsupportedResult() -> [String: Any] {
    let media: [[String: Any]] = []
    return ["media": media, "hasUnsupportedMedia": true]
  }

  /// Returns the `read` map: empty when there is no image, media on success, or
  /// `hasUnsupportedMedia: true` when an image cannot be converted within limits.
  static func read() -> [String: Any] {
    let pasteboard = NSPasteboard.general
    let pngData = pasteboard.data(forType: .png)
    if let pngData = pngData, let png = pngWithinLimits(pngData) {
      return mediaResult(png)
    }
    let tiffData = pasteboard.data(forType: .tiff)
    if let tiffData = tiffData, let png = pngFromBitmap(tiffData) {
      return mediaResult(png)
    }
    if let image = NSImage(pasteboard: pasteboard), let png = pngFromImage(image) {
      return mediaResult(png)
    }
    if pngData != nil || tiffData != nil || hasImageType(pasteboard) {
      return unsupportedResult()
    }
    // No image: Dart falls back to its own text clipboard read.
    return [:]
  }

  /// Writes the PNG to the pasteboard. Returns an error code, or nil on success.
  static func write(_ data: Data) -> String? {
    guard data.count > 0 else { return "invalid_image" }
    guard data.count <= maxBytes else { return "too_large" }
    guard let info = pngInfo(data) else { return "invalid_image" }
    guard pixelsAllowed(info.width, info.height) else { return "too_large" }
    let pasteboard = NSPasteboard.general
    _ = pasteboard.clearContents()
    guard pasteboard.setData(data, forType: .png) else { return "clipboard_unavailable" }
    // A second representation for applications that request TIFF instead of
    // PNG. Best effort: the PNG representation above is the contract.
    if let bitmap = NSBitmapImageRep(data: data),
      pixelsAllowed(bitmap.pixelsWide, bitmap.pixelsHigh),
      let tiff = bitmap.representation(using: .tiff, properties: [:])
    {
      _ = pasteboard.setData(tiff, forType: .tiff)
    }
    return nil
  }

  /// Localized message for a `write` error code.
  static func errorMessage(_ code: String) -> String {
    switch code {
    case "too_large":
      return SiliqueLanguage.text(
        "The image is too large to copy (limit: 10 MiB and 16 megapixels).",
        "Obraz jest za duży do skopiowania (limit: 10 MiB i 16 megapikseli).")
    case "clipboard_unavailable":
      return SiliqueLanguage.text(
        "Could not write the image to the system clipboard.",
        "Nie udało się zapisać obrazu do schowka systemowego.")
    default:
      return SiliqueLanguage.text(
        "The image is not a valid PNG.", "Obraz nie jest prawidłowym plikiem PNG.")
    }
  }
}
// END native image clipboard helper

class MainFlutterWindow: NSWindow {
  private var storageURLs: [URL] = []
  private var updater: SiliqueUpdater?
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    updater = SiliqueUpdater(messenger: flutterViewController.engine.binaryMessenger)

    let languageChannel = FlutterMethodChannel(
      name: "silique/language", binaryMessenger: flutterViewController.engine.binaryMessenger)
    languageChannel.setMethodCallHandler { call, result in
      guard call.method == "setLanguage" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let code = arguments["languageCode"] as? String,
        SiliqueLanguage.setLanguage(code)
      else {
        result(FlutterError(code: "invalid_language",
          message: SiliqueLanguage.text("Choose English or Polish.", "Wybierz angielski lub polski."), details: nil))
        return
      }
      result(nil)
    }

    let storageChannel = FlutterMethodChannel(
      name: "silique.notes/storage", binaryMessenger: flutterViewController.engine.binaryMessenger)
    storageChannel.setMethodCallHandler { [weak self] call, result in
      do {
        var bookmarks = UserDefaults.standard.dictionary(forKey: "silique.storageBookmarks") as? [String: Data] ?? [:]
        if call.method == "remember", let path = call.arguments as? String {
          let url = URL(fileURLWithPath: path, isDirectory: true)
          bookmarks[path] = try url.bookmarkData(options: .withSecurityScope,
            includingResourceValuesForKeys: nil, relativeTo: nil)
          UserDefaults.standard.set(bookmarks, forKey: "silique.storageBookmarks")
        } else if call.method == "restore", let path = call.arguments as? String {
          guard let bookmark = bookmarks[path] else {
            throw NSError(domain: "SiliqueStorage", code: 2,
              userInfo: [NSLocalizedDescriptionKey: SiliqueLanguage.text(
                "Select the data folder again: \(path)", "Wybierz ponownie katalog danych: \(path)")])
          }
          var stale = false
          let url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
            relativeTo: nil, bookmarkDataIsStale: &stale)
          guard url.startAccessingSecurityScopedResource() else {
            throw NSError(domain: "SiliqueStorage", code: 1,
              userInfo: [NSLocalizedDescriptionKey: SiliqueLanguage.text(
                "Cannot access the data folder: \(path)", "Brak dostępu do katalogu danych: \(path)")])
          }
          self?.storageURLs.append(url)
          if stale {
            bookmarks[path] = try url.bookmarkData(options: .withSecurityScope,
              includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmarks, forKey: "silique.storageBookmarks")
          }
        } else {
          result(FlutterMethodNotImplemented)
          return
        }
        result(nil)
      } catch {
        result(FlutterError(code: "storage_access_failed", message: error.localizedDescription, details: nil))
      }
    }

    let keyWrites = FlutterMethodChannel(
      name: "silique.notes/keys", binaryMessenger: flutterViewController.engine.binaryMessenger)
    let keyQueue = DispatchQueue(label: "pl.silique.keychain-writes")
    keyWrites.setMethodCallHandler { call, result in
      if call.method == "listKeys" {
        keyQueue.async {
          // The file-based keychain rejects kSecMatchLimitAll together with
          // kSecReturnData (errSecParam/-50), so enumeration returns attributes
          // only and each account is read separately by the plugin.
          let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll,
            kSecUseDataProtectionKeychain: false,
          ]
          var reference: CFTypeRef?
          let status = SecItemCopyMatching(query as CFDictionary, &reference)
          if status == errSecItemNotFound {
            DispatchQueue.main.async { result([String]()) }
            return
          }
          guard status == errSecSuccess else {
            DispatchQueue.main.async {
              result(FlutterError(code: "keychain_list_failed",
                message: SiliqueLanguage.text("Could not read the list of keys (macOS \(status)).",
                  "Nie udało się odczytać listy kluczy (macOS \(status))."),
                details: nil))
            }
            return
          }
          let accounts = (reference as? [[CFString: Any]] ?? [])
            .compactMap { $0[kSecAttrAccount] as? String }
          DispatchQueue.main.async { result(accounts) }
        }
        return
      }
      if call.method == "relabelBundle" {
        keyQueue.async {
          // One-shot migration: avoid a second Keychain prompt after the first
          // consent. Once the label is migrated (flag persisted), never touch
          // the Keychain again for relabeling.
          if UserDefaults.standard.bool(forKey: "silique.keychainLabelMigrated") {
            DispatchQueue.main.async { result(nil) }
            return
          }
          // Migrate the existing entry's label in place. It never deletes or
          // recreates the item. The label is non-critical, so any failure
          // (e.g. errSecAuthFailed) still reports success.
          let labelQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "pl.novanotes.keys",
            kSecAttrAccount: "nova.keys.v1",
            kSecUseDataProtectionKeychain: false,
          ]
          let relabelStatus = SecItemUpdate(labelQuery as CFDictionary,
            [kSecAttrLabel: "Silique — klucze lokalne"] as CFDictionary)
          if relabelStatus == errSecSuccess {
            UserDefaults.standard.set(true, forKey: "silique.keychainLabelMigrated")
          }
          DispatchQueue.main.async { result(nil) }
        }
        return
      }
      guard call.method == "writeBundle",
        let arguments = call.arguments as? [String: Any],
        let value = arguments["value"] as? String,
        let data = value.data(using: .utf8)
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      // Legacy writes target the historical bundle account; a promoted bundle
      // ("silique.keys.v2") is written to that account instead. The service
      // identity stays `pl.novanotes.keys`.
      let targetAccount = (arguments["account"] as? String) ?? "nova.keys.v1"
      keyQueue.async {
        let query: [CFString: Any] = [
          kSecClass: kSecClassGenericPassword,
          kSecAttrService: "pl.novanotes.keys",
          kSecAttrAccount: targetAccount,
          kSecUseDataProtectionKeychain: false,
        ]
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
          var item = query
          item[kSecValueData] = data
          item[kSecAttrLabel] = "Silique — klucze lokalne"
          status = SecItemAdd(item as CFDictionary, nil)
        }
        // After a successful write, migrate the entry's label in place. This is
        // one-shot (guarded by the same flag as relabelBundle), idempotent, and
        // never deletes or recreates the item. The label is non-critical: a
        // failed relabel must not turn the write into an error.
        if status == errSecSuccess &&
          !UserDefaults.standard.bool(forKey: "silique.keychainLabelMigrated") {
          let relabelStatus = SecItemUpdate(query as CFDictionary,
            [kSecAttrLabel: "Silique — klucze lokalne"] as CFDictionary)
          if relabelStatus == errSecSuccess {
            UserDefaults.standard.set(true, forKey: "silique.keychainLabelMigrated")
          }
        }
        // Never delete a previous bundle on authorization or update failure.
        let finalStatus = status
        DispatchQueue.main.async {
          if finalStatus == errSecSuccess {
            result(nil)
          } else {
            result(FlutterError(code: "keychain_write_failed",
              message: SiliqueLanguage.text(
                "Could not save the keys (macOS \(finalStatus)). The existing entry was preserved.",
                "Nie udało się zapisać kluczy (macOS \(finalStatus)). Istniejący wpis zachowano."),
              details: nil))
          }
        }
      }
    }

    let clipboardChannel = FlutterMethodChannel(
      name: "silique.notes/clipboard", binaryMessenger: flutterViewController.engine.binaryMessenger)
    clipboardChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "read":
        result(SiliqueImageClipboard.read())
      case "writeImage":
        guard let arguments = call.arguments as? [String: Any] else {
          result(FlutterError(code: "invalid_arguments",
            message: SiliqueLanguage.text(
              "Expected PNG image bytes.", "Oczekiwano bajtów obrazu PNG."), details: nil))
          return
        }
        guard let mimeType = arguments["mimeType"] as? String else {
          result(FlutterError(code: "invalid_arguments",
            message: SiliqueLanguage.text(
              "Expected PNG image bytes.", "Oczekiwano bajtów obrazu PNG."), details: nil))
          return
        }
        guard mimeType == "image/png" else {
          result(FlutterError(code: "unsupported_mime",
            message: SiliqueLanguage.text(
              "Only PNG images can be copied.", "Można kopiować tylko obrazy PNG."), details: nil))
          return
        }
        // The standard codec delivers Uint8List as FlutterStandardTypedData;
        // accepting Data as well keeps the handler robust across codecs.
        let typed = arguments["bytes"] as? FlutterStandardTypedData
        let raw = arguments["bytes"] as? Data
        guard let data = typed?.data ?? raw else {
          result(FlutterError(code: "invalid_arguments",
            message: SiliqueLanguage.text(
              "Expected PNG image bytes.", "Oczekiwano bajtów obrazu PNG."), details: nil))
          return
        }
        if let failure = SiliqueImageClipboard.write(data) {
          result(FlutterError(code: failure,
            message: SiliqueImageClipboard.errorMessage(failure), details: nil))
        } else {
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
}
