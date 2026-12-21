// Applies the perk effects of one entry point to the value a formula is about to
// use. `PerkRuntime` decides which effects the actor owns and which pass their
// conditions. The function table and the priority order are in
// docs/skyrim/progression/perks.md.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyProgressionInterface

nonisolated public enum PerkEntryPointEvaluator: Sendable {
    /// Folds every operand into `value`, in the documented order.
    ///
    /// - Parameter actorValue: reads one of the owner's actor values by vanilla
    ///   index, for the four `AV` functions. Nil is a counted skip: a zero would
    ///   turn `Value * AV * FACTOR` into a wipe.
    /// - Parameter unitRandom: a new number in `0..<1` for each Add Range to Value.
    public static func evaluate(
        _ value: Float,
        through operands: [PerkEntryPointOperand],
        actorValue: (Int32) -> Float? = { _ in nil },
        unitRandom: () -> Float = { 0 }
    ) -> PerkEntryPointOutcome {
        var current = value.isFinite ? value : 0
        var applied = 0
        var skipped: [PerkEntryPointSkip] = []
        for operand in ordered(operands) {
            switch apply(
                operand, to: current, actorValue: actorValue, unitRandom: unitRandom
            ) {
            case let .success(result):
                if result != current {
                    applied += 1
                }
                current = result
            case let .failure(skip):
                skipped.append(skip)
            }
        }
        return PerkEntryPointOutcome(
            value: current,
            input: value,
            applied: applied,
            skipped: skipped
        )
    }

    /// Whether `apply` computes `function` at all, whatever its payload.
    static func supports(_ function: PerkFunction) -> Bool {
        let probe = PerkEntryPointOperand(function: function, data: nil)
        return apply(probe, to: 0, actorValue: { _ in nil }) !=
            .failure(.unsupportedFunction(function))
    }

    /// Whether `function` is computed but its result changes with neither the value nor the
    /// payload: it answers a constant, so it does no work (docs/opensky/tools/gaps.md).
    static func isShallow(_ function: PerkFunction) -> Bool {
        let payloads: [PerkFunctionData] = [
            .float(3), .float(7), .floatPair(3, 4), .floatPair(7, 8),
            .actorValueMultiplier(actorValue: 1, factor: 2),
            .actorValueMultiplier(actorValue: 2, factor: 5)
        ]
        var results: Set<Float> = []
        for value: Float in [2, 5] {
            for payload in payloads {
                let operand = PerkEntryPointOperand(function: function, data: payload)
                if case let .success(result) = apply(operand, to: value, actorValue: {
                    Float($0) * 10
                }) {
                    results.insert(result)
                }
            }
        }
        return results.count == 1
    }

    /// Descending priority, ties in the caller's order.
    ///
    /// Sorted on the index alongside the element because Swift's `sort` is not
    /// guaranteed stable, and an unstable tie-break would make the same load
    /// order fold the same effects in a different sequence between runs.
    public static func ordered(_ operands: [PerkEntryPointOperand]) -> [PerkEntryPointOperand] {
        operands
            .enumerated()
            .sorted {
                $0.element.priority == $1.element.priority
                    ? $0.offset < $1.offset
                    : $0.element.priority > $1.element.priority
            }
            .map(\.element)
    }

    /// One operand applied to one value.
    public static func apply(
        _ operand: PerkEntryPointOperand,
        to value: Float,
        actorValue: (Int32) -> Float?,
        unitRandom: () -> Float = { 0 }
    ) -> Result<Float, PerkEntryPointSkip> {
        switch operand.function {
        case .setValue:
            finite(operand, float(operand).map(\.self))
        case .addValue:
            finite(operand, float(operand).map { value + $0 })
        case .multiplyValue:
            finite(operand, float(operand).map { value * $0 })
        case .absoluteValue:
            finite(operand, abs(value))
        case .negativeAbsoluteValue:
            finite(operand, -abs(value))
        case .addActorValueMultiplier,
             .setToActorValueMultiplier,
             .multiplyActorValueMultiplier,
             .multiplyOnePlusActorValueMultiplier:
            actorValueResult(operand, value: value, actorValue: actorValue)
        case .addRangeToValue:
            finite(operand, range(operand).map { range in
                value + range.minimum + (range.maximum - range.minimum) * unitRandom()
            })
        case .addLeveledList,
             .addActivateChoice,
             .selectSpell,
             .selectText,
             .setText,
             .unknown:
            .failure(.unsupportedFunction(operand.function))
        }
    }

    // MARK: - Private

    /// The four `AV` functions, which share a payload shape and differ only in
    /// the arithmetic.
    private static func actorValueResult(
        _ operand: PerkEntryPointOperand,
        value: Float,
        actorValue: (Int32) -> Float?
    ) -> Result<Float, PerkEntryPointSkip> {
        guard case let .actorValueMultiplier(index, factor) = operand.data else {
            return .failure(.missingData(operand.function))
        }
        guard let read = actorValue(index), read.isFinite else {
            return .failure(.unavailableActorValue(index))
        }
        let product = read * factor
        let result: Float = switch operand.function {
        case .addActorValueMultiplier: value + product
        case .setToActorValueMultiplier: product
        case .multiplyActorValueMultiplier: value * product
        default: value * (1 + product)
        }
        return finite(operand, result)
    }

    /// The EPFD payload of a single-float function, or nil for another shape.
    /// A `floatPair` gives its first float, which is what the function reads.
    private static func float(_ operand: PerkEntryPointOperand) -> Float? {
        switch operand.data {
        case let .float(value): value
        case let .floatPair(first, _): first
        default: nil
        }
    }

    /// The two ends of Add Range to Value, or nil for another payload.
    private static func range(
        _ operand: PerkEntryPointOperand
    ) -> (minimum: Float, maximum: Float)? {
        guard case let .floatPair(minimum, maximum) = operand.data else { return nil }
        return (minimum, maximum)
    }

    private static func finite(
        _ operand: PerkEntryPointOperand,
        _ value: Float?
    ) -> Result<Float, PerkEntryPointSkip> {
        guard let value else { return .failure(.missingData(operand.function)) }
        guard value.isFinite else { return .failure(.nonFiniteResult(operand.function)) }
        return .success(value)
    }
}
