---
type: Game Behaviour
title: Papyrus values and operators
description: How Papyrus compares, converts, and calculates values, what None and arrays do, and what a failed operation leaves behind.
tags: [engine, papyrus, virtual-machine]
---

# Papyrus values and operators

The kinds of value and their defaults are on [the virtual machine](papyrus-vm.md#values). The texts
below go to the [script log](papyrus-log.md#errors).

## What a failed operation leaves

No script error stops a function. It goes on with its next instruction.

- **An operator, an array access, or a comparison that fails** does not write its target variable.
  The target is usually a hidden temporary. It holds the default of its type the first time. Later,
  for example in a loop, it still holds the value of its last use.
- **A call that fails** returns `None`. The caller then stores the default of the type.

When `None` goes into an `Int`, `Float`, `Bool`, or `String`, the default is stored, with the
warning `Assigning None to a non-object variable named "X"`.

## Strings and names

- `==`, `<`, `>`, `<=`, and `>=` on strings ignore case. They compare the lower-case ASCII forms,
  with no log line.
- The game keeps equal strings once for the whole program, and the lookup ignores case. The spelling
  that exists first wins, for as long as anything uses it. Example: while "Hello" is in use
  anywhere, a script that builds "HELLO" can print "Hello".
- The names of states, functions, variables, and user logs ignore case too.

## Truth

| Type | True when |
| --- | --- |
| `Int` | It is not 0 |
| `Float` | Its size is 0.0001 or more. NaN is false |
| `String` | It is not empty |
| Object | It is not `None` |
| Array | It is not `None` and has at least one element |

Example: `If 0.00005` does not run its block, and `If 0.0001` does.

## Casts

An object that is cast to a script type goes through these steps:

1. The type is the script's own type or one of its parents: the same object comes back.
2. Any script on the same form that is this type, or extends it, comes back. So a cast to a sibling
   script succeeds.
3. For an engine type, the real kind of the form decides. A chest cast to `Actor` fails. An actor
   cast to `Actor` succeeds.
4. Otherwise the result is `None`, with no log line.

| Cast | Result |
| --- | --- |
| `String` to `Int` | Base 10. Leading blanks and a sign are allowed. It stops at the first character that is no digit: "12abc" gives 12, "abc" gives 0, "0x1F" gives 0. A value that is too large stops at the `Int` limit |
| `String` to `Float` | The same style. "abc" gives 0.0. "0x1F" most likely gives 31. What "inf" and "nan" give is not known |
| `Float` to `Int` | Cut toward zero: 2.9 gives 2, and -2.9 gives -2. A value out of range and NaN give -2147483648 |
| `Bool` to `Int` or `Float` | 1 or 0 |
| `Float` to `String` | Six decimals: 1.5 gives "1.500000" |
| `Bool` to `String` | "True" or "False" |
| `None` to `String` | "None" |
| Object to `String` | [The text of the object](papyrus-log.md#the-text-of-an-object) |
| Array to `String` | `[a, b, c]`, with strings inside in quotes. A `None` array gives `[]`. A long text is cut at about 1,023 characters and ends in `...` |

None of these casts writes to the log. An impossible cast, such as an object to `Int`, logs
`Cannot cast from A to B`, and the variable becomes `None`.

## Comparisons

- **`Float`.** There is an absolute epsilon, a smallest difference that counts, of 0.0001. Two
  values are equal when they differ by 0.0001 or less. Every operator uses it: `a < b` is true only
  when b is more than 0.0001 above a, and `a <= b` is true when they are equal or a is lower.
  Example: `0.00005 == 0.0` is true, and `0.00005 > 0.0` is false.
- **NaN.** When the difference is NaN, the values count as equal. This holds for NaN against
  anything, and for infinity against the same infinity.
- **`Int` with `Float`.** The compiler casts the `Int` to `Float` first. Bytecode without that cast
  logs `Cannot compare non-identical types`.
- **`Int` with `Int`.** The game subtracts and looks at the sign, and the subtraction wraps. So
  values more than 2^31 apart compare wrongly: `-2147483648 < 1` is false.
- **Two objects.** They are equal when they are the same script instance or belong to the same form.
  Two different scripts on one form are equal.
- **An object with `None`.** It is equal only when the object is `None`. There is no log line.
- **Two arrays.** They are compared by content, element by element, by the same rules. Different
  lengths are not equal. Two `None` arrays are equal, and so are a `None` array and an empty one.
- **Order of arrays, `Bool`s, or objects.** This is an error, such as
  `Arrays cannot be less than another`, `Boolean values cannot be greater than another`, or
  `Object values cannot be less than another`.
- **Order with one `None` that has no type.** All four operators give false. No log line is known
  for it.

## Integer and float maths

- Add, subtract, multiply, and negate wrap an `Int` at 32 bits, with no log line. `2147483647 + 1`
  gives -2147483648, and the negative of -2147483648 is itself.
- `Int / 0` and `Int % 0` log `Cannot divide by zero`. Example: `Int a = 5 / 0` in a fresh function
  normally gives 0, because the temporary was not used before.
- A `Float` divided by a number whose size is below 0.0001, or by NaN, gives the same error. So
  `1.0 / 0.00005` fails too.
- Modulo exists only for `Int`.
- Nothing guards the smallest `Int` divided by -1, or its `% -1`. The processor raises a fault
  there, so the game most likely crashes.

## None

| Action | Result | Log |
| --- | --- | --- |
| Method call on `None` | `None`, so the default | `Cannot call F() on a None object, aborting function call` |
| Property read on `None` | `None`, so the default | The same text, with the property's name as F |
| Property write on `None` | Nothing is written | The same text |
| Call on a deleted object | `None` | `Script.F() being called on an invalid object, aborting function call` |
| Native call with no fitting game object behind the script | `None` | `Unable to call F - no native object bound to the script object, or object is of incorrect type` |
| Length of a `None` array | 0 | Nothing |
| Read of an element of a `None` array | The target keeps its value | `Cannot access an element of a None array` |
| Write of an element of a `None` array | Nothing is written | The same text |
| `Find` or `RFind` on a `None` array | -1 | Nothing |

Example: `Int n = NoneRef.GetFactionRank(f)` gives 0, with one error and one warning.

## Arrays

- An array has 1 to 128 elements. The game tests this at run time, not only in the compiler.
- A size of 0 or below logs `Array size of 0 must be greater then 0`, in the game's own spelling. A
  size above 128 logs `Array size of 129 is too large, must be 128 or smaller`. No array is made,
  and the target keeps its old value, which is normally `None` the first time.
- An index out of range, also a negative one, logs `Array index 7 is out of range (0-3)`. A read
  leaves the target, and a write changes nothing.
- A search uses the comparison rules above: text ignores case, and a `Float` uses the epsilon. A
  search for `None` finds the `None` elements.

| Start value | `Find` | `RFind` |
| --- | --- | --- |
| Default | 0 | -1, which means the last element |
| -1 | Error, result -1 | The last element |
| Below -1 | Error, result -1 | Error, result -1 |
| The length, or above it | Error, result -1 | Error, result -1 |

The error is `Array start index 9 is out of range (0-3)`. For `RFind` the range reads `(-1-3)`. An
element of the wrong type logs `Type of element to find doesn't match array element type`, and the
target keeps its value.

Example: `arr.Find(x, -1)` gives -1 and an error. `arr.RFind(x, -1)` is a normal search from the
end.

## Calls that go wrong

In every case the call returns `None`, so the default, and the caller goes on.

| Case | Log |
| --- | --- |
| A native with no implementation | `Unbound native function "F" called`, an error without a stack |
| A missing method | `Method F not found on S. Aborting call and returning None` |
| A missing global function | `Static function F not found on object S. Aborting call and returning None` |
| A missing property | `Property P not found on S. Aborting call and returning None` |
| The script of a global call cannot load | `Unable to obtain function call information - returning None` |
| A wrong number of arguments | `Incorrect number of arguments passed. Expected 2, got 1.` |
| An argument of the wrong type | `Type mismatch for argument 1.` |

`None` for an `Int`, `Float`, `Bool`, or `String` argument is different. It logs only the warning
`Passing NONE to non-object argument 1.`, the call still runs, and the parameter holds `None`.
`None` for an object argument is normal and logs nothing.

**The end of a function without a return.** The function returns `None`. For an `Int`, `Float`,
`Bool`, or `String` the caller stores the default, with the warning
`Assigning None to a non-object variable named "::temp3"`. For an object or an array there is no
warning. The caller goes on.
