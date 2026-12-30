import Foundation

func check(_ cond: @autoclosure () -> Bool, _ msg: String) {
    if !cond() {
        fputs("FAIL: \(msg)\n", stderr)
        exit(1)
    }
}

@main
struct DamDamTestRunner {
    static func main() {
        // 1. TinyASREngine.joinWords
        let words = [
            TinyWord(text: "سلام", start: nil, end: nil, join: false),
            TinyWord(text: "دنیا", start: nil, end: nil, join: false),
            TinyWord(text: "!", start: nil, end: nil, join: true),
            TinyWord(text: "\n", start: nil, end: nil, join: true),
            TinyWord(text: "DamDam", start: nil, end: nil, join: false),
        ]
        let joined = TinyASREngine.joinWords(words)
        check(joined == "سلام دنیا!\nDamDam", "joinWords produced '\(joined)'")

        // 2. Spring1D convergence & dt clamping
        var spring = Spring1D(value: 0.0, target: 10.0, stiffness: 120, damping: 14)
        for _ in 0..<180 {
            spring.step(dt: 1.0 / 60.0)
        }
        check(abs(spring.value - 10.0) < 0.05, "Spring1D did not converge: \(spring.value)")
        check(spring.value.isFinite, "Spring1D value is not finite")

        // 3. VoicePhysicsModel audio reactivity & clamping
        let physics = VoicePhysicsModel()
        physics.reset(phase: .listening)
        physics.ingestAudio(level: 0.75, pitch: 0.90)
        for i in 1...30 {
            physics.step(now: CFAbsoluteTimeGetCurrent() + Double(i) * (1.0 / 60.0))
        }
        check(physics.level.value > 0.2, "VoicePhysicsModel level did not rise: \(physics.level.value)")
        check(physics.mouthOpen.target > 0.5, "High pitch/level should trigger curious 'o' mouth")
        check(physics.nodY.value >= -5.0 && physics.nodY.value <= 7.0, "nodY out of bounds: \(physics.nodY.value)")

        physics.ingestAudio(level: 0.25, pitch: 0.15)
        check(physics.pitch.target < -0.5, "Low pitch should set negative pitch target")

        // 4. HUDState RTL/LTR detection & 24-token cap
        let hudState = HUDState()
        hudState.setLiveText("سلام این یک تست فارسی است")
        check(hudState.isRTL == true, "Persian text should be RTL")
        hudState.setLiveText("Hello this is an English test")
        check(hudState.isRTL == false, "English text should be LTR")

        let thirtyWords = (1...30).map { "w\($0)" }.joined(separator: " ")
        hudState.setLiveText(thirtyWords)
        check(hudState.words.count == 24, "HUDState.words should cap at 24 tail tokens, got \(hudState.words.count)")

        print("ALL_DAMDAM_TESTS_PASSED (4/4 suites)")
    }
}
