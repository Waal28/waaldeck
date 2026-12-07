import AppKit
import SwiftTerm
import SwiftUI

struct TerminalCanvasView: NSViewRepresentable {
    let terminalView: TerminalView

    func makeNSView(context: Context) -> TerminalView {
        terminalView
    }

    func updateNSView(_ nsView: TerminalView, context: Context) {}
}
