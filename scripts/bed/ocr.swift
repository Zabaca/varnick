// The test bed's eyes (scripts/bed/bed.py): prints the text in a screenshot, one line each, as `x y width height<TAB>text` in the picture's own
// pixels from the top left, which are the coordinates a click takes. Apple's Vision, on this Mac: nothing is sent anywhere.
//
// Read whole, then in four overlapping quarters, each enlarged: in one pass over the whole screen a short line of 13-point terminal text is now and
// then missed altogether, which would fail a check on a screen that is right. A line read twice is printed twice.
import CoreGraphics
import Foundation
import ImageIO
import Vision

guard CommandLine.arguments.count == 2,
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    FileHandle.standardError.write(Data("error: ocr: give one readable picture\n".utf8))
    exit(2)
}

func fail(_ why: String) -> Never {
    FileHandle.standardError.write(Data("error: ocr: \(why)\n".utf8))
    exit(1)
}

func read(_ part: CGRect) {
    let size = CGSize(width: part.width * 2, height: part.height * 2)
    let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.interpolationQuality = .high
    guard let cropped = image.cropping(to: part) else { fail("couldn't crop the picture") }
    context?.draw(cropped, in: CGRect(origin: .zero, size: size))
    guard let enlarged = context?.makeImage() else { fail("couldn't enlarge the picture") }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Terminal text is not prose: correction would turn a marker or a command into a word.
    request.usesLanguageCorrection = false
    request.minimumTextHeight = 0
    do { try VNImageRequestHandler(cgImage: enlarged).perform([request]) } catch { fail(error.localizedDescription) }
    for observation in request.results ?? [] {
        guard let best = observation.topCandidates(1).first else { continue }
        // Vision's box is a fraction of what it was given, from the bottom left.
        let box = observation.boundingBox
        let x = part.minX + box.minX * part.width, y = part.minY + (1 - box.maxY) * part.height
        print("\(Int(x)) \(Int(y)) \(Int(box.width * part.width)) \(Int(box.height * part.height))\t\(best.string)")
    }
}

let width = CGFloat(image.width), height = CGFloat(image.height)
read(CGRect(x: 0, y: 0, width: width, height: height))
for x in [CGFloat(0), 0.45] {
    for y in [CGFloat(0), 0.45] {
        read(CGRect(x: (x * width).rounded(), y: (y * height).rounded(), width: (0.55 * width).rounded(.down), height: (0.55 * height).rounded(.down)))
    }
}
