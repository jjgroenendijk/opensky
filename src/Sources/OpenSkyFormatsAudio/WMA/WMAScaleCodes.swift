// WMA version 2 prefix codes. Each text lists the symbols from the lowest to the
// highest bit pattern; `n:` starts a run of codes of n bits. WMACodeTables builds the codes.
// Source and use of each table: docs/skyrim/formats/wma.md.

nonisolated enum WMAScaleCodes {
    /// Symbol 60 is a step of zero.
    static let exponentSteps = """
    1: 60 3: 59 4: 61 58 62 5: 57 63 6: 56 64 55 65 7: 66 54 67 8: 53 68 52 69 51 9: 70 50
    9: 49 71 10: 72 48 73 47 74 46 11: 76 75 77 78 45 43 12: 44 79 42 41 80 40 13: 81 39 82
    13: 38 83 14: 37 35 85 33 36 34 84 32 15: 87 89 30 31 16: 86 29 26 27 28 24 88 17: 25 22
    17: 23 18: 90 21 19 3 1 2 0 19: 98 99 100 101 102 117 97 91 92 93 94 95 96 104 111 112
    19: 113 114 115 116 110 105 106 107 108 109 118 6 8 9 10 5 103 120 119 4 7 15 16 18 20
    19: 17 11 12 14 13
    """

    /// Symbol 18 is a step of zero.
    static let highBandGainSteps = """
    10: 25 2 27 0 9: 31 30 8: 23 7 29 26 7: 24 5: 10 4: 12 5: 20 6: 22 7: 8 10: 33 13: 32 5
    13: 34 35 36 3 12: 1 9: 4 6 28 4: 18 16 5: 21 9 4: 11 19 3: 14 15 13 17
    """
}
