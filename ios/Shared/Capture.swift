import ImageIO
import PDFKit
import UIKit
import UniformTypeIdentifiers

/// What the user captured, ready to be sent.
enum Capture: Equatable, Sendable {
    case image(Data)
    case pdf(Data)
    case text(String)

    /// About 19 MB with Base64, which is below the request limits of the providers.
    static let maxPDFBytes = 14_000_000
    private static let maxImageSide = 2400

    /// Scales any image format, HEIC included, down to a JPEG that every model reads.
    static func image(from data: Data) throws -> Capture {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxImageSide,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.85)
        else { throw ExtractionError.unreadable }
        return .image(jpeg)
    }

    /// Other apps can share plain text in UTF-8, in UTF-16, or in an old Windows encoding.
    static func text(from data: Data) throws -> Capture {
        let encoding: String.Encoding = if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            .utf16
        } else if let zero = data.firstIndex(of: 0) {
            // Latin letters have their zero byte first in big-endian text, and second in little-endian text.
            data.distance(from: data.startIndex, to: zero).isMultiple(of: 2) ? .utf16BigEndian : .utf16LittleEndian
        } else if String(data: data, encoding: .utf8) != nil {
            .utf8
        } else {
            .windowsCP1252
        }
        guard let text = String(data: data, encoding: encoding) else { throw ExtractionError.unreadable }
        return .text(text)
    }

    static func file(at url: URL) throws -> Capture {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw ExtractionError.unreadable }
        return try file(data)
    }

    static func file(_ data: Data) throws -> Capture {
        guard data.starts(with: Data("%PDF".utf8)) else { return try image(from: data) }
        guard data.count <= maxPDFBytes else { throw ExtractionError.tooLarge }
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else {
            throw ExtractionError.unreadable
        }
        return .pdf(data)
    }

    var preview: UIImage? {
        switch self {
        case .image(let data): UIImage(data: data)
        case .pdf(let data): PDFDocument(data: data)?.page(at: 0).map { Self.render($0, side: 1200) }
        case .text: nil
        }
    }

    private static func render(_ page: PDFPage, side: CGFloat) -> UIImage {
        page.thumbnail(of: CGSize(width: side, height: side), for: .cropBox)
    }
}
