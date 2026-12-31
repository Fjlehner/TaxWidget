import ImageIO
import PDFKit
import ReceiptReader
import SwiftUI
import TaxEngine
import Vision
import VisionKit

enum ScanError: LocalizedError {
    case unreadable, noText
    var errorDescription: String? {
        switch self {
        case .unreadable: "That file couldn't be opened as a photo or PDF."
        case .noText: "No text was found. Try a sharper photo, or enter the receipt by hand."
        }
    }
}

/// Reads text on the device. Nothing is uploaded.
enum TextScanner {
    static func read(_ images: [UIImage]) async throws -> ReceiptDraft {
        try await finish(Task.detached(priority: .userInitiated) {
            try draft(from: images.enumerated().flatMap { try recognize($1, page: $0) })
        }.value)
    }

    /// A smaller copy of a large photo. PDFs come back as they are.
    static func shrunk(_ data: Data, maxPixels: Double) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            if PDFDocument(data: data) != nil { return data }
            guard let copy = try photo(from: data, maxPixels: maxPixels).jpegData(compressionQuality: 0.9) else { throw ScanError.unreadable }
            return copy
        }.value
    }

    /// Reads a photo or PDF. PDF pages are read one at a time to save memory.
    static func read(_ data: Data, usesModel: Bool = true) async throws -> ReceiptDraft {
        let draft = try await Task.detached(priority: .userInitiated) {
            guard let pdf = PDFDocument(data: data) else { return try draft(from: recognize(photo(from: data, maxPixels: 50_000_000), page: 0)) }
            guard pdf.pageCount > 0 else { throw ScanError.unreadable }
            var boxes: [TextBox] = []
            for i in 0..<min(pdf.pageCount, 10) {
                try autoreleasepool {
                    guard let page = pdf.page(at: i) else { return }
                    let size = page.bounds(for: .cropBox).size
                    let scale = 2000 / max(size.width, size.height, 1)
                    boxes += try recognize(page.thumbnail(of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox), page: i)
                }
            }
            return try draft(from: boxes)
        }.value
        return usesModel ? await finish(draft) : draft
    }

    /// Lets Apple's on-device model help, where the device has it.
    private static func finish(_ draft: ReceiptDraft) async -> ReceiptDraft {
        await ReceiptHelper.improve(draft, reader: ReceiptReader(rules: taxEngine.rules))
    }

    private static func draft(from boxes: [TextBox]) throws -> ReceiptDraft {
        guard !boxes.isEmpty else { throw ScanError.noText }
        return ReceiptReader(rules: taxEngine.rules).read(boxes, today: TaxDate(.now))
    }

    private static func photo(from data: Data, maxPixels: Double) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Double, let height = info[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { throw ScanError.unreadable }
        // Limits the area, not the longest side, so a tall screenshot stays readable.
        let longest = max(width, height) * min(1, (maxPixels / (width * height)).squareRoot())
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: Int(longest)] as [CFString: Any]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw ScanError.unreadable }
        return UIImage(cgImage: image)
    }

    private static func recognize(_ image: UIImage, page: Int) throws -> [TextBox] {
        guard let cgImage = image.cgImage else { throw ScanError.unreadable }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Correction turns codes and prices into words.
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: cgImage, orientation: .init(image.imageOrientation)).perform([request])
        return (request.results ?? []).compactMap { result in
            guard let text = result.topCandidates(1).first?.string else { return nil }
            let b = result.boundingBox
            // Later pages sit below earlier ones.
            return TextBox(text, x: b.minX, y: Double(page) + 1 - b.maxY, width: b.width, height: b.height)
        }
    }
}

private extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        self = switch o {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

/// Apple's document camera, which finds the receipt's edges and flattens it.
struct DocumentCamera: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(done: @escaping ([UIImage]) -> Void) { self.done = done }

        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).map(scan.imageOfPage))
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}
