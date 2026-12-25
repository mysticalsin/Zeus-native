import Foundation
import Testing
@testable import ZeusCore
import VoiceKeyWalkSupport

extension WalkRun: @retroactive CustomTestStringConvertible {}

@Suite struct VoiceKeyWalkTests {
    @Test(arguments: WalkRun.all.filter { run in
        let only = ProcessInfo.processInfo.environment["WALK_ONLY"] ?? ""
        return only.isEmpty || only.split(separator: ",").contains { run.name.hasPrefix($0) }
    }.sorted { (VoiceKeyWalkOrder.sizes[$0.name]?.states ?? 0) > (VoiceKeyWalkOrder.sizes[$1.name]?.states ?? 0) })
    fileprivate func everyOrderOfPressesKeepsTheRules(run: WalkRun) async {
        // The search is CPU bound for seconds to minutes. On Swift's cooperative pool it would hold a thread the whole
        // time, and on a 3-core runner the walks hold every thread, so async tests elsewhere cannot resume while their
        // deadlines run. Each walk runs on a bounded dedicated thread and shares one cached run per name.
        let report = await FullWalkStore.shared.run(run)
        print("voice key walk \(run.name): \(report.states) states, \(report.moves) moves, \(String(format: "%.2f", report.seconds)) s")
        #expect(report.violations.isEmpty, "\(run.name): \(report.violations.joined(separator: "\n"))")
        #expect(report.states > 100, "the search found too few states to be a search")
    }

    /// The mistake the search was blind to: an adapter that stamps a key with the time it handles it. A Command pressed
    /// 0.04 s after the pair and heard 0.2 s later then settles the confirm that was not due at its own time.
    @Test func theSearchSeesAnAdapterThatStampsKeysWithTheTimeItHandlesThem() {
        let shipped = WalkRun.all[0]
        let old = WalkRun("A with processing time", keys: shipped.keys, own: shipped.ownCodes, configs: shipped.configs,
                          late: true, processingTime: true)
        let report = search(old, stopAtFirst: true)
        #expect(report.violations.contains { $0.contains("own set had not been down alone for the delay") },
                "\(report.violations)")
    }

    /// The orders the reviews found (F1, and the swap chord on a dictation key), replayed by name: the first is the
    /// shipped talk key beside tiling, quickly and slowly, with the confirm and without it; the others dictation.
    @Test func theOrdersTheReviewsFoundKeepTheRules() {
        let order = ["Control", "Option", "Shift", "LeftCommand", "Left", "deliver", "Left", "deliver"]
        let release = ["LeftCommand", "Shift", "Option", "Control", "wait 0.5"]
        let slow = ["Control", "Option", "wait", "wait", "wait", "wait", "Shift", "LeftCommand", "Left", "deliver", "Left", "deliver"]
        var problems: [String] = []
        for run in [WalkRun.all[0], WalkRun.all[1]] {
            for sequence in [order, slow] {
                let found = replay(run, sequence + release)
                if !found.isEmpty { problems.append("\(run.name), \(sequence.joined(separator: ", ")): \(found[0])") }
                let twice = replay(run, sequence + release + sequence + release)
                if !twice.isEmpty { problems.append("twice, \(run.name), \(sequence.joined(separator: ", ")): \(twice[0])") }
            }
        }
        let swap = replay(WalkRun.all[3], order + release)
        if !swap.isEmpty { problems.append("dictation Control-Option: \(swap[0])") }
        let rightCommand = ["RightCommand", "Shift", "Control", "Option", "Left", "deliver", "Left", "deliver", "Option", "Control",
                            "Shift", "RightCommand", "wait 0.5"]
        let other = replay(WalkRun.all[2], rightCommand)
        if !other.isEmpty { problems.append("dictation Right Command: \(other[0])") }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The chord orders the plan names, replayed with the effects asserted: the rules hold and the machine did exactly this.
    @Test func theChordOrdersKeepTheRules() {
        let talk = WalkRun.all[0]
        let release = ["Option", "Control", "wait 0.5"]
        typealias E = VoiceKeyMachine.Effect
        let cases: [(String, [String], [E])] = [
            ("the pair, then Space, held past the confirm, Space let go, then the pair",
             ["Control", "Option", "Space", "wait 0.5", "Space", "wait 0.5"] + release, [.start, .send]),
            ("the pair, Space, then a modifier let go with Space still down",
             ["Control", "Option", "wait 0.5", "Space", "Option", "Space", "Control", "wait 0.5"], [.start, .send]),
            ("Space first, then the pair", ["Space", "Control", "Option", "wait 0.5", "Space"] + release, []),
            ("Control, Space, Option", ["Control", "Space", "Option", "wait 0.5", "Space"] + release, []),
            ("Control, Space let go, Option", ["Control", "Space", "Space", "Option", "wait 0.5"] + release, []),
            ("the pair, then Space swallowed down and up",
             ["Control", "Option", "wait 0.5", "Space swallowed", "wait 0.5", "Space swallowed", "wait 0.5"] + release, [.start, .send]),
            ("the pair, Space down seen and up swallowed",
             ["Control", "Option", "wait 0.5", "Space", "Space swallowed", "wait 0.5"] + release, [.start, .send]),
            ("the pair then Space then Shift cancels",
             ["Control", "Option", "wait 0.5", "Space", "Shift", "wait 0.5", "Shift", "Space"] + release, [.start, .cancel]),
        ]
        var problems: [String] = []
        for (name, moves, expected) in cases {
            for run in [talk, WalkRun.all[1]] {
                let result = replayWithLog(run, moves)
                if !result.found.isEmpty { problems.append("\(name), \(run.name): \(result.found[0])") }
                if run.name == talk.name, result.effects != expected {
                    problems.append("\(name): the machine returned \(result.effects), expected \(expected)")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The orders of the Eighth pass (finding 1): Carbon swallows Space, and only the live key state shows it.
    @Test func theSwallowedSpaceOrdersKeepTheRules() {
        let carbon = WalkRun.all.first { $0.name.hasPrefix("A-carbon") }!
        let release = ["Option", "Control", "wait 0.5"]
        typealias E = VoiceKeyMachine.Effect
        let cases: [(String, [String], [E])] = [
            ("Space first, then the pair: not a chord, nothing starts",
             ["Space swallowed", "Control", "Option", "wait 0.5", "Space swallowed"] + release, []),
            ("the pair sends, Space stays, the pair again: nothing starts (I6)",
             ["Control", "Option", "wait 0.5", "Space swallowed", "Option", "Control", "wait 0.5", "Control", "Option", "wait 0.5",
              "Space swallowed"] + release, [.start, .send]),
            ("Control, Space, Option: Space came before the set",
             ["Control", "Space swallowed", "Option", "wait 0.5", "Space swallowed"] + release, []),
            ("the pair, Space clean, released, Space let go, the pair again starts",
             ["Control", "Option", "wait 0.5", "Space swallowed"] + release + ["Space swallowed", "Control", "Option", "wait 0.5"] + release,
             [.start, .send, .start, .send]),
        ]
        var problems: [String] = []
        for (name, moves, expected) in cases {
            let result = replayWithLog(carbon, moves)
            if !result.found.isEmpty { problems.append("\(name): \(result.found[0])") }
            if result.effects != expected { problems.append("\(name): the machine returned \(result.effects), expected \(expected)") }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The mistake finding 1 was: an adapter that never tells the machine about a Space Carbon hides. With every Space
    /// swallowed and the live-state injection off, a start can follow a Space that was never clean.
    @Test func theSearchSeesAnAdapterThatNeverLearnsOfASwallowedSpace() {
        let carbon = WalkRun.all.first { $0.name.hasPrefix("A-carbon") }!
        let blind = WalkRun("A-carbon with no live-state injection", keys: carbon.keys, own: carbon.ownCodes, configs: carbon.configs,
                            late: true, chord: true, carbon: true, injection: false)
        let report = search(blind, until: "I6s")
        #expect(report.violations.contains { $0.hasPrefix("I6s") }, "\(report.violations)")
        print("voice key walk A-carbon, injection off: \(report.violations.first ?? "no violation")")
    }

    /// I6s judged only a `start`. A hands-free turn ended by a press that came down beside a swallowed Space, which the keyboard
    /// did not earn as a chord, is as wrong as a start there: the adapter that never learns of that Space must be reported when it
    /// ends the turn, whether the press stayed alone (ended by its tick) or was let go at once (ended by the release).
    @Test func theSearchSeesAHandsFreeTurnEndedBesideASwallowedSpace() {
        let carbon = WalkRun.all.first { $0.name.hasPrefix("A-carbon") }!
        let blind = WalkRun("A-carbon with no live-state injection", keys: carbon.keys, own: carbon.ownCodes, configs: carbon.configs,
                            late: true, chord: true, carbon: true, injection: false)
        let pair = ["Control", "Option", "Option", "Control"]
        let latched = pair + pair + ["wait 0.5", "Space swallowed"]
        let cases: [(String, [String])] = [
            ("a press that stays alone past the confirm", latched + ["Control", "Option", "wait 0.5", "Option", "Control", "wait 0.5"]),
            ("a press let go at once", latched + ["Control", "Option", "Option", "Control", "wait 0.5"]),
        ]
        for (name, moves) in cases {
            let found = replay(blind, moves)
            #expect(found.contains { $0.hasPrefix("I6s: a hands-free turn was ended") }, "\(name): \(found)")
        }
        // The shipped adapter hears of that Space, so the same orders break nothing.
        for (name, moves) in cases {
            let found = replay(carbon, moves)
            #expect(found.isEmpty, "\(name), with the injection: \(found)")
        }
    }

    /// The mistake the chord search must see: a machine that does not tolerate the chord reads a clean Space as foreign and
    /// cancels the turn. Run A with the chord rules on and the config's chord off must report I9.
    @Test func theSearchSeesAMachineThatDoesNotTolerateTheChord() {
        let shipped = WalkRun.all[0]
        let config = shipped.configs[0]
        let intolerant = WalkRun("A with the chord rules and a machine that has no chord", keys: shipped.keys, own: shipped.ownCodes,
                                 configs: [VoiceKeyMachine.Config(key: config.key, role: config.role, mode: config.mode,
                                                                  confirm: config.confirm, chord: nil)],
                                 late: true, chord: true)
        let report = search(intolerant, until: "I9")
        #expect(report.violations.contains { $0.hasPrefix("I9") }, "\(report.violations)")
    }

    /// The orders of docs/RIGHT-OPTION-TALK-PLAN.md part 2 (the cases asked about), replayed by name on the pair with the
    /// effects asserted: the rules hold on K and K0, and on K the pair did exactly this.
    @Test func theSecondKeyOrdersKeepTheRules() {
        let pair = WalkRun.all.first { $0.name.hasPrefix("K talk") }!
        let zero = WalkRun.all.first { $0.name.hasPrefix("K0") }!
        typealias E = VoiceKeyMachine.Effect
        let tap = ["Control", "Option", "Option", "Control", "Control", "Option", "Option", "Control", "wait 0.5"]
        let held = ["RightOption", "wait 0.5"]
        let rest = ["wait 0.5"]
        let cases: [(String, [String], [E])] = [
            ("Right Option held past the confirm", held + ["RightOption"] + rest, [.start, .send]),
            ("Right Option and a letter inside the confirm", ["RightOption", "Left", "wait 0.5", "Left", "RightOption"] + rest, []),
            ("Right Option held, then a letter", held + ["Left", "Left", "wait 0.5", "RightOption"] + rest, [.start, .cancel]),
            ("Left Option alone", ["Option", "wait 0.5", "Option"] + rest, []),
            ("Left Option joins a Right Option turn", held + ["Option", "wait 0.5", "Option", "RightOption"] + rest, [.start, .cancel]),
            ("Control, then Right Option", ["Control", "RightOption", "wait 0.5", "RightOption", "Control"] + rest, [.start, .send]),
            ("Right Option, then Control inside the confirm", ["RightOption", "Control", "wait 0.5", "Control", "RightOption"] + rest, [.start, .send]),
            ("Right Option held, then Control, then a fresh press",
             held + ["Control", "wait 0.5", "Control", "RightOption", "wait 0.5", "RightOption", "wait 0.5", "RightOption"] + rest,
             [.start, .cancel, .start, .send]),
            ("Right Option during a primary turn",
             ["Control", "Option", "wait 0.5", "RightOption", "wait 0.5", "RightOption", "Option", "Control"] + rest, [.start, .send]),
            ("Control let go while Control and Right Option are held",
             ["Control", "RightOption", "wait 0.5", "Control", "wait 0.5", "RightOption"] + rest, [.start, .send]),
            ("Right Option during a primary hands-free turn",
             tap + ["RightOption", "wait 0.5", "RightOption", "wait 0.5", "Control", "Option", "wait 0.5", "Option", "Control"] + rest,
             [.start, .send]),
            ("Control-Option during a Right Option hands-free turn",
             ["RightOption", "RightOption", "RightOption", "RightOption", "wait 0.5", "Control", "Option", "wait 0.5", "Option", "Control",
              "wait 0.5", "RightOption", "wait 0.5", "RightOption"] + rest, [.start, .send]),
            ("Right Option inside the gap of a primary tap",
             ["Control", "Option", "wait", "wait", "wait", "wait", "Option", "Control", "RightOption", "wait 0.5", "RightOption"] + rest,
             [.start, .send]),
            ("Control-Option inside the gap of a Right Option tap",
             ["RightOption", "wait", "wait", "wait", "wait", "wait", "RightOption", "Control", "Option", "wait 0.5", "Option", "Control"] + rest,
             [.start, .cancel]),
        ]
        var problems: [String] = []
        for (name, moves, expected) in cases {
            for run in [pair, zero] {
                let result = replayWithLog(run, moves)
                if !result.found.isEmpty { problems.append("\(name), \(run.name): \(result.found[0])") }
                if run.name == pair.name, result.effects != expected {
                    problems.append("\(name): the pair returned \(result.effects), expected \(expected)")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The mistake the pair exists to prevent: a pair that lets the other key's start through while a turn is open. K with
    /// the arbiter off must report I10.
    @Test func theSearchSeesAPairThatLetsTheOtherKeyStart() {
        let blind = WalkRun.talkPair("K with a pair that lets every start through", primaryConfirm: 0.15, late: true, arbitrate: false)
        let report = search(blind, until: "I10")
        #expect(report.violations.contains { $0.hasPrefix("I10") }, "\(report.violations)")
        print("voice key walk K, arbiter off: \(report.violations.first ?? "no violation")")
    }

    /// The mistake of the review of the pair: each machine settled its own overdue timer after the pair had ruled on the key, so a
    /// timer that was due first acted second. K-late with the delivery in due order off must be reported.
    @Test func theSearchSeesAPairThatDeliversTimersAfterTheKey() {
        let blind = WalkRun.talkPair("K-late with the timers after the key", primaryConfirm: 0, late: true, space: false,
                                     leftOption: false, inOrder: false)
        let report = search(blind, stopAtFirst: true)
        #expect(report.violations.contains { $0.hasPrefix("I12") || $0.hasPrefix("I13") },
                "\(report.violations)")
        print("voice key walk K-late, timers after the key: \(report.violations.first ?? "no violation")")
    }

    /// The first order of the review of the pair: Control-Option held 0.1 s and let go (no confirm, so a turn waits out the 0.4 s gap, due
    /// at 0.5), Right Option down at 0.2 (its start is due at 0.45), both timers late, then a key at 0.5. On time the second key's start
    /// comes first (swallowed, the gap is open) and the gap's send second. A pair that settles each machine's timer inside its own call
    /// lets the send out first and the start after it: effects out of due order (I14).
    @Test func theSearchSeesTimersThatActOutOfDueOrder() {
        let moves = ["Control", "Option", "wait", "wait", "Option", "Control", "wait", "wait", "RightOption", "wait", "wait", "wait", "wait",
                     "wait 0.05 (timers late)", "wait 0.05 (timers late)", "RightOption"]
        let blind = WalkRun.talkPair("K-late with the timers after the key, Left Option", primaryConfirm: 0, late: true, space: false,
                                     inOrder: false)
        let found = replay(blind, moves)
        #expect(found.contains { $0.hasPrefix("I14") }, "\(found)")
        let kept = WalkRun.talkPair("K-late with the timers in due order, Left Option", primaryConfirm: 0, late: true, space: false)
        let result = replayWithLog(kept, moves)
        #expect(result.found.isEmpty, "\(result.found)")
        #expect(result.effects == [.start, .send], "the second key's start is swallowed while the gap is open: \(result.effects)")
    }

    /// With no second key the pair is the machine: run A walked plainly to length 5 (66,429 sequences), the machine against the
    /// pair with the second key off, the same effects after every move.
    @Test func aPairWithoutASecondKeyActsAsTheMachine() {
        let run = WalkRun.all[0]
        let asPair = WalkRun(run.name + " as a pair", keys: run.keys, own: run.ownCodes, configs: run.configs, late: run.late, chord: true,
                             second: (own: [], configs: [VoiceKeyMachine.Config(key: nil, role: .talk, mode: .hold)]))
        var sequences = 0
        var problems: [String] = []
        func walk(_ machine: Sim, _ pair: Sim, depth: Int, trail: [Move]) {
            if depth == 5 || problems.count >= 4 { return }
            for move in machine.plainMoves(run) {
                var one = machine, two = pair
                one.found = []; two.found = []
                one.apply(move, run)
                two.apply(move, asPair)
                sequences += 1
                let trail = trail + [move]
                if one.log != two.log || !two.found.isEmpty || one.found != two.found {
                    problems.append("\(two.found.first ?? "the effects differ: \(one.log) against \(two.log)") [after: \(trail.map { $0.text(run) }.joined(separator: ", "))]")
                }
                walk(one, two, depth: depth + 1, trail: trail)
            }
        }
        walk(Sim(run), Sim(asPair), depth: 0, trail: [])
        print("voice key walk, pair against machine: \(sequences) sequences")
        #expect(sequences == 66_429)
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// As a check on the state key: run A walked plainly from rest, every order up to five steps over nine moves (the eight of before and Space).
    /// It must meet no state the search did not, and break no rule.
    @Test func aPlainWalkOfRunAMeetsNoStateTheSearchDidNotAndBreaksNoRule() async {
        let run = WalkRun.all[0]
        let visited = await FullWalkStore.shared.run(run).visited
        var sequences = 0
        var strangers = 0
        var problems: [String] = []
        func walk(_ sim: Sim, depth: Int, trail: [Move]) {
            if depth == 5 { return }
            for move in sim.plainMoves(run) {
                var next = sim
                next.found = []
                next.apply(move, run)
                sequences += 1
                let trail = trail + [move]
                if !visited.contains(next.stateHash(run)), strangers < 3 {
                    strangers += 1
                    problems.append("a state the search did not reach after: \(trail.map { $0.text(run) }.joined(separator: ", "))")
                }
                var messages = next.found + restCheck(next, run)
                messages.removeAll { problems.contains($0) }
                if !messages.isEmpty, problems.count < 6 {
                    problems.append("\(messages[0]) [after: \(trail.map { $0.text(run) }.joined(separator: ", "))]")
                }
                walk(next, depth: depth + 1, trail: trail)
            }
        }
        walk(Sim(run), depth: 0, trail: [])
        print("voice key walk, plain: \(sequences) sequences")
        #expect(sequences == 66_429)
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The fast walk and the walk that still copies the effect log, on one prefix of run A.
    /// Same states, same orders, same rule checks, same hash of the sorted visited ids.
    @Test func theFastWalkMatchesTheExhaustiveVisitedSet() {
        let run = WalkRun.all[0]
        let slow = search(run, stopAfterStates: 300, retainEffectLog: true, useCache: false, computeCoverageHash: true)
        let fast = search(run, stopAfterStates: 300, retainEffectLog: false, useCache: false, computeCoverageHash: true)
        #expect(slow.states == fast.states)
        #expect(slow.orders == fast.orders)
        #expect(slow.ruleChecks == fast.ruleChecks)
        #expect(slow.coverageHash == fast.coverageHash)
        print("walk coverage prefix: \(fast.states) states, \(fast.orders) orders, \(fast.ruleChecks) rules, visited \(String(fast.coverageHash, radix: 16))")
    }

    /// The plain walk calls the same full search as run A. That search has to have a finite state budget, or a second
    /// walk of the same graph keeps running past the suite limit.
    /// The effect log rides along on every edge until the search drops it. The same five thousand
    /// states, kept, copy more effects than they have states. Cleared before the copy, they do not.
    @Test func theSearchCopiesABoundedEffectLog() {
        walkLogEffectsCopied.reset()
        let retained = search(WalkRun.all[0], stopAfterStates: 5_000, retainEffectLog: true, useCache: false, breadthFirst: true, countCopies: true)
        let retainedCopies = walkLogEffectsCopied.read()
        #expect(retained.states > 1_000)
        #expect(retainedCopies >= retained.states, "retained \(retainedCopies) across \(retained.states)")

        walkLogEffectsCopied.reset()
        let fast = search(WalkRun.all[0], stopAfterStates: 5_000, retainEffectLog: false, useCache: false, breadthFirst: true, countCopies: true)
        let fastCopies = walkLogEffectsCopied.read()
        #expect(fast.states == retained.states)
        #expect(fastCopies < fast.states, "cleared \(fastCopies) across \(fast.states)")
    }

    @Test func thePlainWalkSearchHasAFiniteBudget() {
        #expect(walkSearchStateBudget < Int.max, "aPlainWalk's search has no finite state budget")
        #expect(walkSearchStateBudget == 1_883_647)
    }

}
