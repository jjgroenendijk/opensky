//! What one Swift file imports, declares, and uses.

use crate::declarations;
use crate::hash::{HashMap, HashSet};
use crate::lexer::{self, Kind, Token};
use crate::types::{self, Type};

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
pub enum Access {
    Hidden,
    Internal,
    /// Visible in each module of the Swift package.
    Package,
    Public,
}

#[derive(Clone, Debug)]
pub struct Import<'a> {
    pub module: &'a str,
    pub public: bool,
    pub testable: bool,
    pub line: u32,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum What {
    /// A struct, a class, or an actor: it holds stored properties.
    Holder,
    Enum,
    Protocol,
    Alias,
    Function,
    Property,
    Case,
}

/// A declaration other files can name: a type, or a member of a type.
#[derive(Debug)]
pub struct Declaration<'a> {
    pub name: &'a str,
    pub line: u32,
    pub what: What,
    pub access: Access,
    /// The access to change a property: `private(set)`.
    pub setter: Access,
    /// A protocol asks its types for it.
    pub required: bool,
    /// A property that takes room in each value.
    pub stored: bool,
    pub is_type: bool,
    /// The type or extension around it.
    pub owner: Option<&'a str>,
    /// The type of a property, of a case, or of a function result.
    pub result: Option<Type<'a>>,
    pub parameters: Vec<Parameter<'a>>,
}

#[derive(Debug, PartialEq)]
pub struct Parameter<'a> {
    pub label: &'a str,
    pub name: &'a str,
    pub kind: Option<Type<'a>>,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Part {
    Member,
    /// A stored property or a case: the compiler counts its type as public at any access.
    Layout,
    /// The first line of a type, up to its body.
    Head,
    /// An extension that only adds conformances.
    Conformance,
}

/// The names in the part of a declaration that clients see.
#[derive(Clone, Debug)]
pub struct Signature<'a> {
    pub line: u32,
    pub public: bool,
    pub part: Part,
    pub names: Vec<&'a str>,
    /// The initial value of a property with no written type.
    pub values: Vec<&'a str>,
    /// The type the declaration sits in; the signature is public only when it is.
    pub owner: Option<&'a str>,
}

#[derive(Default, Debug)]
pub struct SwiftFile<'a> {
    pub path: &'a str,
    pub source: &'a str,
    pub module: &'a str,
    pub imports: Vec<Import<'a>>,
    pub declarations: Vec<Declaration<'a>>,
    /// The type names a file uses, with the first line of each.
    pub types: HashMap<&'a str, u32>,
    /// The names after a dot, and the functions called without one, with the first line of each.
    pub members: HashMap<&'a str, u32>,
    pub calls: HashMap<&'a str, u32>,
    /// The names before a colon: a member of a tuple is declared as one.
    pub labels: HashSet<&'a str>,
    /// Each call with its first label, such as `String(format:`.
    pub labelled: HashMap<(&'a str, &'a str), u32>,
    /// `associatedtype Name: Port` in a protocol.
    pub associated: Vec<(&'a str, Type<'a>)>,
    /// Each associated type with every type its line names.
    pub constraints: Vec<(&'a str, Vec<&'a str>)>,
    /// Each associated type with the protocol around it.
    pub associated_in: Vec<(&'a str, &'a str)>,
    /// The types the file declares or extends.
    pub scopes: Vec<&'a str>,
    pub protocols: Vec<&'a str>,
    /// The generic parameters: `Item` in `struct Shelf<Item>`.
    pub generics: Vec<&'a str>,
    /// Each `typealias` with the type names it is written with.
    pub aliases: Vec<(&'a str, Vec<&'a str>)>,
    /// Each type with the names after its colon.
    pub parents: Vec<(&'a str, Vec<&'a str>)>,
    pub signatures: Vec<Signature<'a>>,
    /// Public signatures the scan cannot read, such as an inferred type or an inlinable body.
    pub opaque_public: bool,
}

pub const MODIFIERS: &[&str] = &[
    "public",
    "open",
    "package",
    "internal",
    "private",
    "fileprivate",
    "static",
    "class",
    "final",
    "override",
    "nonisolated",
    "mutating",
    "nonmutating",
    "lazy",
    "weak",
    "unowned",
    "indirect",
    "required",
    "convenience",
    "dynamic",
    "isolated",
    "borrowing",
    "consuming",
    "prefix",
    "postfix",
    "infix",
    "optional",
    "unsafe",
    "safe",
    "set",
    "async",
    "distributed",
];

/// `tokens` is only a buffer to use again.
pub fn read<'a>(
    path: &'a str,
    module: &'a str,
    source: &'a str,
    tokens: &mut Vec<Token<'a>>,
) -> SwiftFile<'a> {
    lexer::read(source, tokens);
    let mut file = SwiftFile { path, module, ..SwiftFile::default() };
    let imports = file.read_imports(tokens);
    file.read_uses(tokens, &imports);
    declarations::read(tokens, &mut file);
    file.source = source;
    file
}

pub fn word<'a>(tokens: &[Token<'a>], at: usize) -> &'a str {
    tokens.get(at).filter(|t| t.kind == Kind::Word).map_or("", |t| t.text)
}

pub fn sign(tokens: &[Token<'_>], at: usize, text: &str) -> bool {
    tokens.get(at).is_some_and(|t| t.kind == Kind::Sign && t.is(text))
}

/// The words and attributes that stand before a declaration keyword.
pub fn modifiers<'a>(tokens: &[Token<'a>], keyword: usize) -> Vec<&'a str> {
    let mut found = Vec::new();
    let mut at = keyword;
    while at > 0 {
        let previous = &tokens[at - 1];
        if previous.kind == Kind::Marked || MODIFIERS.contains(&previous.text) {
            found.push(previous.text);
            at -= 1;
        } else if previous.is(")") {
            // `private(set)`, `@available(...)`.
            let mut depth = 0;
            let mut open = at - 1;
            loop {
                match tokens[open].text {
                    ")" => depth += 1,
                    "(" => depth -= 1,
                    _ => {}
                }
                if depth == 0 || open == 0 {
                    break;
                }
                open -= 1;
            }
            let marks = open > 0
                && (tokens[open - 1].kind == Kind::Marked
                    || MODIFIERS.contains(&tokens[open - 1].text));
            if !marks {
                break;
            }
            if tokens[open - 1].kind == Kind::Marked {
                found.push(tokens[open - 1].text);
            } else if tokens[open + 1].is("set") {
                found.push(setter_mark(tokens[open - 1].text));
            }
            at = open - 1;
        } else {
            break;
        }
    }
    found
}

const fn setter_mark(access: &str) -> &'static str {
    match access.as_bytes() {
        b"private" | b"fileprivate" => "private(set)",
        b"internal" => "internal(set)",
        b"package" => "package(set)",
        _ => "public(set)",
    }
}

/// The access to change a property that others can read with `access`.
pub fn setter(modifiers: &[&str], access: Access) -> Access {
    if modifiers.contains(&"private(set)") {
        Access::Hidden
    } else if modifiers.contains(&"internal(set)") {
        access.min(Access::Internal)
    } else if modifiers.contains(&"package(set)") {
        access.min(Access::Package)
    } else {
        access
    }
}

pub fn access(modifiers: &[&str], default: Access) -> Access {
    if modifiers.iter().any(|m| matches!(*m, "public" | "open")) {
        Access::Public
    } else if modifiers.iter().any(|m| matches!(*m, "private" | "fileprivate")) {
        Access::Hidden
    } else if modifiers.iter().any(|m| matches!(*m, "package")) {
        Access::Package
    } else if modifiers.contains(&"internal") {
        Access::Internal
    } else {
        default
    }
}

/// Where the part of a declaration that clients see ends: its body, or the end of the line
/// outside of brackets.
pub fn signature_end(tokens: &[Token<'_>], start: usize) -> usize {
    let mut depth = 0i32;
    let mut at = start + 1;
    while at < tokens.len() {
        let token = &tokens[at];
        if depth == 0 && token.starts_line {
            let before = matches!(
                token.text,
                "," | ":" | "&" | "=" | "-" | "." | "{" | "where" | "throws" | "async"
            );
            let after = matches!(tokens[at - 1].text, "," | ":" | "&" | "=" | "|" | "-");
            let continues = before || after;
            if !continues {
                return at;
            }
        }
        if token.kind == Kind::Sign {
            match token.text {
                "{" if depth == 0 => return at,
                "(" | "[" | "{" => depth += 1,
                ")" | "]" | "}" => {
                    depth -= 1;
                    if depth < 0 {
                        return at;
                    }
                }
                _ => {}
            }
        }
        at += 1;
    }
    at
}

/// The parameters of the function whose name stands before `start`: label, name, and type.
pub fn parameters<'a>(tokens: &[Token<'a>], start: usize) -> Vec<Parameter<'a>> {
    let Some(open) =
        (start..(start + 40).min(tokens.len())).find(|i| tokens[*i].is("(") || tokens[*i].is("{"))
    else {
        return Vec::new();
    };
    let mut found = Vec::new();
    let mut depth = 0;
    for at in open..tokens.len() {
        match tokens[at].text {
            "(" | "[" | "{" => depth += 1,
            ")" | "]" | "}" => {
                depth -= 1;
                if depth <= 0 {
                    break;
                }
            }
            ":" if depth == 1 => {
                let name = word(tokens, at - 1);
                let outer = if at >= 2 { word(tokens, at - 2) } else { "" };
                let label = if outer.is_empty() { name } else { outer };
                found.push(Parameter { label, name, kind: types::parse(tokens, at + 1).0 });
            }
            _ => {}
        }
    }
    found
}

impl<'a> SwiftFile<'a> {
    /// Returns the token indices the import statements cover.
    fn read_imports(&mut self, tokens: &[Token<'a>]) -> HashSet<usize> {
        let mut covered = HashSet::default();
        for at in 0..tokens.len() {
            if !(tokens[at].kind == Kind::Word && tokens[at].is("import")) || tokens[at].after_dot {
                continue;
            }
            let mut name = at + 1;
            if matches!(
                word(tokens, name),
                "struct" | "class" | "enum" | "protocol" | "func" | "var" | "let" | "typealias"
            ) {
                name += 1;
            }
            let module = word(tokens, name);
            if module.is_empty() || tokens[name].line != tokens[at].line {
                continue;
            }
            let marks = modifiers(tokens, at);
            self.imports.push(Import {
                module,
                public: marks.contains(&"public"),
                testable: marks.contains(&"@testable"),
                line: tokens[at].line,
            });
            covered.extend((at..tokens.len()).take_while(|i| tokens[*i].line == tokens[at].line));
        }
        covered
    }

    fn read_uses(&mut self, tokens: &[Token<'a>], imports: &HashSet<usize>) {
        // Imports stand at the top, so most words need no look at the set.
        let last = imports.iter().max().copied().unwrap_or(0);
        for (at, token) in tokens.iter().enumerate() {
            if token.kind != Kind::Word || at <= last && imports.contains(&at) {
                continue;
            }
            if sign(tokens, at + 1, ":") {
                self.labels.insert(token.text);
            }
            if (token.after_dot || token.is_type_name())
                && sign(tokens, at + 1, "(")
                && sign(tokens, at + 3, ":")
                && !word(tokens, at + 2).is_empty()
            {
                self.labelled.entry((token.text, tokens[at + 2].text)).or_insert(token.line);
            }
            let uses = if token.after_dot {
                &mut self.members
            } else if token.is_type_name() {
                // A generic parameter, but not the key of a dictionary type.
                if sign(tokens, at + 1, ":") && !(at > 0 && tokens[at - 1].is("[")) {
                    continue;
                }
                &mut self.types
            } else if (sign(tokens, at + 1, "(") || sign(tokens, at + 1, "{"))
                && (at == 0 || !tokens[at - 1].is("func"))
            {
                &mut self.calls
            } else {
                continue;
            };
            uses.entry(token.text).or_insert(token.line);
        }
    }
}
