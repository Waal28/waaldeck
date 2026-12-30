import AppKit
import Foundation
import SwiftTerm
import WaalDeckCore

@MainActor
final class TerminalSlot: TerminalViewDelegate {
    let serverId: String
    let terminalView: TerminalView
    var cols = 100
    var rows = 26

    private weak var store: WorkspaceStore?
    private var openingOnType = false
    private var hasOnlyStandbyPrompt = false
    private var hasRealOutput = false
    private var lastStandbyCwd: String?

    init(serverId: String, store: WorkspaceStore) {
        self.serverId = serverId
        self.store = store

        let font = NSFont(name: "Menlo", size: 12)
            ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let options = TerminalOptions(scrollback: 5000)
        let tv = TerminalView(frame: .zero, font: font, options: options)
        tv.nativeBackgroundColor = NSColor(red: 0.035, green: 0.035, blue: 0.043, alpha: 1.0)
        tv.nativeForegroundColor = NSColor(red: 0.894, green: 0.894, blue: 0.906, alpha: 1.0)
        tv.caretColor = NSColor(red: 0.204, green: 0.827, blue: 0.600, alpha: 1.0)
        self.terminalView = tv
        tv.terminalDelegate = self
    }

    func focus() {
        terminalView.window?.makeFirstResponder(terminalView)
    }

    func showStandbyPromptIfNeeded(cwd: String) {
        guard !hasRealOutput else { return }
        let displayCwd = PathUtils.abbreviateHomePath(cwd)
        if hasOnlyStandbyPrompt && lastStandbyCwd == displayCwd {
            return
        }
        hasOnlyStandbyPrompt = true
        lastStandbyCwd = displayCwd
        let prompt = "\u{1B}[2J\u{1B}[3J\u{1B}[H"
            + "\u{1B}[38;5;244m[standby · 0 MB RAM — ketik perintah untuk mulai]\u{1B}[0m\r\n"
            + "\u{1B}[36m\(displayCwd)\u{1B}[0m \u{1B}[1;32m%\u{1B}[0m "
        terminalView.feed(text: prompt)
    }

    func prepareForLiveSession() {
        guard hasOnlyStandbyPrompt else { return }
        hasOnlyStandbyPrompt = false
        lastStandbyCwd = nil
        terminalView.feed(text: "\u{1B}[2J\u{1B}[3J\u{1B}[H")
    }

    func feedLiveChunk(_ chunk: String) {
        prepareForLiveSession()
        hasRealOutput = true
        terminalView.feed(text: chunk)
    }

    func clearTerminal(standbyCwdIfStopped: String?) {
        hasRealOutput = false
        hasOnlyStandbyPrompt = false
        lastStandbyCwd = nil
        terminalView.feed(text: "\u{1B}[2J\u{1B}[3J\u{1B}[H")
        if let cwd = standbyCwdIfStopped {
            showStandbyPromptIfNeeded(cwd: cwd)
        }
    }

    // MARK: - TerminalViewDelegate

    nonisolated func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        let safeCols = max(2, newCols)
        let safeRows = max(2, newRows)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.cols = safeCols
            self.rows = safeRows
            self.store?.ptyManager.resize(serverId: self.serverId, cols: safeCols, rows: safeRows)
        }
    }

    nonisolated func setTerminalTitle(source: TerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func send(source: TerminalView, data: ArraySlice<UInt8>) {
        let text = String(decoding: data, as: UTF8.self)
        Task { @MainActor [weak self] in
            guard let self, let store = self.store else { return }
            let state = store.status(for: self.serverId).state
            if state == .stopped || state == .error {
                if !self.openingOnType {
                    self.openingOnType = true
                    self.prepareForLiveSession()
                    store.openShell(serverId: self.serverId, initialInput: text)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                        self?.openingOnType = false
                    }
                } else {
                    store.ptyManager.write(serverId: self.serverId, data: text)
                }
                return
            }
            store.ptyManager.write(serverId: self.serverId, data: text)
        }
    }

    nonisolated func scrolled(source: TerminalView, position: Double) {}

    nonisolated func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
        guard let url = URL(string: link),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else { return }
        DispatchQueue.main.async {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func bell(source: TerminalView) {
        DispatchQueue.main.async {
            NSSound.beep()
        }
    }

    nonisolated func clipboardCopy(source: TerminalView, content: Data) {
        guard let str = String(data: content, encoding: .utf8) else { return }
        DispatchQueue.main.async {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(str, forType: .string)
        }
    }

    nonisolated func clipboardRead(source: TerminalView) -> Data? {
        nil
    }

    nonisolated func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    nonisolated func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}

@MainActor
final class TerminalViewRegistry {
    private var slots: [String: TerminalSlot] = [:]
    private weak var store: WorkspaceStore?

    func attach(store: WorkspaceStore) {
        self.store = store
    }

    func slot(for serverId: String) -> TerminalSlot {
        if let existing = slots[serverId] {
            return existing
        }
        guard let store else {
            fatalError("TerminalViewRegistry accessed before attach(store:)")
        }
        let created = TerminalSlot(serverId: serverId, store: store)
        slots[serverId] = created
        return created
    }

    func dimensions(for serverId: String) -> PtyDimensions {
        if let slot = slots[serverId] {
            return PtyDimensions(cols: slot.cols, rows: slot.rows)
        }
        return PtyDimensions(cols: 100, rows: 26)
    }

    func showStandbyPromptIfNeeded(serverId: String, cwd: String) {
        slot(for: serverId).showStandbyPromptIfNeeded(cwd: cwd)
    }

    func prepareForLiveSession(serverId: String) {
        slots[serverId]?.prepareForLiveSession()
    }

    func feed(serverId: String, chunk: String) {
        slot(for: serverId).feedLiveChunk(chunk)
    }

    func clear(serverId: String, standbyCwdIfStopped: String? = nil) {
        slot(for: serverId).clearTerminal(standbyCwdIfStopped: standbyCwdIfStopped)
    }

    func focus(serverId: String) {
        slot(for: serverId).focus()
    }

    func getSelection(for serverId: String) -> String? {
        slot(for: serverId).terminalView.getSelection()
    }

    @discardableResult
    func findNext(serverId: String, term: String) -> Bool {
        guard !term.isEmpty else { return false }
        return slot(for: serverId).terminalView.findNext(term, options: SearchOptions(), scrollToResult: true)
    }

    @discardableResult
    func findPrevious(serverId: String, term: String) -> Bool {
        guard !term.isEmpty else { return false }
        return slot(for: serverId).terminalView.findPrevious(term, options: SearchOptions(), scrollToResult: true)
    }

    func clearSearch(serverId: String) {
        slot(for: serverId).terminalView.clearSearch()
    }

    func remove(serverId: String) {
        slots.removeValue(forKey: serverId)
    }
}
