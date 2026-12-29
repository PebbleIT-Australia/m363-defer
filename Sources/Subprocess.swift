import Foundation

/// Runs a command-line tool off the main thread, stopping it if it runs too long.
enum Subprocess {
    struct Result: Sendable {
        /// What it wrote to standard output, unless that went to a file.
        let output: Data
        let status: Int32
        /// It ended on its own rather than being stopped.
        let exitedNormally: Bool
    }

    /// How long a tool has to end once stopped, before it is ended by force.
    private static let killDelay: TimeInterval = 5

    /// Runs `path` with `arguments` and returns when it ends, or nil if it couldn't be started. It is
    /// stopped if still running after `timeout`. Standard output and error go to `outputFile` when
    /// given; otherwise output is returned and errors are discarded. `onStart` gets its process ID.
    static func run(_ path: String, arguments: [String], timeout: TimeInterval,
                    qos: DispatchQoS.QoSClass = .utility, outputFile: FileHandle? = nil,
                    onStart: (@Sendable (Int32) -> Void)? = nil) async -> Result? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: qos).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                let pipe = outputFile == nil ? Pipe() : nil
                process.standardOutput = outputFile ?? pipe
                process.standardError = outputFile ?? FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(returning: nil)
                    return
                }
                onStart?(process.processIdentifier)
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    guard process.isRunning else { return }
                    process.terminate()
                    // One that ignores that would otherwise hold up its caller for good.
                    DispatchQueue.global().asyncAfter(deadline: .now() + killDelay) {
                        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    }
                }
                let output = pipe?.fileHandleForReading.readDataToEndOfFile() ?? Data()
                process.waitUntilExit()
                continuation.resume(returning: Result(output: output, status: process.terminationStatus,
                                                      exitedNormally: process.terminationReason == .exit))
            }
        }
    }
}
