//! The written types the resolver follows. An optional counts as the type inside it.

use crate::lexer::{Kind, Token};

#[derive(Clone, PartialEq, Debug)]
pub enum Type<'a> {
    Named(&'a str),
    /// An array or a set, by its element.
    List(Box<Self>),
    /// A dictionary, by its value.
    Map(Box<Self>),
}

const PREFIXES: &[&str] =
    &["any", "some", "inout", "borrowing", "consuming", "sending", "isolated"];

fn is(tokens: &[Token<'_>], at: usize, text: &str) -> bool {
    tokens.get(at).is_some_and(|t| t.is(text))
}

/// The index of the bracket that closes the one at `open`.
fn closing(tokens: &[Token<'_>], open: usize) -> usize {
    let mut depth = 0;
    for (at, token) in tokens.iter().enumerate().skip(open) {
        match token.text {
            "(" => depth += 1,
            ")" => depth -= 1,
            _ => {}
        }
        if depth == 0 {
            return at;
        }
    }
    tokens.len()
}

/// Reads the type at `start` and returns it with the index after it. `None` is a type the
/// resolver does not follow, such as a tuple or a function.
pub fn parse<'a>(tokens: &[Token<'a>], start: usize) -> (Option<Type<'a>>, usize) {
    let mut at = start;
    while tokens.get(at).is_some_and(|t| PREFIXES.contains(&t.text) || t.kind == Kind::Marked) {
        at += 1;
    }
    let mut found;
    if is(tokens, at, "[") {
        let (first, end) = parse(tokens, at + 1);
        at = end;
        found = first.map(|element| Type::List(Box::new(element)));
        if is(tokens, at, ":") {
            let (value, end) = parse(tokens, at + 1);
            at = end;
            found = value.map(|value| Type::Map(Box::new(value)));
        }
        at = if is(tokens, at, "]") {
            at + 1
        } else {
            return (None, at);
        };
    } else if is(tokens, at, "(") {
        // A closure counts as what it returns, because a call keeps the type of the callee.
        let (inner, end) = parse(tokens, at + 1);
        let close = closing(tokens, at);
        found = inner.filter(|_| end == close);
        at = close + 1;
        while tokens.get(at).is_some_and(|t| t.is("async") || t.is("throws")) {
            at += 1;
        }
        if is(tokens, at, "-") && is(tokens, at + 1, ">") {
            return parse(tokens, at + 2);
        }
    } else if tokens.get(at).is_some_and(Token::is_type_name) {
        while is(tokens, at + 1, ".") && tokens.get(at + 2).is_some_and(Token::is_type_name) {
            at += 2;
        }
        let name = tokens[at].text;
        at += 1;
        let mut argument = None;
        if is(tokens, at, "<") {
            (argument, at) = parse(tokens, at + 1);
            let mut depth = 1;
            while at < tokens.len() && depth > 0 {
                match tokens[at].text {
                    "<" => depth += 1,
                    ">" if !is(tokens, at - 1, "-") => depth -= 1,
                    "{" | "}" => return (None, at),
                    _ => {}
                }
                at += 1;
            }
        }
        found = match name {
            "Set" | "Array" | "ArraySlice" | "ContiguousArray" => {
                argument.map(|a| Type::List(Box::new(a)))
            }
            "Optional" => argument,
            _ => Some(Type::Named(name)),
        };
    } else {
        return (None, at);
    }
    while is(tokens, at, "?") || is(tokens, at, "!") {
        at += 1;
    }
    if is(tokens, at, "&") || is(tokens, at, ".") || is(tokens, at, "-") && is(tokens, at + 1, ">")
    {
        return (None, at);
    }
    (found, at)
}
