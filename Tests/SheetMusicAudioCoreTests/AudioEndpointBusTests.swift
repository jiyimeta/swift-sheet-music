import SheetMusicAudioCore
import Testing

/// A Windows endpoint's enumerator name read as its bus: what tells a host the PC's own microphone from a Bluetooth
/// headset's.
struct AudioEndpointBusTests {
    @Test(arguments: ["BTHENUM", "BTHHFENUM", "BTHLEDEVICE", "BTHLE", "bthenum", "BthHfEnum"])
    func bluetoothEnumeratorsReadAsBluetooth(_ name: String) {
        #expect(AudioEndpointBus(windowsEnumeratorName: name) == .bluetooth)
    }

    @Test(arguments: ["HDAUDIO", "INTELAUDIO", "ACPI", "HDAudio"])
    func theMachinesOwnAudioReadsAsBuiltIn(_ name: String) {
        #expect(AudioEndpointBus(windowsEnumeratorName: name) == .builtIn)
    }

    @Test(arguments: ["USB", "usb"])
    func usbReadsAsUSB(_ name: String) {
        #expect(AudioEndpointBus(windowsEnumeratorName: name) == .usb)
    }

    @Test(arguments: ["", "SWD", "ROOT", "PCI"])
    func anythingElseIsUnknown(_ name: String) {
        #expect(AudioEndpointBus(windowsEnumeratorName: name) == .unknown)
    }
}
