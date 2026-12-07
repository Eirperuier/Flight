import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Saves what the viewer shows to the Photos library, for a ``ImagePreviewController/menu`` item:
/// an image or a video as it is, from a file, a link or a picture.
///
/// It asks only to add to the library, never to read it: the app's Info.plist needs
/// `NSPhotoLibraryAddUsageDescription`.
///
/// ```swift
/// UIAction(title: "Save to Photos", image: UIImage(systemName: "square.and.arrow.down")) { _ in
///     Task { try await PreviewPhotos.save(url: photos[i].url) }
/// }
/// ```
public enum PreviewPhotos {
    public enum Failure: Error, Sendable {
        /// The person didn't let the app add to the library.
        case denied
        /// The file is neither an image nor a video the library takes.
        case notMedia
    }

    /// Saves the image or video at `url`: a file as it is, or downloaded first from a link.
    /// - Parameter type: What the file is, if its name doesn't say (a file with no extension):
    ///   an image's is read from its bytes, a video's must be given.
    public static func save(url: URL, type: UTType? = nil) async throws {
        guard !url.isFileURL else { return try await save(file: url, type: type) }
        let (downloaded, response) = try await URLSession.shared.download(from: url)
        // The download has no name of its own: it takes the link's, or the type the server says.
        let name = url.lastPathComponent.isEmpty ? "download" : url.lastPathComponent
        var file = FileManager.default.temporaryDirectory
            .appending(path: "PreviewPhotos-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: name)
        let said = response.mimeType.flatMap { UTType(mimeType: $0) }
        if file.pathExtension.isEmpty, let ext = (type ?? said)?.preferredFilenameExtension {
            file.appendPathExtension(ext)
        }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: downloaded, to: file)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try await save(file: file, type: type ?? said)
    }

    /// Saves an image or a video file, as it is.
    public static func save(file: URL, type: UTType? = nil) async throws {
        guard let (kind, type) = kind(of: file, type: type) else { throw Failure.notMedia }
        try await allowed()
        let options = PHAssetResourceCreationOptions()
        options.uniformTypeIdentifier = type.identifier
        options.originalFilename = file.lastPathComponent
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: kind, fileURL: file, options: options)
        }
    }

    /// Saves a picture, as PNG if it has transparency and as JPEG if not.
    public static func save(image: PreviewPlatformImage) async throws {
        guard let (data, type) = encode(image) else { throw Failure.notMedia }
        try await allowed()
        let options = PHAssetResourceCreationOptions()
        options.uniformTypeIdentifier = type.identifier
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: options)
        }
    }

    // MARK: -

    private static func allowed() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Failure.denied }
    }

    /// An image by its name or its bytes, a video by its name or `type`.
    private static func kind(of file: URL, type given: UTType?) -> (PHAssetResourceType, UTType)? {
        let named = given ?? UTType(filenameExtension: file.pathExtension)
        if let named, named.conforms(to: .movie) || named.conforms(to: .audiovisualContent) && !named.conforms(to: .audio) {
            return (.video, named)
        }
        if let named, named.conforms(to: .image) { return (.photo, named) }
        if let source = CGImageSourceCreateWithURL(file as CFURL, nil), let read = CGImageSourceGetType(source),
            let type = UTType(read as String)
        {
            return (.photo, type)
        }
        return nil
    }

    private static func encode(_ image: PreviewPlatformImage) -> (Data, UTType)? {
        #if canImport(UIKit)
        guard let cgImage = image.cgImage else {
            return image.jpegData(compressionQuality: 0.95).map { ($0, .jpeg) }
        }
        #else
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        #endif
        let alpha = cgImage.alphaInfo
        let opaque = alpha == .none || alpha == .noneSkipFirst || alpha == .noneSkipLast
        let type: UTType = opaque ? .jpeg : .png
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        let properties: [CFString: Any] = opaque ? [kCGImageDestinationLossyCompressionQuality: 0.95] : [:]
        #if canImport(UIKit)
        var withOrientation = properties
        withOrientation[kCGImagePropertyOrientation] = image.imageOrientation.exif
        CGImageDestinationAddImage(destination, cgImage, withOrientation as CFDictionary)
        #else
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        #endif
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (data as Data, type)
    }
}

#if canImport(UIKit)
extension UIImage.Orientation {
    /// The EXIF orientation a JPEG or PNG keeps it as.
    fileprivate var exif: UInt32 {
        switch self {
        case .up: 1
        case .upMirrored: 2
        case .down: 3
        case .downMirrored: 4
        case .leftMirrored: 5
        case .right: 6
        case .rightMirrored: 7
        case .left: 8
        @unknown default: 1
        }
    }
}
#endif
