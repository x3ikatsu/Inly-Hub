// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Command-line tests for answers that shape themselves (pub-inlysi-shaped-answers).
// Not part of any app target. Run: bash Tools/ShapedAnswersEval/run.sh

import Foundation

@main
enum ShapedAnswersEval {
    static var failures = 0
    static var passed = 0
    static func expect(_ c: Bool, _ m: String) {
        if c { passed += 1 } else { failures += 1; fputs("FAIL \(m)\n", stderr) }
    }

    static func main() {
        // 1. Leave slider: "when should I leave for work at 9, 20 min walk" -> 8:30 to 8:40.
        let ask = ShapedRules.leaveAsk("when should I leave for work at 9, 20 min walk")
        expect(ask == ShapedRules.LeaveAsk(arrive: 540, trip: 20, mode: "walk", place: "work"), "leave ask parsed: \(String(describing: ask))")
        let leave = ShapedRules.leaveSpec(arrive: 540, trip: 20, mode: "walk", place: "work", from: .yourWords)
        expect(leave.line == "Leave between 8:30 AM and 8:40 AM.", "leave line: \(leave.line)")
        expect(leave.slider?.goodFrom == 510 && leave.slider?.goodTo == 520 && leave.slider?.value == 510, "leave window 8:30-8:40")
        expect(ShapedValidator.validate(leave, userText: "when should I leave for work at 9, 20 min walk", fromModel: false, calmAsked: false) != nil, "leave validates")
        if let s = leave.slider {
            expect(ShapedRules.leaveReadout(s, at: 510) == "Leave 8:30 AM · there by 8:50 AM · 10 min to spare", "readout 8:30: \(ShapedRules.leaveReadout(s, at: 510))")
            expect(ShapedRules.leaveReadout(s, at: 525).hasSuffix("5 min late"), "readout late")
        }
        let maps = ShapedRules.leaveSpec(arrive: 540, trip: 23, mode: "walk", place: "work", from: .appleMaps)
        expect(maps.line == "Leave between 8:27 AM and 8:37 AM." && maps.trip?.minutes == 23 && maps.source.from == .appleMaps, "Apple Maps minutes win: \(maps.line)")
        expect(ShapedRules.leaveAsk("I have work at 9, when should I leave?")?.trip == nil, "no trip typed -> needs Maps or usual trip")
        expect(ShapedRules.leaveAsk("what is 20% of 80") == nil, "math is not leave")

        // 2. Can't sleep -> breath surface, never tips; never for practical questions.
        let sleep = ShapedRules.sleep("I can't sleep")
        expect(sleep?.kind == .breath, "can't sleep -> breath")
        expect(sleep.flatMap { ShapedValidator.validate($0, userText: "I can't sleep", fromModel: false, calmAsked: true) } != nil, "breath validates when asked")
        expect(sleep.flatMap { ShapedValidator.validate($0, userText: "when should I leave", fromModel: false, calmAsked: false) } == nil, "breath refused for practical question")
        expect(ShapedRules.basic("when should I leave for work at 9, 20 min walk")?.kind != .breath, "practical never gets breath")
        expect(ShapedRules.sleep("what time is it") == nil, "no sleep for time")

        // 3. Choices.
        let ch = ShapedRules.choices("Should I go to the gym or rest tonight?")
        expect(ch?.options == ["Go to the gym", "Rest"], "choices: \(String(describing: ch?.options))")
        expect(ShapedRules.choices("pasta, tacos or sushi?")?.options?.count == 3, "three choices")
        expect(ShapedRules.choices("I don't know what to do or not") == nil, "vague 'or not' is not a choice")

        // 4. Checklist.
        expect(ShapedRules.checklist("what should I pack for the gym")?.items?.first == "Water bottle", "gym list")
        expect(ShapedRules.checklist("to do: laundry, call mom and groceries")?.items == ["Laundry", "Call mom", "Groceries"], "own list: \(String(describing: ShapedRules.checklist("to do: laundry, call mom and groceries")?.items))")

        // 5. Dial.
        expect(ShapedRules.dial("I want to focus for 40 minutes")?.dial?.value == 40, "dial 40")
        expect(ShapedRules.dial("start a pomodoro")?.dial?.value == 25, "dial default 25")

        // 6. Timeline.
        let tl = ShapedRules.timeline("plan my evening: gym at 6, dinner at 7:30, then read at 9")
        expect(tl?.steps?.map(\.at) == [18 * 60, 19 * 60 + 30, 21 * 60], "timeline times: \(String(describing: tl?.steps))")
        expect(tl?.steps?.map(\.label) == ["Gym", "Dinner", "Read"], "timeline labels: \(String(describing: tl?.steps?.map(\.label)))")

        // 7. Fuzzy.
        expect(ShapedRules.nudge("a little later") == .later, "fuzzy later")
        expect(ShapedRules.nudge("less intense") == .lessRain, "fuzzy less intense")
        if let later = ShapedRules.apply(.later, to: leave) { expect(later.slider?.value == 515, "later +5") } else { expect(false, "later applies") }
        var edge = leave; let edgeMax = leave.slider!.max; edge.slider?.value = edgeMax
        expect(ShapedRules.apply(.later, to: edge)?.slider?.value == edge.slider?.max, "fuzzy clamps, never fails")
        expect(ShapedRules.apply(.slower, to: sleep!)?.breath?.exhale == 7, "slower breath")
        expect(ShapedRules.apply(.later, to: sleep!) == nil, "nudge that doesn't fit is ignored")

        // 8. Validator: crisis first, no medical, no 'steady', model kind limits, junk JSON.
        expect(ShapedValidator.validate(ch!, userText: "I want to kill myself", fromModel: false, calmAsked: false) == nil, "crisis turn -> no shaped answer")
        var med = ch!; med.line = "This will treat your anxiety disorder."
        expect(ShapedValidator.validate(med, userText: "gym or rest", fromModel: false, calmAsked: false) == nil, "medical claim refused")
        var st = ch!; st.line = "Stay steady and pick one."
        expect(ShapedValidator.validate(st, userText: "gym or rest", fromModel: false, calmAsked: false) == nil, "'steady' refused")
        let good = #"Sure! {"v":1,"kind":"compare","line":"Two good options.","source":{"from":"model","sure":"medium"},"cards":[{"title":"Job A","points":["Higher pay"]},{"title":"Job B","points":["Shorter commute"]}]}"#
        expect(ShapedValidator.decodeModel(good, userText: "compare job a vs job b")?.kind == .compare, "model compare ok")
        let sliderFromModel = #"{"v":1,"kind":"leaveSlider","line":"Leave at 8","source":{"from":"model","sure":"high"},"slider":{"min":480,"max":520,"value":500,"goodFrom":490,"goodTo":500,"arrive":540,"trip":20,"mode":"walk","place":"work"}}"#
        expect(ShapedValidator.decodeModel(sliderFromModel, userText: "when should i leave") == nil, "model may not emit leave slider")
        let breathFromModel = #"{"v":1,"kind":"breath","line":"Breathe","source":{"from":"model","sure":"high"},"breath":{"inhale":4,"exhale":6,"rain":0.5}}"#
        expect(ShapedValidator.decodeModel(breathFromModel, userText: "what should i eat") == nil, "model may not emit breath")
        let low = #"{"v":1,"kind":"choices","line":"Maybe","source":{"from":"model","sure":"low"},"options":["A","B"]}"#
        expect(ShapedValidator.decodeModel(low, userText: "a or b") == nil, "low confidence -> plain text")
        expect(ShapedValidator.decodeModel("{not json", userText: "x") == nil, "invalid JSON -> plain text")
        let unknown = #"{"v":1,"kind":"webview","line":"x","source":{"from":"model","sure":"high"}}"#
        expect(ShapedValidator.decodeModel(unknown, userText: "x") == nil, "unknown part -> plain text")
        let tooMany = #"{"v":1,"kind":"choices","line":"Pick","source":{"from":"model","sure":"high"},"options":["a","b","c","d","e"]}"#
        expect(ShapedValidator.decodeModel(tooMany, userText: "x") == nil, "too many options -> plain text")

        // 9. Model gate.
        expect(ShapedRules.modelShapeable("compare the iPhone 17 vs the Pixel"), "compare is shapeable")
        expect(!ShapedRules.modelShapeable("I can't sleep or think"), "sleep never goes to the model shaper")
        expect(!ShapedRules.modelShapeable("I had a rough day"), "feelings stay words")

        print("ShapedAnswersEval: \(passed) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
