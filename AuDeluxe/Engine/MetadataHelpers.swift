//
//  MetadataHelpers.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 8/16/25.
//

import Foundation

nonisolated func isPlayable(fileURL: URL, supportedExtensions: [String]) -> Bool {
    let lowercased = fileURL.lastPathComponent.lowercased()
    let extSet = Set(supportedExtensions.map { $0.lowercased() })
    let pathExt = (lowercased as NSString).pathExtension
    if !pathExt.isEmpty, extSet.contains(pathExt) {
        return true
    }
    if let dotIndex = lowercased.firstIndex(of: ".") {
        let prefix = String(lowercased[..<dotIndex])
        let remainder = lowercased[lowercased.index(after: dotIndex)...]
        if !remainder.isEmpty, extSet.contains(prefix) {
            return true
        }
    }
    return false
}

nonisolated func loadModuleData(from fileURL: URL) -> Data? {
    let maxModuleFileSize = 64 * 1_024 * 1_024
    guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
          values.isRegularFile == true,
          let fileSize = values.fileSize,
          fileSize >= 0,
          fileSize <= maxModuleFileSize,
          let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
          data.count <= maxModuleFileSize else {
        return nil
    }
    return data
}

nonisolated func getMetadata(for fileURL: URL, ratingKey: String, titleKey: String, artistKey: String) -> PlaylistItem? {
    guard let data = loadModuleData(from: fileURL) else { return nil }
    let modulePtr = data.withUnsafeBytes { buffer -> OpaquePointer? in
        guard let baseAddress = buffer.baseAddress else { return nil }
        return openmpt_module_create_from_memory2(baseAddress, buffer.count, nil, nil, nil, nil, nil, nil, nil)
    }
    guard let mod = modulePtr else { return nil }
    defer { openmpt_module_destroy(mod) }
    var metadataDict: [String: String] = [:]
    if let keysCString = openmpt_module_get_metadata_keys(mod) {
        let keysString = String(cString: keysCString)
        let keys = keysString.components(separatedBy: ";")
        openmpt_free_string(keysCString)
        for key in keys {
            if let valueCString = openmpt_module_get_metadata(mod, key) {
                metadataDict[key] = String(cString: valueCString)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                openmpt_free_string(valueCString)
            }
        }
    }
    metadataDict["duration"] = "\(openmpt_module_get_duration_seconds(mod))"
    metadataDict["channels"] = "\(openmpt_module_get_num_channels(mod))"
    metadataDict["orders"] = "\(openmpt_module_get_num_orders(mod))"
    metadataDict["patterns"] = "\(openmpt_module_get_num_patterns(mod))"
    metadataDict["instruments"] = "\(openmpt_module_get_num_instruments(mod))"
    metadataDict["samples"] = "\(openmpt_module_get_num_samples(mod))"
    metadataDict["subsongs"] = "\(openmpt_module_get_num_subsongs(mod))"
    if let customTitle = getStringAttribute(key: titleKey, forFileAt: fileURL) {
        metadataDict["title"] = customTitle
    } else if metadataDict["title"] == nil || metadataDict["title"]!.isEmpty {
        metadataDict["title"] = fileURL.deletingPathExtension().lastPathComponent
    }
    if let customArtist = getStringAttribute(key: artistKey, forFileAt: fileURL) {
        metadataDict["artist"] = customArtist
    }
    let rating = getIntAttribute(key: ratingKey, forFileAt: fileURL)
    return PlaylistItem(fileURL: fileURL, metadata: metadataDict, rating: rating)
}

nonisolated func setAttribute(key: String, value: Any, forFileAt fileURL: URL) throws {
    if let stringValue = value as? String, stringValue.isEmpty {
        let errorCode = fileURL.path.withCString { cPath -> Int32 in
            key.withCString { cKey -> Int32 in
                if removexattr(cPath, cKey, 0) == 0 {
                    return 0
                }
                return errno
            }
        }
        guard errorCode == 0 || errorCode == ENOATTR else {
            throw POSIXError(POSIXErrorCode(rawValue: errorCode) ?? .EIO)
        }
        return
    }

    let data: Data?
    if let intValue = value as? Int {
        var val = intValue
        data = Data(bytes: &val, count: MemoryLayout<Int>.size)
    } else if let stringValue = value as? String {
        data = stringValue.data(using: .utf8)
    } else {
        throw FileOperationError.mutationFailed("Unsupported metadata value.")
    }
    
    guard let attrData = data else {
        throw FileOperationError.mutationFailed("Metadata could not be encoded.")
    }
    
    let errorCode = fileURL.path.withCString { cPath -> Int32 in
        key.withCString { cKey -> Int32 in
            attrData.withUnsafeBytes { valuePtr -> Int32 in
                if setxattr(cPath, cKey, valuePtr.baseAddress, valuePtr.count, 0, 0) == 0 {
                    return 0
                }
                return errno
            }
        }
    }
    guard errorCode == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errorCode) ?? .EIO)
    }
}

nonisolated func getAttribute(key: String, forFileAt fileURL: URL) -> Data? {
    fileURL.path.withCString { cPath in
        key.withCString { cKey in
            let size = getxattr(cPath, cKey, nil, 0, 0, 0)
            guard size > 0 else { return nil }
            var data = Data(count: size)
            let readBytes = data.withUnsafeMutableBytes { getxattr(cPath, cKey, $0.baseAddress, size, 0, 0) }
            return readBytes > 0 ? data : nil
        }
    }
}

nonisolated private func getStringAttribute(key: String, forFileAt fileURL: URL) -> String? {
    guard let data = getAttribute(key: key, forFileAt: fileURL) else { return nil }
    return String(data: data, encoding: .utf8)
}

nonisolated private func getIntAttribute(key: String, forFileAt fileURL: URL) -> Int {
    guard let data = getAttribute(key: key, forFileAt: fileURL), data.count == MemoryLayout<Int>.size else { return 0 }
    var value = 0
    _ = withUnsafeMutableBytes(of: &value) { data.copyBytes(to: $0) }
    return min(max(value, 0), 5)
}
