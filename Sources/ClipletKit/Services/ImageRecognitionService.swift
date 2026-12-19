import Foundation
import Vision

protocol ImageRecognizing: Sendable {
    func recognize(_ data: Data) async throws -> String?
}

extension ImageRecognizing {
    // Reading a persisted image must not block the main actor.
    @concurrent
    func recognizeImage(in item: ClipboardItem) async throws -> String? {
        try Task.checkCancellation()
        guard let data = try item.payloadData(for: "image") else { throw HistoryStorageError.missingPayload }
        try Task.checkCancellation()
        return try await recognize(data)
    }
}

/// Vision work is serialized off the main actor; capture and history insertion do
/// not wait for recognition. Cancellation is checked before expensive queued work.
actor ImageRecognitionService: ImageRecognizing {
    static func textRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        // Fast recognition omits Chinese. Accurate mode can read both languages in one pass.
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        return request
    }

    static func recognizedText(lines: [String], codes: [String]) -> String? {
        // Repeated lines are significant in copied text. Only deduplicate barcode payloads.
        var seen = Set(lines)
        let values = lines + codes.filter { seen.insert($0).inserted }
        return values.isEmpty ? nil : values.joined(separator: "\n")
    }

    func recognize(_ data: Data) async throws -> String? {
        try Task.checkCancellation()
        let textRequest = Self.textRequest()
        let barcodeRequest = VNDetectBarcodesRequest()
        try VNImageRequestHandler(data: data).perform([textRequest, barcodeRequest])
        try Task.checkCancellation()
        return Self.recognizedText(
            lines: (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string },
            codes: (barcodeRequest.results ?? []).compactMap(\.payloadStringValue))
    }
}
