// config_file_test: audio8dj.conf round trip and loopback parsing for the menu bar app.

@main
struct ConfigFileTest {
    /// Checks parse, render, profiles and loopback output parsing; a failed precondition traps.
    static func main() {
        let parsed = ConfigFile.parse("# c\nuframes=8\nfoo=1\npreset=low\n")
        precondition(parsed.preset == "low")
        precondition(parsed.values["uframes"] == 8)
        precondition(parsed.values["foo"] == nil, "unknown keys are not values")

        let rendered = ConfigFile.render(LatencyConfig(preset: nil, values: ["nbuf": 3, "uframes": 8]),
                                         preserving: "# c\nfoo=1\nnbuf=4\n")
        let lines = rendered.split(separator: "\n").map(String.init)
        precondition(lines.contains("# c") && lines.contains("foo=1"))
        precondition(lines.filter { $0.hasPrefix("nbuf=") } == ["nbuf=3"])
        precondition(lines.contains("uframes=8"))
        precondition(!lines.contains { $0.hasPrefix("preset=") })

        let withPreset = ConfigFile.render(LatencyConfig(preset: "fast", values: [:]),
                                           preserving: "preset=safe\nin_margin_us=100\n")
        let presetLines = withPreset.split(separator: "\n").map(String.init)
        precondition(presetLines.last == "preset=fast")
        precondition(presetLines.filter { $0.hasPrefix("preset=") }.count == 1)
        precondition(!presetLines.contains("in_margin_us=100"), "the app owns the latency keys")

        // Profiles fill in the same numbers the driver uses.
        precondition(ConfigFile.profile("fast") == ["uframes": 8, "nbuf": 3, "in_margin_us": 500])
        precondition(ConfigFile.profile("safe")?["uframes"] == 16)
        precondition(ConfigFile.profile("nope") == nil)

        let output = """
        latency:
          hardware path (output sample time -> input sample time): 101 frames = 2.104 ms (correlation 0.99)
          round trip as seen by apps ~ 322 frames = 6.71 ms
        """
        let hw = ConfigFile.hwLatencyUs(fromLoopbackOutput: output)
        precondition(hw?.inUs == 1052 && hw?.outUs == 1052)
        precondition(ConfigFile.hwLatencyUs(fromLoopbackOutput: "garbage") == nil)
        // The app measures two routes: the mean of those with a result.
        let other = output.replacingOccurrences(of: "2.104 ms", with: "2.304 ms")
        let both = ConfigFile.hwLatencyUs(fromLoopbackOutputs: [output, other])
        precondition(both?.inUs == 1102 && both?.outUs == 1102)
        precondition(ConfigFile.hwLatencyUs(fromLoopbackOutputs: ["garbage", other])?.inUs == 1152)
        precondition(ConfigFile.hwLatencyUs(fromLoopbackOutputs: ["garbage", ""]) == nil)
        // a8dj-benchmark's last lines: the recommendation spelled out as custom values.
        let benchmark = "Recommended: custom, low + in_nbuf=6 (8.3 ms at buffer 32)\nrecommend: low in_nbuf=6\nreport: /x.md\n"
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: benchmark) == ["uframes": 8, "nbuf": 4, "in_nbuf": 6])
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: mid\n") == ["uframes": 16, "nbuf": 3])
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: low nbuf=5\n") == ["uframes": 8, "nbuf": 5])
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: fast\n")
                     == ["uframes": 8, "nbuf": 3, "in_margin_us": 500])
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "Recommended: none confirmed: …\nreport: /x.md\n") == nil)
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: turbo\n") == nil, "unknown preset")
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: low foo=1\n") == nil, "unknown key")
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: low hw_latency_in_us=5\n") == nil,
                     "not a latency setting")
        precondition(ConfigFile.recommendation(fromBenchmarkOutput: "recommend: low nbuf=x\n") == nil)
        // Per-device names: read and written by serial number, other lines kept.
        let names = "name=Studio\nname.SN-A = Live \nname.SN-B=Other\n# name.SN-A=Old\n"
        precondition(ConfigFile.name(for: "SN-A", in: names) == "Live")
        precondition(ConfigFile.name(for: "SN-C", in: names) == nil, "the default is not the device's own name")
        precondition(ConfigFile.name(for: "SN-A", in: "name.SN-A=\n") == nil)
        let renamed = ConfigFile.renderName("Stage", for: "SN-A", preserving: names)
        precondition(renamed == "name=Studio\nname.SN-A=Stage\nname.SN-B=Other\n# name.SN-A=Old\n")
        precondition(ConfigFile.renderName(" Two\nLines ", for: "SN-C", preserving: "uframes=8")
                     == "uframes=8\nname.SN-C=Two\n")
        precondition(ConfigFile.renderName("", for: "SN-A", preserving: "name.SN-A=Live\nname.SN-A=Dup\nnbuf=3\n")
                     == "nbuf=3\n")

        precondition(!ConfigFile.midiOff("midi_in", in: ""), "a missing line means on")
        precondition(ConfigFile.midiOff("midi_in", in: "midi_in = 0\n"))
        precondition(!ConfigFile.midiOff("midi_in", in: "midi_in=0\nmidi_in=1\n"), "the last line wins")
        precondition(!ConfigFile.midiOff("midi_in", in: "# midi_in=0\nmidi_out=0\n"))
        let midi = ConfigFile.renderLine(key: "midi_out", value: "0", preserving: "name=Live\nmidi_out=1\nmidi_out=0\n")
        precondition(midi == "name=Live\nmidi_out=0\n")
        precondition(ConfigFile.renderLine(key: "midi_out", value: "", preserving: midi) == "name=Live\n")
        let latency = ConfigFile.render(LatencyConfig(preset: "low", values: [:]), preserving: "midi_in=0\nmidi_out_rate=900\n")
        precondition(latency.contains("midi_in=0\n") && latency.contains("midi_out_rate=900\n"), "latency save keeps MIDI lines")
        print("PASS: config parse/render keeps unknown lines, presets, profiles, loopback latency parse, device names, MIDI switches")
    }
}
