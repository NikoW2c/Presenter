// Zeichnet das App-Icon: rotes P mit Schatten auf hellem, abgerundetem Quadrat. Aufruf: swift icon.swift ziel.png
import Cocoa
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let inset: CGFloat = 100, rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let shape = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(white: 1, alpha: 1), ending: NSColor(white: 0.88, alpha: 1))!.draw(in: shape, angle: -90)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
    shadow.shadowOffset = NSSize(width: 18, height: -24)
    shadow.shadowBlurRadius = 30
    let p = NSAttributedString(string: "P", attributes: [
        .font: NSFont.systemFont(ofSize: 640, weight: .black),
        .foregroundColor: NSColor(calibratedRed: 0.90, green: 0.12, blue: 0.14, alpha: 1),
        .shadow: shadow,
    ])
    let b = p.size()
    p.draw(at: NSPoint(x: (size - b.width) / 2 + 10, y: (size - b.height) / 2 + 10))
    return true
}
let rep = NSBitmapImageRep(cgImage: img.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
