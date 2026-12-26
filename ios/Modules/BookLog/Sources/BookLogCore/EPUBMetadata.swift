import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Only the selected EPUB's container and package metadata are decoded.
/// No content, reading history, file URL or access grant is persisted.
public struct EPUBMetadata: Equatable, Sendable {
    public let title: String
    public let author: String?
    public let publisher: String?
    public let isbn: String?

    public static func read(_ data: Data) throws -> Self {
        let zip = try BackupZIP(data)
        guard zip.entries["META-INF/encryption.xml"] == nil,
              zip.entries["mimetype"]?.size == 20,
              try zip.read("mimetype") == Data("application/epub+zip".utf8) else { throw ReedenError.unsupportedArchive }
        func metadata(_ path: String, maxBytes: Int) throws -> PackageReader {
            guard let entry = zip.entries[path], entry.size <= maxBytes, entry.compressed <= maxBytes,
                  let bytes = try zip.read(path) else { throw ReedenError.invalidArchive }
            return try PackageReader.read(bytes)
        }
        let container = try metadata("META-INF/container.xml", maxBytes: 64 * 1024)
        guard container.roots.count == 1, let path = container.roots.first, path.utf8.count <= 2048,
              !path.contains("\\"), !path.contains(":"),
              path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw ReedenError.invalidArchive }
        let book = try metadata(path, maxBytes: 1024 * 1024)
        guard let title = book.fields["title"] else { throw ReedenError.invalidMetadata }
        return Self(title: title, author: book.fields["creator"], publisher: book.fields["publisher"], isbn: book.fields["isbn"])
    }
}

private final class PackageReader: NSObject, XMLParserDelegate {
    private let container = "urn:oasis:names:tc:opendocument:xmlns:container"
    private let package = "http://www.idpf.org/2007/opf"
    private let dc = "http://purl.org/dc/elements/1.1/"
    private var stack = [String]()
    private var value = ""
    var roots = [String]()
    var fields = [String: String]()

    static func read(_ bytes: Data) throws -> PackageReader {
        guard let xml = String(data: bytes, encoding: .utf8), !xml.contains("\0"),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { throw ReedenError.unsupportedArchive }
        let reader = PackageReader()
        let parser = XMLParser(data: bytes)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil, reader.stack.isEmpty else { throw ReedenError.invalidMetadata }
        return reader
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        guard stack.count < 32, !Task.isCancelled else { parser.abortParsing(); return }
        stack.append((namespaceURI ?? "") + "#" + name)
        if stack == [container + "#container", container + "#rootfiles", container + "#rootfile"],
           attributes["media-type"] == "application/oebps-package+xml",
           let path = attributes["full-path"] { roots.append(path) }
        value = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if stack.count == 3, value.utf8.count <= 2048 { value += string }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        if let text = String(data: block, encoding: .utf8) { self.parser(parser, foundCharacters: text) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard !stack.isEmpty else { parser.abortParsing(); return }
        defer { stack.removeLast(); value = "" }
        guard stack == [package + "#package", package + "#metadata", dc + "#" + name] else { return }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 2048 else { return }
        if ["title", "creator", "publisher"].contains(name), fields[name] == nil {
            fields[name] = text
        } else if name == "identifier", text.lowercased().hasPrefix("urn:isbn:"), fields["isbn"] == nil {
            let candidate = text.dropFirst(9).replacingOccurrences(of: "-", with: "")
            if [10, 13].contains(candidate.count), candidate.enumerated().allSatisfy({ index, character in
                ("0"..."9").contains(character) || (index == 9 && candidate.count == 10 && character == "X")
            }) { fields["isbn"] = candidate }
        }
    }
}

extension ReedenStore {
    /// One explicit save creates a distinct work and edition, never a guessed reading session.
    public func addEPUB(account: String, title: String, author: String?, publisher: String?, isbn: String?) throws -> LibraryWork {
        try exec("BEGIN IMMEDIATE")
        do {
            try requireSourceAvailable(account: account)
            let work = try createWork(account: account, title: title, author: author)
            _ = try createEdition(account: account, workID: work.id, label: title, format: "EPUB", isbn: isbn, publisher: publisher)
            try Task.checkCancellation()
            try exec("COMMIT")
            return work
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
