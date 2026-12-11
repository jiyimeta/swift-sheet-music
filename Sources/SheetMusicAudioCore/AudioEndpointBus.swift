/// How an audio endpoint reaches the computer: what a host needs to tell the machine's own microphone from a Bluetooth
/// headset's, whose microphone, once recorded from, drops the headset into its hands-free profile for both directions.
public enum AudioEndpointBus: Sendable, Hashable {
    /// The computer's own audio hardware: its speaker and microphone, and the jacks on it.
    case builtIn
    /// A Bluetooth device, classic or LE, its hands-free endpoint included.
    case bluetooth
    /// A USB device.
    case usb
    /// Anything else, or a bus that could not be read: an audio interface on another bus, a virtual device.
    case unknown

    /// The bus a Windows endpoint's device node says it is on: `PKEY_Device_EnumeratorName`, the bus driver that
    /// enumerated it. Case-insensitive, as Windows treats enumerator names.
    ///
    /// - `BTHENUM` (classic Bluetooth), `BTHHFENUM` (its hands-free endpoint), `BTHLEDEVICE` / `BTHLE` (Bluetooth LE):
    ///   bluetooth.
    /// - `USB`: usb.
    /// - `HDAUDIO` (High Definition Audio), `INTELAUDIO` (Intel Smart Sound), `ACPI`: the machine's own hardware.
    /// - Anything else, the empty name included: unknown.
    public init(windowsEnumeratorName name: String) {
        switch name.uppercased() {
        case "BTHENUM", "BTHHFENUM", "BTHLEDEVICE", "BTHLE": self = .bluetooth
        case "USB": self = .usb
        case "HDAUDIO", "INTELAUDIO", "ACPI": self = .builtIn
        default: self = .unknown
        }
    }
}
