//! The names a scope binds: `let`, `for`, `case`, and the parameters of a closure.

use crate::declarations::STRING_LITERAL;
use crate::lexer::Kind;
use crate::resolve::{Binding, Resolver, Scope};
use crate::types::{self, Type};

impl<'t> Resolver<'_, 't> {
    pub fn binding(&mut self, at: usize) {
        let name = self.word(at + 1);
        // `case let .found(a, b)` and `let (a, b)` bind names of a type not followed.
        if name.is_empty() || self.sign(at + 2, "(") || self.sign(at + 2, ".") {
            let end =
                self.tokens[at + 1..].iter().position(|t| t.is(")")).map_or(at, |i| at + 1 + i);
            for i in at + 1..end {
                if !self.word(i).is_empty() && !self.tokens[i].after_dot {
                    self.bind_unknown(self.word(i), i);
                }
            }
            return;
        }
        // `case .found(let a)`.
        if at > 0
            && matches!(self.tokens[at - 1].text, "(" | "," | ":")
            && (self.sign(at + 2, ",") || self.sign(at + 2, ")"))
        {
            self.bind_unknown(name, at);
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
        if conditional {
            kind = kind.map(|kind| kind.unwrapped().clone());
        }
        // `var name: Kind { return .first }`.
        if typed && self.sign(end, "{") {
            self.opening.entry(end).or_default().result.clone_from(&kind);
        }
        // A property of a type is found through the index, which knows its access.
        if self.scopes.last().is_some_and(|scope| scope.is_type) {
            return;
        }
        self.bind(name, kind, end.max(at + 2));
    }

    pub fn loop_scope(&mut self, at: usize) {
        let Some(within) = (at + 1..self.tokens.len().min(at + 30)).find(|i| self.word(*i) == "in")
        else {
            return;
        };
        let (list, _) = self.expression(within + 1);
        let Some(brace) = self.body(within + 1) else {
            return;
        };
        let element = match list.map(|list| list.unwrapped().clone()) {
            Some(Type::List(element)) if within == at + 2 => Some(*element),
            _ => None,
        };
        let mut scope = Scope { flows: true, ..Scope::default() };
        for i in at + 1..within {
            if !self.word(i).is_empty() && !self.tokens[i].after_dot {
                scope.bindings.push(Binding {
                    name: self.word(i),
                    kind: element.clone(),
                    from: brace,
                    until: usize::MAX,
                });
            }
        }
        // The `where` clause already sees the element.
        self.bind(self.word(at + 1), element, within + 1);
        self.opening.insert(brace, scope);
    }

    /// `case .lost, .found:` in a `switch`, and `if case .lost = body.phase`.
    pub fn case_patterns(&mut self, at: usize) {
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
                let (subject, after) = self.expression(end + 1);
                self.record(subject.as_ref(), name, start + 1);
                if let Some(subject) = subject.filter(|_| self.sign(start + 2, "(")) {
                    self.payload(&subject, name, start + 2, after);
                }
            }
            return;
        }
        let Some(subject) = self.scopes.last().and_then(|scope| scope.subject.clone()) else {
            return;
        };
        let mut i = start;
        while i < self.tokens.len() && !self.sign(i, ":") && self.word(i) != "where" {
            // `Layout.first` names its own type.
            let is_member = i > at + 1 && self.tokens[i - 1].kind == Kind::Word;
            if self.sign(i, ".") && !is_member {
                self.record(Some(&subject), self.word(i + 1), i + 1);
                if self.sign(i + 2, "(") {
                    self.payload(&subject, self.word(i + 1), i + 2, self.after(i + 2));
                }
                i += 2;
            } else if self.sign(i, "\"") {
                self.record(Some(&subject), STRING_LITERAL, i);
                i += 1;
            } else if self.sign(i, "(") {
                i = self.after(i);
            } else {
                i += 1;
            }
        }
    }

    /// Binds the names in `.found(a, let b)` to the types of the values the case holds.
    fn payload(&mut self, subject: &Type<'t>, name: &'t str, open: usize, from: usize) {
        let Type::Named(owner) = subject else { return };
        let kinds = self.index.payload(owner, name);
        let end = self.after(open);
        let (mut depth, mut position) = (0, 0);
        for at in open..end {
            match self.tokens[at].text {
                "(" => depth += 1,
                ")" => depth -= 1,
                "," if depth == 1 => position += 1,
                _ => {}
            }
            let last = self.sign(at + 1, ",") || self.sign(at + 1, ")");
            if depth == 1 && last && !self.word(at).is_empty() && !self.tokens[at].after_dot {
                let kind = kinds.get(position).and_then(|parameter| parameter.kind.clone());
                self.bind(self.word(at), kind, from);
            }
        }
    }

    /// A name bound without a known type hides an outer one, but not what a pattern found.
    fn bind_unknown(&mut self, name: &'t str, at: usize) {
        let known =
            |scope: &Scope<'t>| scope.bindings.iter().any(|b| b.name == name && b.from >= at);
        if !self.scopes.last().is_some_and(known) {
            self.bind(name, None, at);
        }
    }

    pub fn closure_parameters(&self, open: usize, scope: &mut Scope<'t>) {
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
                    scope.bindings.push(Binding { name, kind, from: at, until: usize::MAX });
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
        scope.bindings.push(Binding { name: "$", kind: element, from: open, until: usize::MAX });
    }
}
