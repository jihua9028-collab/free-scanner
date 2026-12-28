import SwiftUI
import VisionKit
import PhotosUI

@main
struct FreeScannerApp: App {
    @StateObject private var store = DocumentStore()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}

enum ScanTarget: Identifiable {
    case newDocument
    case addPages(UUID)
    var id: String {
        switch self {
        case .newDocument: return "new"
        case .addPages(let id): return "add-" + id.uuidString
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: DocumentStore
    @State private var scanTarget: ScanTarget?
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            Group {
                if store.documents.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 64))
                            .foregroundColor(.secondary)
                        Text("还没有扫描件")
                            .font(.headline)
                        Text("点右下角「扫描」开始，全部免费、离线、存手机本地。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(store.documents) { doc in
                            NavigationLink(value: doc.id) {
                                HStack(spacing: 12) {
                                    if let first = doc.pages.first, let img = store.image(for: first) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 52, height: 68)
                                            .clipped()
                                            .cornerRadius(6)
                                    } else {
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(Color.secondary.opacity(0.2))
                                            .frame(width: 52, height: 68)
                                    }
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(doc.title).font(.headline).lineLimit(1)
                                        Text("\(doc.pages.count) 页 · \(doc.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                        .onDelete { offsets in
                            for offset in offsets {
                                store.deleteDocument(id: store.documents[offset].id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("免费扫描")
            .navigationDestination(for: UUID.self) { id in
                DocumentDetailView(docID: id)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showPicker = true
                    } label: {
                        Label("相册导入", systemImage: "photo.on.rectangle")
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Button {
                    scanTarget = .newDocument
                } label: {
                    Label("扫描", systemImage: "camera.viewfinder")
                        .font(.headline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                        .shadow(radius: 6)
                }
                .padding(20)
            }
            .sheet(item: $scanTarget) { target in
                DocumentCameraView { images in
                    switch target {
                    case .newDocument:
                        store.addDocument(images: images)
                    case .addPages(let id):
                        store.addPages(images: images, to: id)
                    }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showPicker, selection: $pickerItems, maxSelectionCount: 20, matching: .images)
            .onChange(of: pickerItems) { items in
                guard !items.isEmpty else { return }
                Task {
                    var images: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            images.append(img)
                        }
                    }
                    if !images.isEmpty { store.addDocument(images: images) }
                    pickerItems = []
                }
            }
        }
    }
}

struct DocumentDetailView: View {
    @EnvironmentObject var store: DocumentStore
    let docID: UUID
    @State private var scanTarget: ScanTarget?
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var shareURL: URL?
    @State private var showShare = false
    @State private var message: String?
    @State private var showRename = false
    @State private var newTitle = ""

    private var doc: ScanDocument? { store.document(id: docID) }

    private func enhancedImages() -> [UIImage] {
        guard let doc else { return [] }
        return doc.pages.compactMap { page in
            store.image(for: page).map { ImageProcessing.enhanced($0, mode: page.mode) }
        }
    }

    var body: some View {
        Group {
            if let doc {
                List {
                    ForEach(Array(doc.pages.enumerated()), id: \.element.id) { index, page in
                        NavigationLink {
                            PageDetailView(docID: docID, pageID: page.id)
                        } label: {
                            HStack(spacing: 12) {
                                if let img = store.image(for: page) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 46, height: 60)
                                        .clipped()
                                        .cornerRadius(6)
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("第 \(index + 1) 页")
                                    Text(page.mode.label)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { store.deletePages(docID: docID, offsets: $0) }
                    .onMove { store.movePages(docID: docID, from: $0, to: $1) }
                }
                .navigationTitle(doc.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) { EditButton() }
                    ToolbarItem(placement: .bottomBar) {
                        HStack {
                            Button {
                                scanTarget = .addPages(docID)
                            } label: { Label("继续扫描", systemImage: "camera.viewfinder") }
                            Spacer()
                            Button {
                                showPicker = true
                            } label: { Label("相册添加", systemImage: "photo.on.rectangle") }
                            Spacer()
                            Menu {
                                Button {
                                    if let url = ImageProcessing.makePDF(images: enhancedImages(), title: doc.title) {
                                        shareURL = url
                                        showShare = true
                                    }
                                } label: { Label("导出 PDF 分享", systemImage: "doc.richtext") }
                                Button {
                                    ImageProcessing.saveToAlbum(images: enhancedImages()) { ok in
                                        message = ok ? "已保存到相册" : "保存失败，请在设置里允许相册权限"
                                    }
                                } label: { Label("图片存相册", systemImage: "square.and.arrow.down") }
                                Button {
                                    newTitle = doc.title
                                    showRename = true
                                } label: { Label("重命名", systemImage: "pencil") }
                            } label: { Label("导出", systemImage: "square.and.arrow.up") }
                        }
                    }
                }
            } else {
                Text("文档不存在").foregroundColor(.secondary)
            }
        }
        .sheet(item: $scanTarget) { target in
            DocumentCameraView { images in
                if case .addPages(let id) = target {
                    store.addPages(images: images, to: id)
                }
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItems, maxSelectionCount: 20, matching: .images)
        .onChange(of: pickerItems) { items in
            guard !items.isEmpty else { return }
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        images.append(img)
                    }
                }
                if !images.isEmpty { store.addPages(images: images, to: docID) }
                pickerItems = []
            }
        }
        .sheet(isPresented: $showShare) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
        .alert("提示", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .alert("重命名", isPresented: $showRename) {
            TextField("文档名", text: $newTitle)
            Button("取消", role: .cancel) {}
            Button("保存") { store.rename(id: docID, title: newTitle) }
        }
    }
}

struct PageDetailView: View {
    @EnvironmentObject var store: DocumentStore
    let docID: UUID
    let pageID: UUID
    @State private var ocrText: String?
    @State private var ocrRunning = false
    @State private var message: String?

    private var page: ScanPage? {
        store.document(id: docID)?.pages.first { $0.id == pageID }
    }

    var body: some View {
        VStack(spacing: 12) {
            if let page, let img = store.image(for: page) {
                let shown = ImageProcessing.enhanced(img, mode: page.mode)
                ScrollView([.vertical, .horizontal]) {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: UIScreen.main.bounds.width)
                }
                Picker("增强", selection: Binding(
                    get: { page.mode },
                    set: { store.setMode(docID: docID, pageID: pageID, mode: $0) }
                )) {
                    ForEach(EnhanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                HStack(spacing: 24) {
                    Button {
                        ocrRunning = true
                        ImageProcessing.recognizeText(in: shown) { text in
                            ocrRunning = false
                            ocrText = text.isEmpty ? "没有识别到文字" : text
                        }
                    } label: {
                        Label(ocrRunning ? "识别中…" : "识别文字", systemImage: "text.viewfinder")
                    }
                    .disabled(ocrRunning)
                    Button {
                        ImageProcessing.saveToAlbum(images: [shown]) { ok in
                            message = ok ? "已保存到相册" : "保存失败，请在设置里允许相册权限"
                        }
                    } label: {
                        Label("存相册", systemImage: "square.and.arrow.down")
                    }
                }
                .padding(.bottom)
            } else {
                Text("页面不存在").foregroundColor(.secondary)
            }
        }
        .navigationTitle("页面")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding(get: { ocrText != nil }, set: { if !$0 { ocrText = nil } })) {
            VStack(alignment: .leading, spacing: 12) {
                Text("识别结果").font(.headline)
                ScrollView {
                    Text(ocrText ?? "")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                Button {
                    UIPasteboard.general.string = ocrText ?? ""
                    message = "已复制"
                } label: {
                    Label("复制全部", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            .presentationDetents([.medium, .large])
        }
        .alert("提示", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }
}

struct DocumentCameraView: UIViewControllerRepresentable {
    var onFinish: ([UIImage]) -> Void
    @Environment(\.dismiss) var dismiss

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish, dismiss: dismiss)
    }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        let dismiss: DismissAction
        init(onFinish: @escaping ([UIImage]) -> Void, dismiss: DismissAction) {
            self.onFinish = onFinish
            self.dismiss = dismiss
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var images: [UIImage] = []
            for i in 0..<scan.pageCount {
                images.append(scan.imageOfPage(at: i))
            }
            dismiss()
            if !images.isEmpty { onFinish(images) }
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            dismiss()
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            dismiss()
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
