import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Decoding, resizing and encoding of screenshots.
public enum ImagePreprocessor {
    /// Pixel size of an encoded image, or nil if it cannot be decoded.
    public static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return CGSize(width: width, height: height)
    }

    /// Re-encodes the image as PNG, shrinking it so its longest edge is at most
    /// `maxDimension` pixels. Language models gain nothing from bigger images and
    /// get slower; Apple Vision gets the original instead.
    public static func pngData(from data: Data, maxDimension: Int) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = pixelSize(of: data)
        else { throw GrabGistError.invalidImage }

        let longest = Int(max(size.width, size.height))
        let image: CGImage?
        if longest > maxDimension {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDimension,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        guard let image else { throw GrabGistError.invalidImage }
        return try encodePNG(image)
    }

    public static func encodePNG(_ image: CGImage) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw GrabGistError.invalidImage
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw GrabGistError.invalidImage }
        return output as Data
    }
}

/// Draws text into a PNG. Used for test fixtures and `grabgist sample`.
/// Tabs split a line into cells that are drawn at shared column positions, like a table.
/// An empty line leaves a blank row (a paragraph gap).
public enum TextImageRenderer {
    public static func png(
        lines: [String],
        fontName: String = "Helvetica",
        fontSize: CGFloat = 32,
        padding: CGFloat = 40,
        lineSpacing: CGFloat = 1.5,
        columnGap: CGFloat = 80
    ) throws -> Data {
        let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let rows: [[CTLine]] = lines.map { line in
            line.components(separatedBy: "\t").map {
                CTLineCreateWithAttributedString(NSAttributedString(string: $0, attributes: attributes))
            }
        }
        func width(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }

        // Column x positions: only rows with tabs define columns.
        let columnCount = rows.map(\.count).max() ?? 1
        var columnX = [padding]
        for column in 0..<max(columnCount - 1, 0) {
            let widest = rows.filter { $0.count > 1 && $0.count > column }.map { width($0[column]) }.max() ?? 0
            columnX.append(columnX[column] + widest + columnGap)
        }
        let widestRow = rows.map { row in
            row.count == 1 ? padding + width(row[0]) : columnX[row.count - 1] + width(row[row.count - 1])
        }.max() ?? 0

        let lineHeight = fontSize * lineSpacing
        let width = Int(ceil(widestRow + padding))
        let height = Int(ceil(lineHeight * CGFloat(max(lines.count, 1)) + padding * 2))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { throw GrabGistError.invalidImage }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, row) in rows.enumerated() {
            let baseline = CGFloat(height) - padding - lineHeight * CGFloat(index + 1) + (lineHeight - fontSize) / 2
            for (column, cell) in row.enumerated() {
                context.textPosition = CGPoint(x: row.count == 1 ? padding : columnX[column], y: baseline)
                CTLineDraw(cell, context)
            }
        }
        guard let image = context.makeImage() else { throw GrabGistError.invalidImage }
        return try ImagePreprocessor.encodePNG(image)
    }
}
