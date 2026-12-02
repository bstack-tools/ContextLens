import CoreGraphics
import CoreML
import Foundation
import ImageIO
import Vision

func enlarged(_ image: CGImage, scale: Int) -> CGImage? {
    guard let context = CGContext(
        data: nil, width: image.width * scale, height: image.height * scale,
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
    return context.makeImage()
}

func stopControl(_ image: CGImage) -> CGImage? {
    let width = CGFloat(image.width)
    let left = floor(width * 0.73)
    return image.cropping(to: CGRect(x: left, y: 0, width: width - left, height: CGFloat(image.height)))
}

var records: [[String: Any]] = []
for path in CommandLine.arguments.dropFirst() {
    var record: [String: Any] = [
        "file": URL(fileURLWithPath: path).lastPathComponent,
        "fullStopLabelDetected": false,
        "recognitionRegion": "rightmost-27-percent"
    ]
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let original = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let control = stopControl(original) else {
        record["imageUnavailable"] = true
        records.append(record)
        continue
    }
    // Restrict recognition to the actual right-hand control. A word elsewhere in
    // the pill must never hide a missing or clipped label. Scale only an in-memory
    // copy for Vision; preserve the original screenshot as visual evidence.
    var attempts: [[String: Any]] = []
    for scale in [1, 3] {
        guard let image = scale == 1 ? control : enlarged(control, scale: scale) else { continue }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do {
            // Hosted Macs may expose compute devices that cannot execute Vision's
            // text model. Assign a supported CPU device explicitly at each stage.
            if #available(macOS 14.0, *) {
                for (stage, devices) in try request.supportedComputeStageDevices {
                    if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                        request.setComputeDevice(cpu, for: stage)
                    }
                }
            }
            try VNImageRequestHandler(cgImage: image).perform([request])
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let fullStop = text.contains { $0.range(of: #"\bStop\b"#, options: .regularExpression) != nil }
            attempts.append(["scale": scale, "revision": request.revision, "text": text,
                             "fullStopLabelDetected": fullStop, "ocrUnavailable": false])
        } catch {
            // Vision errors may carry file paths; keep only a fixed availability flag.
            let failure = error as NSError
            let domain = [VNErrorDomain, NSCocoaErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain].contains(failure.domain) ? failure.domain : "other"
            attempts.append(["scale": scale, "revision": request.revision,
                             "fullStopLabelDetected": false, "ocrUnavailable": true,
                             "errorDomain": domain, "errorCode": failure.code])
        }
    }
    record["attempts"] = attempts
    record["fullStopLabelDetected"] = attempts.contains { $0["fullStopLabelDetected"] as? Bool == true }
    record["ocrUnavailable"] = attempts.isEmpty || attempts.allSatisfy { $0["ocrUnavailable"] as? Bool == true }
    records.append(record)
}
print(String(data: try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys]), encoding: .utf8)!)
exit(!records.isEmpty && records.allSatisfy { $0["fullStopLabelDetected"] as? Bool == true } ? 0 : 1)
