import Common

protocol CmdIo: AnyObject {
    var stdout: [String] { get set }
    var stderr: [String] { get set }
}

extension CmdIo {
    @discardableResult func out(_ msg: String) -> IoSideEffect { stdout.append(msg); return .instance }
    @discardableResult func err(_ msg: String) -> IoSideEffect { stderr.append(msg); return .instance }
    @discardableResult func out(_ msg: [String]) -> IoSideEffect { stdout += msg; return .instance }
    // periphery:ignore
    @discardableResult func err(_ msg: [String]) -> IoSideEffect { stderr += msg; return .instance }
}

final class CmdIoImpl: CmdIo {
    var stdout: [String] = []
    var stderr: [String] = []
}

struct CmdResult: Equatable {
    let stdout: [String]
    let stderr: [String]
    let exitCode: Int32ExitCode
}
