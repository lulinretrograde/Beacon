import Testing
@testable import BeaconCore

struct MicrophoneTests {
    private let own = Microphone(id: "own", name: "MacBook Air Microphone", isBuiltIn: true)
    private let pods = Microphone(id: "pods", name: "AirPods Pro", isBuiltIn: false)
    private let yeti = Microphone(id: "yeti", name: "Yeti Stereo Microphone", isBuiltIn: false)
    private let nano = Microphone(id: "nano", name: "Yeti Nano", isBuiltIn: false)

    private func pick(_ setting: String, _ all: [Microphone], default id: String? = "pods") throws -> String? {
        try MicrophoneChoice(setting).pick(from: all, defaultID: id)?.id
    }

    @Test func settings() throws {
        #expect(try MicrophoneChoice("Builtin") == .builtIn)
        #expect(try MicrophoneChoice("default") == .systemDefault)
        #expect(try MicrophoneChoice(" Yeti ") == .named("Yeti"))
        #expect(throws: ConfigError.self) { try MicrophoneChoice(" ") }
    }

    @Test func eachKindOfSetting() throws {
        let all = [pods, yeti, own]
        #expect(try pick("builtin", all) == "own")
        #expect(try pick("default", all) == "pods")
        #expect(try pick("yETI", all) == "yeti")
    }

    @Test func fallbacks() throws {
        #expect(try pick("builtin", [yeti, pods]) == "pods")
        #expect(try pick("yeti", [own, pods]) == "pods")
        #expect(try pick("default", [own, yeti], default: "gone") == "own")
        #expect(try pick("default", [own], default: nil) == "own")
        #expect(try pick("builtin", []) == nil)
    }

    @Test func onlyAMissingNameIsWorthANotice() throws {
        #expect(try MicrophoneChoice("yeti").isMissing(from: [own, pods]))
        #expect(try !MicrophoneChoice("yeti").isMissing(from: [own, yeti]))
        #expect(try !MicrophoneChoice("builtin").isMissing(from: [pods]))
        #expect(try !MicrophoneChoice("default").isMissing(from: []))
    }

    @Test func twoNamesThatMatch() throws {
        #expect(try pick("yeti", [yeti, nano]) == "yeti")
        #expect(try pick("yeti", [yeti, nano], default: "nano") == "nano")
        #expect(try pick("yeti nano", [yeti, nano], default: "yeti") == "nano")
        let plain = Microphone(id: "plain", name: "Yeti", isBuiltIn: false)
        #expect(try pick("yeti", [yeti, nano, plain], default: "nano") == "plain")
    }
}
