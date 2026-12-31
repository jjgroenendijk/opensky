//! Splits Swift source into the tokens the checker reads. Comments and string text are
//! dropped; the code inside a string interpolation is kept.

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    Word,
    /// `#if`, `@testable`: the text holds the sign.
    Marked,
    Sign,
}

#[derive(Clone, Copy, Debug)]
pub struct Token<'a> {
    pub kind: Kind,
    pub text: &'a str,
    pub line: u32,
    /// The token is the first of its line.
    pub starts_line: bool,
    /// A `.` stands directly before the word.
    pub after_dot: bool,
    /// White space stands before it: `a ? b` is no `a?.b`.
    pub spaced: bool,
}

impl Token<'_> {
    pub fn is(&self, text: &str) -> bool {
        self.text == text
    }
    pub fn is_type_name(&self) -> bool {
        self.kind == Kind::Word && self.text.starts_with(|c: char| c.is_ascii_uppercase())
    }
}

pub fn tokens(source: &str) -> Vec<Token<'_>> {
    let mut out = Vec::with_capacity(source.len() / 5);
    read(source, &mut out);
    out
}

/// Fills `out` with the tokens. A buffer that many files share saves an allocation for each.
pub fn read<'a>(source: &'a str, out: &mut Vec<Token<'a>>) {
    out.clear();
    let mut lexer = Lexer { source, bytes: source.as_bytes(), at: 0, line: 1, fresh: true, out };
    lexer.code(false);
}

struct Lexer<'a, 'b> {
    source: &'a str,
    bytes: &'a [u8],
    at: usize,
    line: u32,
    fresh: bool,
    out: &'b mut Vec<Token<'a>>,
}

/// Whether each byte can stand in a name.
const WORD: [bool; 256] = {
    let mut table = [false; 256];
    let mut at = 0;
    let mut byte = 0u8;
    while at < table.len() {
        table[at] = byte.is_ascii_alphanumeric() || byte == b'_' || byte >= 0x80;
        at += 1;
        byte = byte.wrapping_add(1);
    }
    table
};

fn is_word(byte: u8) -> bool {
    WORD[usize::from(byte)]
}

impl Lexer<'_, '_> {
    fn peek(&self, offset: usize) -> u8 {
        self.bytes.get(self.at + offset).copied().unwrap_or(0)
    }

    fn step(&mut self) {
        if self.peek(0) == b'\n' {
            self.line += 1;
            self.fresh = true;
        }
        self.at += 1;
    }

    fn push(&mut self, kind: Kind, start: usize, end: usize) {
        let after_dot = kind == Kind::Word && self.out.last().is_some_and(|last| last.is("."));
        self.out.push(Token {
            kind,
            text: &self.source[start..end],
            line: self.line,
            starts_line: self.fresh,
            after_dot,
            spaced: start > 0 && self.bytes[start - 1].is_ascii_whitespace(),
        });
        self.fresh = false;
    }

    /// Reads code up to the end, or up to the `)` that closes an interpolation.
    fn code(&mut self, interpolation: bool) {
        let mut depth = 0;
        while self.at < self.bytes.len() {
            let byte = self.peek(0);
            match byte {
                b'/' if self.peek(1) == b'/' => {
                    let rest = &self.source[self.at..];
                    self.at += rest.find('\n').unwrap_or(rest.len());
                }
                b'/' if self.peek(1) == b'*' => self.block_comment(),
                b'"' => self.string(0),
                b'#' if matches!(self.peek(1), b'"' | b'#') => {
                    let hashes = self.bytes[self.at..].iter().take_while(|b| **b == b'#').count();
                    self.at += hashes;
                    if self.peek(0) == b'"' {
                        self.string(hashes);
                    }
                }
                b'`' => {
                    let start = self.at + 1;
                    self.at += 1;
                    while self.at < self.bytes.len() && !matches!(self.peek(0), b'`' | b'\n') {
                        self.at += 1;
                    }
                    self.push(Kind::Word, start, self.at);
                    self.at += 1;
                }
                b'@' | b'#' if is_word(self.peek(1)) => {
                    let start = self.at;
                    self.at += 1;
                    self.word_end();
                    self.push(Kind::Marked, start, self.at);
                }
                _ if is_word(byte) => {
                    let start = self.at;
                    self.word_end();
                    self.push(Kind::Word, start, self.at);
                }
                _ if byte.is_ascii_whitespace() => self.step(),
                b')' if interpolation && depth == 0 => {
                    self.at += 1;
                    return;
                }
                _ => {
                    match byte {
                        b'(' => depth += 1,
                        b')' => depth -= 1,
                        _ => {}
                    }
                    self.push(Kind::Sign, self.at, self.at + 1);
                    self.at += 1;
                }
            }
        }
    }

    fn word_end(&mut self) {
        let rest = &self.bytes[self.at..];
        self.at += rest.iter().position(|byte| !is_word(*byte)).unwrap_or(rest.len());
    }

    fn block_comment(&mut self) {
        let mut depth = 0;
        while self.at < self.bytes.len() {
            match (self.peek(0), self.peek(1)) {
                (b'/', b'*') => (depth, self.at) = (depth + 1, self.at + 2),
                (b'*', b'/') => {
                    (depth, self.at) = (depth - 1, self.at + 2);
                    if depth == 0 {
                        return;
                    }
                }
                _ => self.step(),
            }
        }
    }

    fn string(&mut self, hashes: usize) {
        let quotes = if self.bytes[self.at..].starts_with(b"\"\"\"") { 3 } else { 1 };
        // A mark in place of the text, so `"a".count` still has something before the dot.
        self.push(Kind::Sign, self.at, self.at + 1);
        self.at += quotes;
        let hash_run =
            |lexer: &Self, from: usize| (0..hashes).all(|i| lexer.peek(from + i) == b'#');
        while self.at < self.bytes.len() {
            if self.peek(0) == b'\\' && hash_run(self, 1) {
                self.at += 1 + hashes;
                if self.peek(0) == b'(' {
                    self.at += 1;
                    self.code(true);
                } else {
                    self.step();
                }
            } else if (0..quotes).all(|i| self.peek(i) == b'"') && hash_run(self, quotes) {
                self.at += quotes + hashes;
                return;
            } else if quotes == 1 && self.peek(0) == b'\n' {
                return;
            } else {
                self.step();
            }
        }
    }
}
