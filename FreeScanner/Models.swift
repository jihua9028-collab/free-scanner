import Foundation
import UIKit

enum EnhanceMode: String, Codable, CaseIterable, Identifiable {
    case original, color, gray, bw
    var id: String { rawValue }
    var label: String {
        switch self {
        case .original: return "原图"
        case .color: return "彩色增亮"
        case .gray: return "灰度"
        case .bw: return "黑白"
        }
    }
}

struct ScanPage: Codable, Identifiable {
    var id: UUID = UUID()
    var fileName: String
    var mode: EnhanceMode = .color
}

struct ScanDocument: Codable, Identifiable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date = Date()
    var pages: [ScanPage] = []
}

@MainActor
final class DocumentStore: ObservableObject {
    @Published var documents: [ScanDocument] = []

    private var docsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var pagesDir: URL { docsDir.appendingPathComponent("pages") }
    private var metaURL: URL { docsDir.appendingPathComponent("documents.json") }

    init() {
        try? FileManager.default.createDirectory(at: pagesDir, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: metaURL),
              let decoded = try? JSONDecoder().decode([ScanDocument].self, from: data) else { return }
        documents = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(documents) {
            try? data.write(to: metaURL)
        }
    }

    func imageURL(for page: ScanPage) -> URL {
        pagesDir.appendingPathComponent(page.fileName)
    }

    func image(for page: ScanPage) -> UIImage? {
        UIImage(contentsOfFile: imageURL(for: page).path)
    }

    private func storeImage(_ image: UIImage) -> ScanPage? {
        let name = UUID().uuidString + ".jpg"
        guard let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        do {
            try data.write(to: pagesDir.appendingPathComponent(name))
            return ScanPage(fileName: name)
        } catch {
            return nil
        }
    }

    func addDocument(images: [UIImage]) {
        let pages = images.compactMap { storeImage($0) }
        guard !pages.isEmpty else { return }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        let doc = ScanDocument(title: "扫描 " + fmt.string(from: Date()), pages: pages)
        documents.insert(doc, at: 0)
        save()
    }

    func addPages(images: [UIImage], to docID: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        let pages = images.compactMap { storeImage($0) }
        documents[idx].pages.append(contentsOf: pages)
        save()
    }

    func deleteDocument(id: UUID) {
        if let doc = documents.first(where: { $0.id == id }) {
            for page in doc.pages {
                try? FileManager.default.removeItem(at: imageURL(for: page))
            }
        }
        documents.removeAll { $0.id == id }
        save()
    }

    func rename(id: UUID, title: String) {
        guard let idx = documents.firstIndex(where: { $0.id == id }), !title.isEmpty else { return }
        documents[idx].title = title
        save()
    }

    func deletePages(docID: UUID, offsets: IndexSet) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        for offset in offsets {
            try? FileManager.default.removeItem(at: imageURL(for: documents[idx].pages[offset]))
        }
        documents[idx].pages.remove(atOffsets: offsets)
        save()
    }

    func movePages(docID: UUID, from: IndexSet, to: Int) {
        guard let idx = documents.firstIndex(where: { $0.id == docID }) else { return }
        documents[idx].pages.move(fromOffsets: from, toOffset: to)
        save()
    }

    func setMode(docID: UUID, pageID: UUID, mode: EnhanceMode) {
        guard let di = documents.firstIndex(where: { $0.id == docID }),
              let pi = documents[di].pages.firstIndex(where: { $0.id == pageID }) else { return }
        documents[di].pages[pi].mode = mode
        save()
    }

    func document(id: UUID) -> ScanDocument? {
        documents.first { $0.id == id }
    }
}
