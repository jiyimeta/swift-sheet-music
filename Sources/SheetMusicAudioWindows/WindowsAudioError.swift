/// Why the Windows audio backend could not do what was asked.
public enum WindowsAudioError: Error, CustomStringConvertible {
    /// A WASAPI call failed; `hresult` is its HRESULT.
    case device(call: String, hresult: Int32)
    /// The synth refused: `what` names the step.
    case synth(String)

    public var description: String {
        switch self {
        case let .device(call, hresult):
            "\(call) failed (HRESULT 0x\(String(UInt32(bitPattern: hresult), radix: 16, uppercase: true)))"
        case let .synth(what):
            "synth: \(what)"
        }
    }
}
