//! Reads one expression, `a.b(c)?.d`, and finds the type of each step.

use crate::family::Fault;
use crate::file::Access;
use crate::lexer::{Kind, Token};
use crate::resolve::Resolver;
use crate::types::{self, Type};

/// The methods that give each element to a closure.
const TAKE_ELEMENTS: &[&str] = &[
    "allSatisfy",
    "compactMap",
    "contains",
    "count",
    "drop",
    "filter",
    "first",
    "firstIndex",
    "flatMap",
    "forEach",
    "last",
    "lastIndex",
    "map",
    "max",
    "min",
    "prefix",
    "removeAll",
    "sorted",
];
/// The methods of the standard lists that change them.
const CHANGES: &[&str] = &[
    "append",
    "insert",
    "remove",
    "removeAll",
    "removeFirst",
    "removeLast",
    "removeValue",
    "formUnion",
    "subtract",
    "merge",
    "updateValue",
];
/// The type a property belongs to, its name, and where it stands.
type Property<'t> = (&'t str, &'t str, usize);

/// A chain as far as it is read.
struct Chain<'t> {
    /// The next token to read.
    at: usize,
    kind: Option<Type<'t>>,
    callee: Option<(Type<'t>, &'t str)>,
    /// The last property read, which an `=` after it changes.
    property: Option<Property<'t>>,
    optional: bool,
}

impl<'t> Chain<'t> {
    const fn new(at: usize, kind: Option<Type<'t>>) -> Self {
        Self { at, kind, callee: None, property: None, optional: false }
    }
}

impl<'t> Resolver<'_, 't> {
    /// An expression that is a whole value: an operator after it makes its type unknown.
    pub fn value(&mut self, at: usize) -> (Option<Type<'t>>, usize) {
        let (kind, end) = self.expression(at);
        let Some(next) = self.tokens.get(end) else {
            return (kind, end);
        };
        let coalesces = self.sign(end, "?") && self.sign(end + 1, "?");
        let ends = coalesces
            || next.starts_line
                && !matches!(
                    next.text,
                    "?" | "+" | "-" | "*" | "/" | "&" | "|" | "." | "=" | "<" | ">" | "as"
                )
            || matches!(next.text, "," | "{" | "}" | ")" | "else" | "]" | ";");
        let kind = kind.filter(|_| ends);
        (if coalesces { kind.map(|kind| kind.unwrapped().clone()) } else { kind }, end)
    }

    /// Reads `a.b(c)?.d` from its first token and returns its type and the index after it.
    pub fn expression(&mut self, start: usize) -> (Option<Type<'t>>, usize) {
        let mut at = start;
        while matches!(self.word(at), "try" | "await" | "unsafe")
            || at > start && (self.sign(at, "!") || self.sign(at, "?"))
        {
            at += 1;
        }
        let Some(first) = self.tokens.get(at).copied() else {
            return (None, at);
        };
        let mut chain = if first.kind == Kind::Word && !first.after_dot {
            self.first_word(at, first)
        } else if let Some(chain) = self.first_sign(at, first) {
            chain
        } else {
            return (None, at + 1);
        };
        while let Some(next) = self.tokens.get(chain.at).copied() {
            if !self.link(&mut chain, next) {
                break;
            }
        }
        let Chain { at, mut kind, property, optional, .. } = chain;
        if self.word(at) == "as" {
            let tries = self.sign(at + 1, "?");
            let written = if tries || self.sign(at + 1, "!") { at + 2 } else { at + 1 };
            let (kind, end) = types::parse(self.tokens, written);
            return (if tries { kind.map(Type::optional) } else { kind }, end);
        }
        if optional {
            kind = kind.map(Type::optional);
        }
        let assigns = |at: usize| self.sign(at, "=") && !self.sign(at + 1, "=");
        let operates = ["+", "-", "*", "/", "|", "&"].iter().any(|sign| self.sign(at, sign));
        if assigns(at) || operates && assigns(at + 1) {
            self.change(property);
        }
        // `Shelf<Item>.make()` compares nothing.
        if !(first.is_type_name() && self.sign(at, ">")) {
            self.comparison(at, kind.as_ref());
        }
        (kind, at)
    }

    /// `(value)`, `$0`, and `#require(value)`.
    fn first_sign(&mut self, at: usize, first: Token<'t>) -> Option<Chain<'t>> {
        if first.is("(") {
            let (inner, end) = self.value(at + 1);
            return Some(Chain::new(self.after(at), inner.filter(|_| self.sign(end, ")"))));
        }
        if first.is("$") {
            let kind = self.lookup("$", at).filter(|_| matches!(self.word(at + 1), "0" | "1"));
            return Some(Chain::new(at + 2, kind));
        }
        if first.is("#require") && self.sign(at + 1, "(") {
            let (inner, end) = self.value(at + 2);
            let kind = inner.filter(|_| self.sign(end, ")") || self.sign(end, ","));
            return Some(Chain::new(self.after(at + 1), kind));
        }
        None
    }

    fn first_word(&mut self, at: usize, first: Token<'t>) -> Chain<'t> {
        if first.is("self") || first.is("Self") {
            return Chain::new(at + 1, self.owner().map(Type::Named));
        }
        if first.is_type_name() {
            return self.first_type(at);
        }
        let mut chain = Chain::new(at + 1, self.lookup(first.text, at));
        if let Some(owner) = self.owner()
            && self.bound(first.text, at).is_none()
        {
            chain.callee = Some((Type::Named(owner), first.text));
        }
        chain
    }

    fn first_type(&mut self, start: usize) -> Chain<'t> {
        let (written, end) = types::parse(self.tokens, start);
        // `Outer.Inner.make()`: the parser stops before the lowercase name.
        let (name, at) = written.map_or_else(
            || {
                let (name, end) = self.last_type_name(start);
                (Type::Named(name), end)
            },
            |written| (written, end),
        );
        let mut chain = Chain::new(at, self.meant(name));
        if let Some(Type::Named(name)) = chain.kind
            && self.sign(at, "(")
            && self.index.hides_init(self.file, name)
        {
            self.report(name, "init", at, Fault::Hidden(Access::Internal));
        }
        chain.callee = chain.kind.clone().map(|owner| (owner, "init"));
        chain
    }

    /// Reads one more step of a chain. Returns false at its end.
    fn link(&mut self, chain: &mut Chain<'t>, next: Token<'t>) -> bool {
        let at = chain.at;
        if next.is(".") && !self.word(at + 1).is_empty() {
            self.dot(chain);
            return true;
        }
        if (next.is("?") || next.is("!"))
            && !next.spaced
            && !self.sign(at + 1, "?")
            && !self.sign(at + 1, "=")
        {
            let after = self.tokens.get(at + 1);
            let goes_on = after.is_some_and(|t| t.is(".") || t.is("[") || t.is("("));
            let ends = after.is_none_or(|t| {
                t.starts_line || matches!(t.text, "," | ")" | "}" | "]" | "{" | "else")
            });
            if !(goes_on || ends && next.is("!")) {
                return false;
            }
            chain.optional |= next.is("?");
            chain.kind = chain.kind.take().map(|kind| kind.unwrapped().clone());
            chain.at += 1;
            return true;
        }
        if next.starts_line {
            return false;
        }
        match next.text {
            "(" => self.call(chain),
            // A chain goes on after a closure: `list.filter { $0.isOpen }.map(\.name)`.
            "{" if self.chains(self.after(at)) => chain.property = None,
            "[" => {
                chain.kind = match chain.kind.take() {
                    // `list[1...]` is a part of the list.
                    Some(list @ Type::List(_)) if self.is_range(at) => Some(list),
                    Some(Type::List(element) | Type::Map(element)) => Some(*element),
                    Some(owner) => self.member(&owner, "subscript", at),
                    None => None,
                };
            }
            _ => return false,
        }
        chain.at = self.after(at);
        true
    }

    fn dot(&mut self, chain: &mut Chain<'t>) {
        let (at, name) = (chain.at, self.word(chain.at + 1));
        if self.sign(at + 2, "(") && CHANGES.contains(&name) {
            self.change(chain.property);
        }
        let owner = chain.kind.take();
        chain.property = match owner {
            Some(Type::Named(owner)) => Some((owner, name, at + 1)),
            Some(Type::List(_) | Type::Map(_) | Type::Maybe(_)) | None => None,
        };
        if let Some(owner) = &owner {
            chain.kind = self.member(owner, name, at + 1);
            self.closure_element(owner, at + 2);
        }
        chain.callee = owner.map(|owner| (owner, name));
        chain.at += 2;
    }

    fn call(&mut self, chain: &mut Chain<'t>) {
        if let Some((owner, name)) = chain.callee.take() {
            self.arguments(chain.at, &owner, name);
            if self.sign(chain.at + 1, "\\")
                && let Some(found) = self.key_path(chain.at + 2, &owner, name)
            {
                chain.kind = Some(found);
            }
        }
        // `translation(id)` can call the value of a property.
        if let Some(Type::Named(made)) = &chain.kind
            && self.index.places(made, "callAsFunction").is_some()
        {
            chain.kind = None;
        }
        chain.property = None;
    }

    /// The `label: .name` arguments of a call, against the parameters of what it calls.
    pub fn arguments(&mut self, open: usize, owner: &Type<'t>, name: &'t str) {
        let Type::Named(owner) = owner else { return };
        let end = self.after(open);
        let mut at = open + 1;
        while at < end {
            if self.sign(at, "(") || self.sign(at, "[") || self.sign(at, "{") {
                at = self.after(at);
                continue;
            }
            let label = if self.sign(at, ":") { self.word(at - 1) } else { "_" };
            let value = if self.sign(at, ":") { at + 1 } else { at };
            let starts = self.sign(at, ":") || at == open + 1 || self.sign(at - 1, ",");
            if starts && [".", "\"", "["].iter().any(|text| self.sign(value, text)) {
                let kind = self.index.parameter(owner, name, label, &self.view);
                self.implicit(value, kind.as_ref());
            }
            at += 1;
        }
    }

    /// Whether a chain goes on at an index, as in `}?.name`.
    pub fn chains(&self, at: usize) -> bool {
        self.sign(at, ".") || (self.sign(at, "?") || self.sign(at, "!")) && self.sign(at + 1, ".")
    }

    fn is_range(&self, open: usize) -> bool {
        (open..self.after(open)).any(|i| self.sign(i, ".") && self.sign(i + 1, "."))
    }

    /// Reports a change to a property that the file can only read.
    fn change(&mut self, property: Option<Property<'t>>) {
        if let Some((owner, name, at)) = property
            && self.index.is_read_only(self.file, owner, name)
        {
            self.report(owner, name, at, Fault::ReadOnly);
        }
    }

    /// `list.map(\.name)` reads a member of each element, and is a list of what it finds.
    fn key_path(&mut self, start: usize, owner: &Type<'t>, name: &str) -> Option<Type<'t>> {
        let mut kind = match owner {
            Type::Maybe(inner) if matches!(name, "map" | "flatMap") => (**inner).clone(),
            Type::List(element) => (**element).clone(),
            Type::Named(_) if self.maps_optional(owner, name) => owner.clone(),
            Type::Named(_) | Type::Map(_) | Type::Maybe(_) => return None,
        };
        let mut at = start;
        while self.sign(at, ".") && !self.word(at + 1).is_empty() {
            kind = self.member(&kind, self.word(at + 1), at + 1)?;
            at += 2;
            while self.sign(at, "?") || self.sign(at, "!") {
                at += 1;
            }
        }
        match (name, owner) {
            ("map" | "compactMap", Type::List(_)) => Some(Type::List(Box::new(kind))),
            ("map" | "flatMap", _) => Some(kind),
            _ => None,
        }
    }

    fn last_type_name(&self, start: usize) -> (&'t str, usize) {
        let mut at = start;
        while self.sign(at + 1, ".") && self.tokens.get(at + 2).is_some_and(Token::is_type_name) {
            at += 2;
        }
        (self.word(at), at + 1)
    }

    /// `== .lost`, `!= .lost`, `<= .friend`, `= .lost`, and `?? .lost`.
    fn comparison(&mut self, at: usize, kind: Option<&Type<'t>>) {
        // `a == b ? .first : .second` says nothing about `b`.
        if self.sign(at, "?") && !self.sign(at + 1, "?") {
            return;
        }
        let signs = self.tokens[at.min(self.tokens.len())..]
            .iter()
            .take(2)
            .take_while(|t| matches!(t.text, "=" | "!" | "<" | ">" | "?"))
            .count();
        if signs > 0 {
            self.implicit(at + signs, kind);
        }
    }

    /// `optional.map { $0 }`, and not a `map` that the type declares.
    fn maps_optional(&self, owner: &Type<'t>, name: &str) -> bool {
        let Type::Named(owner) = owner else { return false };
        matches!(name, "map" | "flatMap") && self.index.member(owner, name, &self.view).is_none()
    }

    /// Whether a closure is an argument of the call at `open`, and not of one inside.
    fn is_argument(&self, open: usize, brace: usize) -> bool {
        let mut at = open + 1;
        while at < brace {
            let opens = ["(", "[", "{"].iter().any(|text| self.sign(at, text));
            at = if opens { self.after(at) } else { at + 1 };
        }
        at == brace
    }

    /// The closure of `list.filter { $0 }` or of `optional.map { $0 }` gets the value inside.
    fn closure_element(&mut self, owner: &Type<'t>, after_name: usize) {
        let name = self.word(after_name - 1);
        if !TAKE_ELEMENTS.contains(&name) {
            return;
        }
        let element = match owner {
            Type::Maybe(inner) if matches!(name, "map" | "flatMap") => (**inner).clone(),
            Type::List(element) => (**element).clone(),
            Type::Named(_) if self.maps_optional(owner, name) => owner.clone(),
            Type::Named(_) | Type::Map(_) | Type::Maybe(_) => return,
        };
        let brace = if self.sign(after_name, "{") {
            Some(after_name)
        } else if self.sign(after_name, "(") {
            let end = self.after(after_name);
            (after_name..end)
                .find(|i| self.sign(*i, "{") && self.is_argument(after_name, *i))
                .or_else(|| self.sign(end, "{").then_some(end))
        } else {
            None
        };
        if let Some(brace) = brace {
            self.opening.entry(brace).or_default().element.get_or_insert(element);
        }
    }
}
