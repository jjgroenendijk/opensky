//! Follows the types through one file: `body.phase == .lost` asks for `phase` on the type of
//! `body`, then for `lost` on the type of `phase`. It knows locals, parameters, `self`,
//! loops, and the common closures; an expression it cannot follow has no type.

use crate::file::{parameters, sign, word};
use crate::hash::HashMap;
use crate::index::{Index, View};
use crate::lexer::{Kind, Token};
use crate::types::{self, Type};

/// One use of a member of a type.
#[derive(PartialEq, Eq, Hash, Clone, Copy, Debug)]
pub struct Use<'a> {
    pub owner: &'a str,
    pub name: &'a str,
}

struct Binding<'t> {
    name: &'t str,
    kind: Option<Type<'t>>,
    /// The token after the statement that binds it.
    from: usize,
}

#[derive(Default)]
struct Scope<'t> {
    bindings: Vec<Binding<'t>>,
    owner: Option<&'t str>,
    /// What a `switch` tests, for its `case .name`.
    subject: Option<Type<'t>>,
    /// What a closure gets as `$0`.
    element: Option<Type<'t>>,
    result: Option<Type<'t>>,
    is_type: bool,
}

pub struct Resolver<'r, 't> {
    tokens: &'r [Token<'t>],
    index: &'r Index<'t>,
    view: View<'t>,
    scopes: Vec<Scope<'t>>,
    /// The scope the brace at an index opens.
    opening: HashMap<usize, Scope<'t>>,
    pub uses: HashMap<Use<'t>, u32>,
}

const SAME: &[&str] = &[
    "filter",
    "sorted",
    "reversed",
    "prefix",
    "suffix",
    "dropFirst",
    "dropLast",
    "shuffled",
    "lazy",
];
const ELEMENT: &[&str] =
    &["first", "last", "randomElement", "min", "max", "removeFirst", "removeLast", "popLast"];

impl<'r, 't> Resolver<'r, 't> {
    pub fn uses(
        tokens: &'r [Token<'t>],
        index: &'r Index<'t>,
        view: View<'t>,
    ) -> HashMap<Use<'t>, u32> {
        let mut resolver = Resolver {
            tokens,
            index,
            view,
            scopes: vec![Scope::default()],
            opening: HashMap::default(),
            uses: HashMap::default(),
        };
        for at in 0..tokens.len() {
            resolver.step(at);
        }
        resolver.uses
    }

    fn sign(&self, at: usize, text: &str) -> bool {
        sign(self.tokens, at, text)
    }

    fn word(&self, at: usize) -> &'t str {
        word(self.tokens, at)
    }

    /// The index after the bracket that closes the one at `open`.
    fn after(&self, open: usize) -> usize {
        let mut depth = 0;
        for (at, token) in self.tokens.iter().enumerate().skip(open) {
            if token.kind == Kind::Sign {
                match token.text {
                    "(" | "[" | "{" => depth += 1,
                    ")" | "]" | "}" => {
                        depth -= 1;
                        if depth == 0 {
                            return at + 1;
                        }
                    }
                    _ => {}
                }
            }
        }
        self.tokens.len()
    }

    /// The `{` that opens the body of a statement, past the closures in its brackets.
    fn body(&self, start: usize) -> Option<usize> {
        let mut at = start;
        while at < self.tokens.len() {
            match self.tokens[at].text {
                "{" => return Some(at),
                "}" | ")" | "]" => return None,
                "(" | "[" => at = self.after(at),
                _ => at += 1,
            }
        }
        None
    }

    fn step(&mut self, at: usize) {
        let token = self.tokens[at];
        if token.kind == Kind::Sign {
            match token.text {
                "{" => {
                    let mut scope = self.opening.remove(&at).unwrap_or_default();
                    self.closure_parameters(at, &mut scope);
                    self.scopes.push(scope);
                }
                "}" if self.scopes.len() > 1 => {
                    self.scopes.pop();
                }
                "(" if !self.is_call(at) => {
                    self.expression(at);
                }
                "$" => {
                    self.expression(at);
                }
                _ => {}
            }
            return;
        }
        if token.kind != Kind::Word || token.after_dot {
            return;
        }
        match token.text {
            "struct" | "class" | "enum" | "actor" | "protocol" | "extension" => self.type_scope(at),
            "func" | "init" | "subscript" if !self.sign(at + 1, ".") => self.function_scope(at),
            "let" | "var" => self.binding(at),
            "for" => self.loop_scope(at),
            "switch" => {
                let (subject, _) = self.expression(at + 1);
                if let Some(brace) = self.body(at + 1) {
                    self.opening.entry(brace).or_default().subject = subject;
                }
            }
            "case" => self.case_patterns(at),
            "return" => {
                let result = self.scopes.iter().rev().find_map(|scope| scope.result.clone());
                self.implicit(at + 1, result.as_ref());
                self.expression(at + 1);
            }
            _ => {
                self.expression(at);
            }
        }
    }

    fn is_call(&self, open: usize) -> bool {
        open > 0
            && !self.tokens[open].starts_line
            && (self.tokens[open - 1].kind != Kind::Sign
                || matches!(self.tokens[open - 1].text, ")" | "]" | ">" | "?" | "!"))
    }

    fn type_scope(&mut self, at: usize) {
        let mut name = at + 1;
        while self.sign(name + 1, ".") {
            name += 2;
        }
        if !self.tokens.get(name).is_some_and(Token::is_type_name) {
            return;
        }
        if let Some(brace) = self.body(at + 1) {
            let scope = Scope { owner: Some(self.word(name)), is_type: true, ..Scope::default() };
            self.opening.insert(brace, scope);
        }
    }

    fn function_scope(&mut self, at: usize) {
        let Some(open) = (at + 1..self.tokens.len().min(at + 40)).find(|i| self.sign(*i, "("))
        else {
            return;
        };
        let mut end = self.after(open);
        let mut result = None;
        while end < self.tokens.len() && !self.sign(end, "{") {
            if self.sign(end, "-") && self.sign(end + 1, ">") {
                (result, end) = types::parse(self.tokens, end + 2);
                continue;
            }
            // A protocol requirement has no body.
            if self.tokens[end].starts_line
                && !matches!(self.tokens[end].text, "where" | "-" | "async" | "throws")
            {
                return;
            }
            end += 1;
        }
        let tokens = self.tokens;
        let bindings = parameters(tokens, open)
            .into_iter()
            .filter_map(|parameter| {
                let name = (open..end).find(|i| tokens[*i].text == parameter.name)?;
                Some(Binding { name: tokens[name].text, kind: parameter.kind, from: end })
            })
            .collect();
        self.opening.insert(end, Scope { bindings, result, ..Scope::default() });
    }

    fn bind(&mut self, name: &'t str, kind: Option<Type<'t>>, from: usize) {
        if let Some(scope) = self.scopes.last_mut() {
            scope.bindings.push(Binding { name, kind, from });
        }
    }

    fn binding(&mut self, at: usize) {
        let name = self.word(at + 1);
        // `case let .found(a, b)` and `let (a, b)` bind names of a type not followed.
        if name.is_empty() || self.sign(at + 2, "(") || self.sign(at + 2, ".") {
            let end =
                self.tokens[at + 1..].iter().position(|t| t.is(")")).map_or(at, |i| at + 1 + i);
            for i in at + 1..end {
                if !self.word(i).is_empty() && !self.tokens[i].after_dot {
                    self.bind(self.word(i), None, i);
                }
            }
            return;
        }
        let conditional =
            at > 0 && matches!(self.tokens[at - 1].text, "if" | "while" | "," | "guard");
        let typed = self.sign(at + 2, ":");
        let (written, mut end) =
            if typed { types::parse(self.tokens, at + 3) } else { (None, at + 2) };
        let mut kind = written.clone();
        if self.sign(end, "=") && !self.sign(end + 1, "=") {
            self.implicit(end + 1, written.as_ref());
            let (value, after) = self.value(end + 1);
            end = after;
            if !typed {
                kind = value;
            }
        } else if conditional && !typed {
            kind = self.lookup(name, at);
        }
        // A property of a type is found through the index, which knows its access.
        if self.scopes.last().is_some_and(|scope| scope.is_type) {
            return;
        }
        self.bind(name, kind, end.max(at + 2));
    }

    fn loop_scope(&mut self, at: usize) {
        let Some(within) = (at + 1..self.tokens.len().min(at + 30)).find(|i| self.word(*i) == "in")
        else {
            return;
        };
        let (list, _) = self.expression(within + 1);
        let Some(brace) = self.body(within + 1) else {
            return;
        };
        let element = match list {
            Some(Type::List(element)) if within == at + 2 => Some(*element),
            _ => None,
        };
        let mut scope = Scope::default();
        for i in at + 1..within {
            if !self.word(i).is_empty() && !self.tokens[i].after_dot {
                scope.bindings.push(Binding {
                    name: self.word(i),
                    kind: element.clone(),
                    from: brace,
                });
            }
        }
        // The `where` clause already sees the element.
        self.bind(self.word(at + 1), element, within + 1);
        self.opening.insert(brace, scope);
    }

    /// `case .lost, .found:` in a `switch`, and `if case .lost = body.phase`.
    fn case_patterns(&mut self, at: usize) {
        let start = if matches!(self.word(at + 1), "let" | "var") { at + 2 } else { at + 1 };
        let previous = if at > 0 { self.tokens[at - 1].text } else { "" };
        if matches!(previous, "if" | "guard" | "while" | "," | "for") {
            let Some(name) = self.sign(start, ".").then(|| self.word(start + 1)) else {
                return;
            };
            let mut end = start + 2;
            if self.sign(end, "(") {
                end = self.after(end);
            }
            if self.sign(end, "=") {
                let (subject, _) = self.expression(end + 1);
                self.record(subject.as_ref(), name, start + 1);
            }
            return;
        }
        let Some(subject) = self.scopes.last().and_then(|scope| scope.subject.clone()) else {
            return;
        };
        let mut i = start;
        while i < self.tokens.len() && !self.sign(i, ":") {
            if self.sign(i, ".") {
                self.record(Some(&subject), self.word(i + 1), i + 1);
                i += 2;
            } else if self.sign(i, "(") {
                i = self.after(i);
            } else {
                i += 1;
            }
        }
    }

    fn closure_parameters(&self, open: usize, scope: &mut Scope<'t>) {
        let element = scope.element.take();
        let mut at = open + 1;
        if self.sign(at, "[") {
            at = self.after(at);
        }
        let mut names = Vec::new();
        let limit = self.tokens.len().min(at + 40);
        while at < limit {
            let token = &self.tokens[at];
            if token.kind == Kind::Word && token.is("in") {
                let single = names.len() == 1;
                for (name, i) in names {
                    let written = if self.sign(i + 1, ":") {
                        types::parse(self.tokens, i + 2).0
                    } else {
                        None
                    };
                    let kind = written.or_else(|| element.clone().filter(|_| single));
                    scope.bindings.push(Binding { name, kind, from: at });
                }
                return;
            }
            match token.text {
                "(" | ")" | "," | "_" => {}
                ":" => {
                    at = types::parse(self.tokens, at + 1).1.max(at + 1);
                    continue;
                }
                _ if token.kind == Kind::Word && !token.after_dot => names.push((token.text, at)),
                _ if token.kind == Kind::Marked => {}
                _ => break,
            }
            at += 1;
        }
        scope.bindings.push(Binding { name: "$", kind: element, from: open });
    }

    fn lookup(&mut self, name: &'t str, at: usize) -> Option<Type<'t>> {
        for scope in self.scopes.iter().rev() {
            if let Some(found) =
                scope.bindings.iter().rev().find(|b| b.name == name && b.from <= at)
            {
                return found.kind.clone();
            }
        }
        let owner = self.owner()?;
        self.member(&Type::Named(owner), name, at)
    }

    fn owner(&self) -> Option<&'t str> {
        self.scopes.iter().rev().find_map(|scope| scope.owner)
    }

    fn record(&mut self, owner: Option<&Type<'t>>, name: &'t str, at: usize) {
        if let Some(owner) = owner {
            self.member(owner, name, at);
        }
    }

    /// Notes the use of a member and returns its type.
    fn member(&mut self, owner: &Type<'t>, name: &'t str, at: usize) -> Option<Type<'t>> {
        match owner {
            Type::Named(owner) => {
                let (declared_on, result) = self.index.member(owner, name, &self.view)?;
                let line = self.tokens[at.min(self.tokens.len() - 1)].line;
                self.uses.entry(Use { owner: declared_on, name }).or_insert(line);
                result
            }
            Type::List(element) if ELEMENT.contains(&name) => Some((**element).clone()),
            Type::List(_) | Type::Map(_) if SAME.contains(&name) => Some(owner.clone()),
            Type::Map(value) if name == "values" => Some(Type::List(value.clone())),
            Type::List(_) | Type::Map(_) => None,
        }
    }

    /// `.name` where the place around it tells the type.
    fn implicit(&mut self, at: usize, kind: Option<&Type<'t>>) {
        if self.sign(at, ".") && !self.word(at + 1).is_empty() {
            self.record(kind, self.word(at + 1), at + 1);
            if self.sign(at + 2, "(")
                && let Some(kind) = kind
            {
                self.arguments(at + 2, kind, self.word(at + 1));
            }
        }
    }

    /// The `label: .name` arguments of a call, against the parameters of what it calls.
    fn arguments(&mut self, open: usize, owner: &Type<'t>, name: &'t str) {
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
            if starts && self.sign(value, ".") {
                let kind = self.index.parameter(owner, name, label, &self.view);
                self.implicit(value, kind.as_ref());
            }
            at += 1;
        }
    }

    /// An expression that is a whole value: an operator after it makes its type unknown.
    fn value(&mut self, at: usize) -> (Option<Type<'t>>, usize) {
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
        (kind.filter(|_| ends), end)
    }

    /// Reads `a.b(c)?.d` from its first token and returns its type and the index after it.
    fn expression(&mut self, start: usize) -> (Option<Type<'t>>, usize) {
        let mut at = start;
        while matches!(self.word(at), "try" | "await" | "unsafe")
            || self.sign(at, "!") && at > start
            || self.sign(at, "?") && at > start
        {
            at += 1;
        }
        let Some(first) = self.tokens.get(at).copied() else {
            return (None, at);
        };
        let mut kind;
        let mut callee: Option<(Type<'t>, &'t str)> = None;
        if first.is("(") {
            let (inner, end) = self.value(at + 1);
            kind = inner.filter(|_| self.sign(end, ")"));
            at = self.after(at);
        } else if first.is("$") {
            kind = self.lookup("$", at).filter(|_| self.word(at + 1) == "0");
            at += 2;
        } else if first.kind != Kind::Word || first.after_dot {
            return (None, at + 1);
        } else if first.is("self") || first.is("Self") {
            kind = self.owner().map(Type::Named);
            at += 1;
        } else if first.is_type_name() {
            let (written, end) = types::parse(self.tokens, at);
            // `Outer.Inner.make()`: the parser stops before the lowercase name.
            let (name, end) = if written.is_some() {
                (written, end)
            } else {
                (Some(Type::Named(self.last_type_name(at).0)), self.last_type_name(at).1)
            };
            kind = name.map(|name| self.index.unaliased(name));
            at = end;
            if let Some(owner) = kind.clone() {
                callee = Some((owner, "init"));
            }
        } else {
            kind = self.lookup(first.text, at);
            if let Some(owner) = self.owner() {
                callee = Some((Type::Named(owner), first.text));
            }
            at += 1;
        }
        while let Some(next) = self.tokens.get(at).copied() {
            if (next.is("?") || next.is("!"))
                && !next.starts_line
                && !self.sign(at + 1, "?")
                && !self.sign(at + 1, "=")
            {
                // `a ? b : c` has a space, which the lexer drops: only a chain goes on.
                let chains = matches!(self.tokens.get(at + 1), Some(t) if t.is(".") || t.is("[") || t.is("("));
                let ends = self.tokens.get(at + 1).is_none_or(|t| {
                    t.starts_line || matches!(t.text, "," | ")" | "}" | "]" | "{" | "else")
                });
                if !(chains || ends && next.is("!")) {
                    break;
                }
                at += 1;
            } else if next.is(".") && !self.word(at + 1).is_empty() {
                let name = self.word(at + 1);
                let owner = kind.take();
                kind = owner.as_ref().and_then(|owner| self.member(owner, name, at + 1));
                if let Some(owner) = &owner {
                    self.closure_element(owner, at + 2);
                }
                callee = owner.map(|owner| (owner, name));
                at += 2;
            } else if next.is("(") && !next.starts_line {
                if let Some((owner, name)) = callee.take() {
                    self.arguments(at, &owner, name);
                }
                at = self.after(at);
            } else if next.is("[") && !next.starts_line {
                kind = match kind {
                    Some(Type::List(element) | Type::Map(element)) => Some(*element),
                    _ => None,
                };
                at = self.after(at);
            } else {
                break;
            }
        }
        if self.word(at) == "as" {
            let written =
                if self.sign(at + 1, "?") || self.sign(at + 1, "!") { at + 2 } else { at + 1 };
            return types::parse(self.tokens, written);
        }
        self.comparison(at, kind.as_ref());
        (kind, at)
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
        let signs = self.tokens[at.min(self.tokens.len())..]
            .iter()
            .take(2)
            .take_while(|t| matches!(t.text, "=" | "!" | "<" | ">" | "?"))
            .count();
        if signs > 0 && self.sign(at + signs, ".") {
            self.implicit(at + signs, kind);
        }
    }

    /// The closure of `list.filter { $0 }` or of `optional.map { $0 }` gets the value inside.
    fn closure_element(&mut self, owner: &Type<'t>, after_name: usize) {
        let element = match owner {
            Type::List(element) => (**element).clone(),
            Type::Named(_) if matches!(self.word(after_name - 1), "map" | "flatMap") => {
                owner.clone()
            }
            Type::Named(_) | Type::Map(_) => return,
        };
        let brace = if self.sign(after_name, "{") {
            Some(after_name)
        } else if self.sign(after_name, "(") {
            let end = self.after(after_name);
            (after_name..end)
                .find(|i| self.sign(*i, "{"))
                .or_else(|| self.sign(end, "{").then_some(end))
        } else {
            None
        };
        if let Some(brace) = brace {
            self.opening.entry(brace).or_default().element.get_or_insert(element);
        }
    }
}

/// The type every overload gives a parameter, or none when they differ.
pub fn agreed<'b, 'a: 'b>(kinds: impl Iterator<Item = &'b Option<Type<'a>>>) -> Option<Type<'a>> {
    let mut kinds = kinds.peekable();
    let first = kinds.peek().copied()?;
    if kinds.all(|kind| kind == first) { first.clone() } else { None }
}
