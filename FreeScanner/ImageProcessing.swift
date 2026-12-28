import UIKit
import CoreImage
import Vision
import Photos

enum ImageProcessing {
    private static let context = CIContext()

    static func enhanced(_ image: UIImage, mode: EnhanceMode) -> UIImage {
        if mode == .original { return image }
        guard let ci = CIImage(image: image) else { return image }
        var output: CIImage?
        switch mode {
        case .original:
            output = ci
        case .color:
            let controls = CIFilter(name: "CIColorControls", parameters: [
                kCIInputImageKey: ci,
                kCIInputSaturationKey: 1.15,
                kCIInputContrastKey: 1.12,
                kCIInputBrightnessKey: 0.04
            ])
            let sharpen = CIFilter(name: "CISharpenLuminance", parameters: [
                kCIInputImageKey: controls?.outputImage ?? ci,
                kCIInputSharpnessKey: 0.6
            ])
            output = sharpen?.outputImage ?? controls?.outputImage
        case .gray:
            let mono = CIFilter(name: "CIPhotoEffectMono", parameters: [kCIInputImageKey: ci])
            let controls = CIFilter(name: "CIColorControls", parameters: [
                kCIInputImageKey: mono?.outputImage ?? ci,
                kCIInputContrastKey: 1.15,
                kCIInputBrightnessKey: 0.03
            ])
            output = controls?.outputImage ?? mono?.outputImage
        case .bw:
            let mono = CIFilter(name: "CIPhotoEffectMono", parameters: [kCIInputImageKey: ci])
            let controls = CIFilter(name: "CIColorControls", parameters: [
                kCIInputImageKey: mono?.outputImage ?? ci,
                kCIInputContrastKey: 2.6,
                kCIInputBrightnessKey: 0.08
            ])
            output = controls?.outputImage ?? mono?.outputImage
        }
        guard let result = output,
              let cg = context.createCGImage(result, from: result.extent) else { return image }
        return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
    }

    static func makePDF(images: [UIImage], title: String) -> URL? {
        let safe = title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe + ".pdf")
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842) // A4 points
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        do {
            try renderer.writePDF(to: url) { ctx in
                for image in images {
                    ctx.beginPage()
                    let imgSize = image.size
                    guard imgSize.width > 0, imgSize.height > 0 else { continue }
                    let scale = min(pageRect.width / imgSize.width, pageRect.height / imgSize.height)
                    let w = imgSize.width * scale
                    let h = imgSize.height * scale
                    let rect = CGRect(x: (pageRect.width - w) / 2, y: (pageRect.height - h) / 2, width: w, height: h)
                    image.draw(in: rect)
                }
            }
            return url
        } catch {
            return nil
        }
    }

    static func saveToAlbum(images: [UIImage], completion: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                for image in images {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
            }) { success, _ in
                DispatchQueue.main.async { completion(success) }
            }
        }
    }

    static func recognizeText(in image: UIImage, completion: @escaping (String) -> Void) {
        guard let cg = image.cgImage else {
            completion("")
            return
        }
        let request = VNRecognizeTextRequest { req, _ in
            let observations = req.results as? [VNRecognizedTextObservation] ?? []
            let text = observations
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            DispatchQueue.main.async { completion(text) }
        }
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation), options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            try? handler.perform([request])
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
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
