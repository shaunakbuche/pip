import AppKit
import AVFoundation
import Speech

/// Hold Fn to talk. Let go and the words are typed where the cursor is.
/// Speech is worked out on this Mac when the English model is installed. Off in the settings.
final class Dictation {
    static let shared = Dictation()
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latest = ""
    private var recording = false
    private var pressedAt = Date.distantPast
    private var session = 0
    private var giveUp: DispatchWorkItem?
    private var tap: CFMachPort?
    private var retry: Timer?

    func start() {
        ask()
        if !listen() {
            // Input Monitoring isn't allowed yet. Keep checking until it is.
            retry = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] timer in
                if self?.listen() == true { timer.invalidate(); self?.retry = nil }
            }
        }
    }

    func stop() {
        retry?.invalidate()
        retry = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if recording {
            recording = false
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        reset()
    }

    private func ask() {
        if !CGPreflightListenEventAccess() { CGRequestListenEventAccess() }
        if !AXIsProcessTrusted() { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) }
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        SFSpeechRecognizer.requestAuthorization { _ in }
    }

    /// Watches the Fn key for presses and releases. Needs Input Monitoring, and it doesn't see what else you type.
    private func listen() -> Bool {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, kind, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<Dictation>.fromOpaque(refcon).takeUnretainedValue()
            if kind == .tapDisabledByTimeout || kind == .tapDisabledByUserInput {
                if let tap = me.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else if event.getIntegerValueField(.keyboardEventKeycode) == 63 {   // The Fn key.
                let down = event.flags.contains(.maskSecondaryFn)
                DispatchQueue.main.async { me.fn(down) }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = port
        if let source = CFMachPortCreateRunLoopSource(nil, port, 0) { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    private func fn(_ down: Bool) {
        if down, !recording { begin() } else if !down, recording { end() }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable, SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        giveUp?.cancel()
        session += 1
        let mine = session
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in req.append(buffer) }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return
        }
        pressedAt = Date()
        latest = ""
        request = req
        recording = true
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, mine == self.session else { return }
                if let result { self.latest = result.bestTranscription.formattedString }
                if result?.isFinal == true || (error != nil && !self.recording) { self.landed(mine) }
            }
        }
    }

    private func end() {
        recording = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        if Date().timeIntervalSince(pressedAt) < 0.25 { reset(); return }   // A tap, not a talk.
        let mine = session
        let work = DispatchWorkItem { [weak self] in self?.landed(mine) }   // In case the last result never comes.
        giveUp = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func landed(_ mine: Int) {
        guard mine == session, task != nil else { return }
        giveUp?.cancel()
        giveUp = nil
        let words = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        task = nil
        request = nil
        if !words.isEmpty { type(words) }
    }

    private func reset() {
        giveUp?.cancel()
        giveUp = nil
        session += 1
        task?.cancel()
        task = nil
        request = nil
    }

    /// Puts the words on the clipboard, presses Command-V, then puts back what was there.
    private func type(_ words: String) {
        let board = NSPasteboard.general
        let saved = board.string(forType: .string)
        board.clearContents()
        board.setString(words, forType: .string)
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if let saved {
                board.clearContents()
                board.setString(saved, forType: .string)
            }
        }
    }
}
