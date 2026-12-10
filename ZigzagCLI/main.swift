import AppKit
import Darwin

// The `zigzag` command (#214): a thin client of Zigzag's MCP server, over a socket only this signed binary may use.

func fail(_ message: String, _ code: CLIExit) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code.rawValue)
}

/// This binary's own path with links resolved, so a link in ~/.local/bin finds the app it points into.
func executablePath() -> String? {
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    var buffer = [CChar](repeating: 0, count: Int(size) + 1)
    guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
    guard let real = realpath(buffer, nil) else { return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } }
    defer { free(real) }
    return String(cString: real)
}

let invocation: CLIInvocation
switch CLIParser.parse(Array(CommandLine.arguments.dropFirst())) {
case .failure(let error): fail(error.message, .usage)
case .success(let parsed): invocation = parsed
}

let app = executablePath().flatMap(CLIWire.appBundle(ofExecutable:))
let info = app.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }
let bundleID = info?["CFBundleIdentifier"] as? String
let version = info?["CFBundleShortVersionString"] as? String ?? "0"

let tool: String, arguments: [String: JSON]
switch invocation.action {
case .help: print(CLIText.help); exit(0)
case .version: print("zigzag \(version)"); exit(0)
case .skill: print(CLIText.skill(version: version)); exit(0)
case .tool(let name, let args): (tool, arguments) = (name, args)
}

guard app != nil, let bundleID else {
    fail("zigzag runs from inside Zigzag.app, or a link to it. Install it with Zigzag › Install Command Line Tool….", .failed)
}

var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent(CLIWire.supportFolderName(bundleID: bundleID), isDirectory: true)
#if DEBUG
// A test copy's own data folder, as Paths has it.
if let custom = ProcessInfo.processInfo.environment["ZIGZAG_DATA_DIR"], !custom.isEmpty { folder = URL(fileURLWithPath: custom, isDirectory: true) }
#endif
let socketPath = folder.appendingPathComponent(CLIWire.socketName).path

func notReachable() -> Never {
    if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
        fail("Zigzag isn't open. Ask the person to open it, with Settings › Automation › Let AI apps use Zigzag on.", .unreachable)
    }
    fail("AI apps are off in Zigzag. Only the person can turn them on, in Settings › Automation › Let AI apps use Zigzag.", .unreachable)
}

let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
guard socketFD >= 0 else { fail("Couldn't make a socket.", .failed) }
var noSignal: Int32 = 1
setsockopt(socketFD, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
// Longer than the server's 60 seconds for a tool, so its answer about the time comes through.
var wait = timeval(tv_sec: 90, tv_usec: 0)
setsockopt(socketFD, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
setsockopt(socketFD, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))

var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
let pathBytes = Array(socketPath.utf8)
guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else { fail("Zigzag's folder is too deep for its socket: \(socketPath)", .failed) }
withUnsafeMutableBytes(of: &address.sun_path) { raw in
    raw.copyBytes(from: pathBytes)
    raw[pathBytes.count] = 0
}
address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
let connected = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(socketFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
if connected != 0 { notReachable() }

let request = CLIWire.request(tool: tool, arguments: arguments, version: version)
var sent = 0
while sent < request.count {
    let wrote = request.withUnsafeBytes { write(socketFD, $0.baseAddress! + sent, request.count - sent) }
    if wrote <= 0 { fail("Zigzag closed the connection before taking the command. It may have refused it.", .refused) }
    sent += wrote
}

var received = Data()
var chunk = [UInt8](repeating: 0, count: 64 * 1024)
var answer: CLIWire.Answer?
readLoop: while true {
    let count = read(socketFD, &chunk, chunk.count)
    if count > 0 {
        received.append(contentsOf: chunk[0..<count])
        switch CLIWire.answer(received) {
        case .incomplete: continue
        case .invalid: break readLoop
        case .answer(let whole): answer = whole; break readLoop
        }
    }
    if count < 0, errno == EAGAIN || errno == EWOULDBLOCK { fail("Zigzag didn't answer in time.", .failed) }
    break
}
close(socketFD)
guard let answer else {
    if received.isEmpty { fail("Zigzag closed the connection without an answer. Only Zigzag's own zigzag command may use it.", .refused) }
    fail("Zigzag's answer couldn't be read.", .failed)
}

var picturePath: String?
if let picture = CLIOutput.picture(in: answer) {
    let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
    let url = invocation.output.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        ?? FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-screenshot-\(stamp).png")
    do { try picture.write(to: url) } catch { fail("Couldn't save the picture to \(url.path): \(error.localizedDescription)", .failed) }
    picturePath = url.standardizedFileURL.path
}

let outcome = CLIOutput.outcome(answer, tool: tool, json: invocation.json, picturePath: picturePath)
if !outcome.stdout.isEmpty { FileHandle.standardOutput.write(Data(outcome.stdout.utf8)) }
if !outcome.stderr.isEmpty { FileHandle.standardError.write(Data((outcome.stderr + "\n").utf8)) }
exit(outcome.exit.rawValue)
