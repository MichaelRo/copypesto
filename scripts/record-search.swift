// SPDX-License-Identifier: MIT
import AVFoundation
import ScreenCaptureKit

final class Recording: NSObject, SCRecordingOutputDelegate {
    let finished = AsyncStream<Void>.makeStream()

    func recordingOutputDidFinishRecording(_: SCRecordingOutput) {
        finished.continuation.finish()
    }

    func recordingOutput(_: SCRecordingOutput, didFailWithError error: Error) {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
}

@main
enum RecordSearch {
    static func main() async {
        guard CommandLine.arguments.count == 3 else { exit(2) }
        do {
            try await capture()
        } catch {
            FileHandle.standardError.write(Data("Recording failed: \(error)\n".utf8))
            exit(1)
        }
    }

    /// Ten seconds, or until SIGINT when the caller asks for that.
    private static func untilStopped() async {
        guard ProcessInfo.processInfo.environment["PESTO_RECORD_UNTIL_STOPPED"] == "1" else {
            try? await Task.sleep(for: .seconds(10))
            return
        }
        signal(SIGINT, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGINT)
        await withCheckedContinuation { stopped in
            source.setEventHandler { stopped.resume() }
            source.resume()
        }
        source.cancel()
    }

    private static func capture() async throws {
        let region = CommandLine.arguments[1].split(separator: ",").compactMap { Int($0) }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard region.count == 4,
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { exit(1) }
        let rect = CGRect(x: region[0], y: region[1], width: region[2], height: region[3])
        guard display.frame.contains(rect) else { exit(1) }
        let filter: SCContentFilter
        if let bundleID = ProcessInfo.processInfo.environment["PESTO_RECORDING_BUNDLE_ID"] {
            let apps = content.applications.filter { $0.bundleIdentifier == bundleID }
            guard !apps.isEmpty else { exit(1) }
            filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        } else {
            filter = SCContentFilter(display: display, excludingWindows: [])
        }
        let config = SCStreamConfiguration()
        guard filter.pointPixelScale == 2 else { exit(1) }
        config.sourceRect = rect
        config.width = region[2] * 2
        config.height = region[3] * 2
        config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        let options = SCRecordingOutputConfiguration()
        options.outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
        options.outputFileType = .mov
        let delegate = Recording()
        let output = SCRecordingOutput(configuration: options, delegate: delegate)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        print("Recording started")
        fflush(stdout)
        await untilStopped()
        try await stream.stopCapture()
        let timeout = Task {
            try await Task.sleep(for: .seconds(15))
            FileHandle.standardError.write(Data("Recording did not finalize.\n".utf8))
            exit(1)
        }
        defer { timeout.cancel() }
        for await _ in delegate.finished.stream {}
    }
}
