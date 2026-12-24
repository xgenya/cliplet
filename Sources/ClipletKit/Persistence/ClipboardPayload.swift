import Foundation

extension ClipboardItem {
    func payloadData(for key: String) throws -> Data? {
        let inline = ["image": imageData, "rtf": rtfData, "html": htmlData][key] ?? nil
        if let inline { return inline }
        guard let name = payloadReferences?[key] else { return nil }
        guard let payloadDirectory else { throw HistoryStorageError.invalidPayload }
        return try HistoryRepository.readPayload(named: name, in: payloadDirectory)
    }

    var resolvedImageData: Data? { try? payloadData(for: "image") }

}
