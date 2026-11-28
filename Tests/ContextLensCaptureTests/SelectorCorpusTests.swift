import CoreGraphics
import XCTest
import ContextLensCapture
import ContextLensCore

final class SelectorCorpusTests: XCTestCase {
    private struct Corpus: Decodable {
        let states: [String: State]
        let cases: [Scenario]
    }
    private struct State: Decodable {
        let width: Int?
        let patches: [Patch]?
    }
    private struct Patch: Decodable {
        let rect: CGRect
        let rgb: [CGFloat]

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            let x = try values.decode(CGFloat.self)
            let y = try values.decode(CGFloat.self)
            let w = try values.decode(CGFloat.self)
            let h = try values.decode(CGFloat.self)
            rect = CGRect(x: x, y: y, width: w, height: h)
            rgb = try values.decode([CGFloat].self)
        }
    }
    private struct Scenario: Decodable {
        let id: String
        let split: String
        let samples: [Sample]
        let labels: [Label]
    }
    private struct Sample: Decodable {
        let time: Int
        let state: String
        let manual: Bool
        let holding: Bool

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            time = try values.decode(Int.self)
            state = try values.decode(String.self)
            var flags: [String] = []
            while !values.isAtEnd { flags.append(try values.decode(String.self)) }
            manual = flags.contains("manual")
            holding = flags.contains("holding")
        }
    }
    private struct Label: Decodable {
        let state: String
        let time: ClosedRange<Int>

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            _ = try values.decode(String.self)
            state = try values.decode(String.self)
            let start = try values.decode(Int.self)
            time = start...(try values.decode(Int.self))
        }
    }

    func testFrozenGrayscaleCorpusThroughProductionProcessor() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Benchmarks/selector-cases.json"))
        let corpus = try JSONDecoder().decode(Corpus.self, from: data)
        let images = try corpus.states.mapValues(makeImage)
        for sensitivity in Sensitivity.allCases {
            for (split, expected) in [("development", [7, 0, 0, 0]), ("held-out", [10, 4, 1, 0])] {
                var totals = [0, 0, 0, 0] // retained, sampled miss, unsampled, extra
                for scenario in corpus.cases where scenario.split == split {
                    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    defer { try? FileManager.default.removeItem(at: folder) }
                    var selector = FrameSelector()
                    selector.sensitivity = sensitivity
                    let worker = CaptureProcessor(root: folder, selector: selector)
                    var saved: [Frame] = []
                    for sample in scenario.samples {
                        let image = try XCTUnwrap(images[sample.state])
                        if let frame = try await worker.process(image: image, at: sample.time, scale: 1,
                            title: nil, app: nil, event: sample.state, manual: sample.manual, holding: sample.holding) {
                            saved.append(frame)
                        }
                    }
                    if let frame = try await worker.flush() { saved.append(frame) }
                    for label in scenario.labels {
                        if let index = saved.firstIndex(where: { $0.event == label.state && label.time.contains($0.timestampMS) }) {
                            saved.remove(at: index)
                            totals[0] += 1
                        } else if scenario.samples.contains(where: { $0.state == label.state && label.time.contains($0.time) }) {
                            totals[1] += 1
                        } else {
                            totals[2] += 1
                        }
                    }
                    totals[3] += saved.count
                }
                print("Selector \(sensitivity.rawValue) / \(split): \(totals)")
                XCTAssertEqual(totals, expected, "\(sensitivity) / \(split)")
            }
        }
    }

    private func makeImage(_ state: State) throws -> CGImage {
        let width = state.width ?? 240
        let height = 150
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        func fill(_ rect: CGRect, _ rgb: [CGFloat]) {
            ctx.setFillColor(red: rgb[0] / 255, green: rgb[1] / 255, blue: rgb[2] / 255, alpha: 1)
            ctx.fill(rect)
        }
        fill(CGRect(x: 0, y: 0, width: width, height: height), [38, 42, 48])
        fill(CGRect(x: 0, y: 0, width: width, height: 18), [113, 125, 140])
        fill(CGRect(x: 12, y: 27, width: 42, height: 112), [82, 86, 92])
        fill(CGRect(x: 60, y: 28, width: 142, height: 102), [76, 80, 86])
        for patch in state.patches ?? [] { fill(patch.rect, patch.rgb) }
        return try XCTUnwrap(ctx.makeImage())
    }
}
