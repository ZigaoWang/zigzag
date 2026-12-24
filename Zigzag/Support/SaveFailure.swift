import Foundation
import UniformTypeIdentifiers

/// Why a file couldn't be written, in a few plain words, for the cases people can do something about.
enum SaveFailure {
    /// "Not enough space on your Mac", or nil when the error says nothing a person could act on.
    nonisolated static func reason(for error: Error) -> String? {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            switch error.code {
            case NSFileWriteOutOfSpaceError: return String(localized: "Not enough space on your Mac", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
            case NSFileWriteNoPermissionError: return String(localized: "Zigzag isn’t allowed to save in that folder", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
            case NSFileWriteVolumeReadOnlyError: return String(localized: "That disk can’t be written to", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
            default: break
            }
        }
        // The system's own code, on the error or the one beneath it.
        let posix = [error, error.userInfo[NSUnderlyingErrorKey] as? NSError].compactMap { $0 }.first { $0.domain == NSPOSIXErrorDomain }?.code
        switch posix.map(Int32.init) {
        case ENOSPC, EDQUOT: return String(localized: "Not enough space on your Mac", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
        case EACCES, EPERM: return String(localized: "Zigzag isn’t allowed to save in that folder", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
        case EROFS: return String(localized: "That disk can’t be written to", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
        case EBUSY, ETXTBSY: return String(localized: "Another app is using the file", comment: "Why a file couldn't be saved, said after what failed, like “Couldn’t save the page. Not enough space on your Mac.”")
        default: return nil
        }
    }

    /// "Couldn’t save the page. Not enough space on your Mac." Two sentences, so each ends with a period.
    static func message(_ what: String, _ error: Error) -> String {
        reason(for: error).map { reason in
            String(localized: "\(what). \(reason).", comment: "A save that failed, then why, as two sentences: “Couldn’t save the page. Not enough space on your Mac.”")
        } ?? what
    }
}

/// What Save Page As saves: the page as a web archive, pictures and all, or the file it shows, as itself.
enum PageSave: Equatable {
    case archive(name: String)
    case file(URL, name: String)

    /// `type`: what the page says it is (`document.contentType`); nil when it couldn't be asked, and the address's
    /// ending decides.
    nonisolated static func choice(for url: URL, type: String?, title: String) -> PageSave {
        // In Zigzag's viewer: the file it reads.
        if let source = FilePage.source(of: url)?.withoutFragment { return .file(source, name: name(of: source, type: nil, title: title)) }
        let isFile = switch type?.lowercased() {
        case nil: ["pdf", "png", "jpg", "jpeg", "gif", "webp", "svg", "mp4", "mov", "txt"].contains(url.pathExtension.lowercased())
        case let type?: type == "application/pdf" || type == "text/plain" || ["image/", "video/", "audio/"].contains { type.hasPrefix($0) }
        }
        guard isFile else { return .archive(name: title.replacingOccurrences(of: "/", with: "-") + ".webarchive") }
        return .file(url, name: name(of: url, type: type?.lowercased(), title: title))
    }

    /// The file's name in its address, with the ending its type has when that one says something else.
    private nonisolated static func name(of url: URL, type: String?, title: String) -> String {
        var name = url.lastPathComponent
        // A PDF at an address without its file name goes by its title.
        if name.isEmpty || name == "/" || type == "application/pdf" && url.pathExtension.lowercased() != "pdf" { name = title }
        name = name.replacingOccurrences(of: "/", with: "-")
        guard let type = type.flatMap({ UTType(mimeType: $0) }), let ending = type.preferredFilenameExtension else { return name }
        let own = (name as NSString).pathExtension
        // Text goes by many endings, any of them its own.
        if type == .plainText { return own.isEmpty ? name + "." + ending : name }
        let kinds: [UTType] = [.image, .audiovisualContent, .pdf]
        let isItsOwn = UTType(filenameExtension: own).map { own in kinds.contains { own.conforms(to: $0) && type.conforms(to: $0) } } ?? false
        return isItsOwn ? name : name + "." + ending
    }

    /// Copies a file on the Mac to `destination`, whose old file goes only once the new one is whole.
    nonisolated static func copy(_ source: URL, to destination: URL) throws {
        let source = source.resolvingSymlinksInPath()
        guard source.standardizedFileURL != destination.resolvingSymlinksInPath().standardizedFileURL else { return }
        let files = FileManager.default
        let holding = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        defer { try? files.removeItem(at: holding) }
        let copy = holding.appendingPathComponent(destination.lastPathComponent)
        try files.copyItem(at: source, to: copy)
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: copy)
        } else {
            try files.moveItem(at: copy, to: destination)
        }
    }
}
