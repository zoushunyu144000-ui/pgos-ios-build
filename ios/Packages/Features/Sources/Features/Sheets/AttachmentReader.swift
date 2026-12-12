import Foundation
import ImageIO
import PDFKit
import UIKit
import UniformTypeIdentifiers
import Vision

/// AI 输入框里附上的一张图或一个文件。图片和扫描件在手机上直接认字（不上传图片本身），
/// 所以不管连的是哪家 AI（DeepSeek 只认文字也行），都能照着课表、行程截图来排。
struct ChatAttachment: Identifiable, Hashable, Sendable {
    let id = UUID()
    var name: String
    var symbol: String
    var text: String
    var thumbnail: Data? = nil

    var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

enum AttachmentReader {
    /// 每个附件最多给 AI 多少字（太长的截断）
    static let perFileLimit = 4000

    static let fileTypes: [UTType] = [.image, .pdf, .plainText, .utf8PlainText, .commaSeparatedText, .text]

    /// 图片：在手机上认字（中文、英文）
    static func image(_ data: Data, name: String) async -> ChatAttachment {
        let text = await Task.detached(priority: .userInitiated) { Self.ocr(data) }.value
        let thumb = await Task.detached(priority: .utility) { Self.thumbnail(data) }.value
        return ChatAttachment(name: name, symbol: "photo", text: clip(text), thumbnail: thumb)
    }

    /// 选的文件：PDF 读文字（扫描件就认前几页的字）；文本直接读；图片同上
    static func file(_ url: URL) async -> ChatAttachment {
        let name = url.lastPathComponent
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            return ChatAttachment(name: name, symbol: "doc", text: "")
        }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        if type.conforms(to: .image) { return await image(data, name: name) }
        if type.conforms(to: .pdf) {
            let text = await Task.detached(priority: .userInitiated) { Self.pdfText(data) }.value
            return ChatAttachment(name: name, symbol: "doc.richtext", text: clip(text))
        }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? ""
        return ChatAttachment(name: name, symbol: "doc.text", text: clip(text))
    }

    /// 发给 AI 的那一段：「附件 1（课表.png）里的文字：…」
    static func prompt(_ items: [ChatAttachment]) -> String {
        items.enumerated().map { i, a in
            a.isEmpty ? "附件 \(i + 1)（\(a.name)）：没读出文字。"
                : "附件 \(i + 1)（\(a.name)）里的文字：\n\(a.text)"
        }.joined(separator: "\n\n")
    }

    private static func clip(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > perFileLimit ? String(t.prefix(perFileLimit)) + "…（后面太长，没附上）" : t
    }

    nonisolated private static func ocr(_ data: Data) -> String {
        guard let ui = UIImage(data: data), let cg = ui.cgImage else { return "" }
        return ocr(cg, orientation: CGImagePropertyOrientation(ui.imageOrientation))
    }

    nonisolated private static func ocr(_ cg: CGImage, orientation: CGImagePropertyOrientation) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
        do { try handler.perform([request]) } catch { return "" }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    nonisolated private static func pdfText(_ data: Data) -> String {
        guard let doc = PDFDocument(data: data) else { return "" }
        let text = (doc.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        // 扫描件：没有文字层，认前 3 页
        var out: [String] = []
        for i in 0..<min(3, doc.pageCount) {
            guard let page = doc.page(at: i) else { continue }
            let img = page.thumbnail(of: CGSize(width: 1600, height: 2200), for: .mediaBox)
            if let cg = img.cgImage { out.append(ocr(cg, orientation: .up)) }
        }
        return out.joined(separator: "\n")
    }

    nonisolated private static func thumbnail(_ data: Data) -> Data? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOptions) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.7)
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
