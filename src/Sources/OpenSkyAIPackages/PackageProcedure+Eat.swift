// The Eat procedure eats where the actor is until the package ends
// (docs/skyrim/ai/sandbox.md#the-eat-procedure).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

nonisolated extension PackageProcedureMachine {
    mutating func startEating() -> [PackageProcedureCommand] {
        guard setup.meal != nil else { return failToEat() }
        state = .eating
        return eatAgain()
    }

    /// A real food is used up once, before the actor asks for its idle. The actor asks at
    /// each update, because a move or the player's rest stops the idle.
    func eatAgain() -> [PackageProcedureCommand] {
        if setup.eatsRealFood, takenFood == nil {
            return setup.selector.map { [.takeFood($0)] } ?? []
        }
        return (takenFood.map { .form($0) } ?? setup.meal).map { [.eat($0)] } ?? []
    }

    mutating func handleFoodTaken(_ food: FormID) -> [PackageProcedureCommand] {
        guard state == .eating, takenFood == nil else { return [] }
        takenFood = food
        return eatAgain()
    }

    mutating func failToEat() -> [PackageProcedureCommand] {
        state = .failed
        return []
    }

    /// The meal of a sandbox asks no more once its idle plays.
    mutating func handleMealIdle() -> [PackageProcedureCommand] {
        sandbox.eats = true
        return []
    }
}
