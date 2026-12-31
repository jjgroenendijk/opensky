//! Follows the types through one file: `body.phase == .lost` asks for `phase` on the type of
//! `body`, then for `lost` on the type of `phase`. It knows locals, parameters, `self`,
//! loops, and the common closures; an expression it cannot follow has no type.

use crate::declarations::STRING_LITERAL;
use crate::family::Fault;
use crate::file::{Access, SwiftFile, What, parameters, sign, word};
use crate::hash::HashMap;
use crate::index::{Index, View};
use crate::lexer::{Kind, Token};
use crate::types::{self, Type};

/// A use of a member that cannot be right.
#[derive(Debug)]
pub struct Problem<'a> {
    pub line: u32,
    pub owner: &'a str,
    pub name: &'a str,
    pub fault: Fault,
}

/// What the resolver learns about one file.
#[derive(Default)]
pub struct Resolved<'a> {
    pub uses: HashMap<Use<'a>, u32>,
    pub problems: Vec<Problem<'a>>,
}

/// One use of a member of a type.
#[derive(PartialEq, Eq, Hash, Clone, Copy, Debug)]
pub struct Use<'a> {
    pub owner: &'a str,
    pub name: &'a str,
}

pub struct Binding<'t> {
    pub name: &'t str,
    pub kind: Option<Type<'t>>,
    /// The token after the statement that binds it.
    pub from: usize,
    /// The end of the body it is known in: `if let`.
    pub until: usize,
}

#[derive(Default)]
pub struct Scope<'t> {
    pub bindings: Vec<Binding<'t>>,
    pub owner: Option<&'t str>,
    /// What a `switch` tests, for its `case .name`.
    pub subject: Option<Type<'t>>,
    /// What a closure gets as `$0`.
    pub element: Option<Type<'t>>,
    pub result: Option<Type<'t>>,
    pub is_type: bool,
    /// The body of an `if` or a loop: a `return` in it leaves the scope around it.
    pub flows: bool,
}

pub struct Resolver<'r, 't> {
    pub file: &'t SwiftFile<'t>,
    pub tokens: &'r [Token<'t>],
    pub index: &'r Index<'t>,
    pub view: View<'t>,
    pub scopes: Vec<Scope<'t>>,
    /// The scope the brace at an index opens.
    pub opening: HashMap<usize, Scope<'t>>,
    /// The private aliases of the file, which hide a type of the same name.
    aliases: HashMap<&'t str, Option<&'t Type<'t>>>,
    /// The brace and the end of the body that the last `if` or `while` opens.
    condition: Option<(usize, usize)>,
    /// The index after the closing bracket, for each opening one.
    ends: Vec<usize>,
    found: Resolved<'t>,
}

/// The words before a brace that only groups statements.
const FLOW: &[&str] = &["else", "do", "defer", "repeat", "get"];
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
    pub fn read(
        file: &'t SwiftFile<'t>,
        tokens: &'r [Token<'t>],
        index: &'r Index<'t>,
        view: View<'t>,
    ) -> Resolved<'t> {
        let private = file.declarations.iter().filter(|item| item.what == What::Alias);
        let private = private.filter(|item| item.access == Access::Hidden);
        let mut aliases = HashMap::default();
        for item in private {
            // Two types of the file can each have their own alias of one name.
            let kind = aliases.entry(item.name).or_insert(item.result.as_ref());
            if *kind != item.result.as_ref() {
                *kind = None;
            }
        }
        let mut resolver = Resolver {
            file,
            tokens,
            index,
            view,
            scopes: vec![Scope::default()],
            opening: HashMap::default(),
            aliases,
            ends: ends(tokens),
            condition: None,
            found: Resolved::default(),
        };
        for at in 0..tokens.len() {
            resolver.step(at);
        }
        let mut found = resolver.found;
        // An expression can be read twice, from its start and from inside.
        found.problems.sort_unstable_by_key(|problem| (problem.line, problem.owner, problem.name));
        found.problems.dedup_by_key(|problem| (problem.line, problem.owner, problem.name));
        found
    }

    pub fn sign(&self, at: usize, text: &str) -> bool {
        sign(self.tokens, at, text)
    }

    pub fn word(&self, at: usize) -> &'t str {
        word(self.tokens, at)
    }

    /// The index after the bracket that closes the one at `open`.
    pub fn after(&self, open: usize) -> usize {
        self.ends.get(open).copied().unwrap_or(self.tokens.len())
    }

    /// The type a name stands for in this file.
    pub fn meant(&self, written: Type<'t>) -> Option<Type<'t>> {
        if let Type::Named(name) = &written
            && let Some(own) = self.aliases.get(name)
        {
            return own.cloned();
        }
        Some(self.index.unaliased(written))
    }

    /// The `{` that opens the body of a statement, past the closures in its brackets.
    pub fn body(&self, start: usize) -> Option<usize> {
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
                    scope.flows |= at > 0 && FLOW.contains(&self.tokens[at - 1].text);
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
                // `.tags` of Swift Testing takes a `Tag`, which our tests extend.
                "." if self.word(at + 1) == "tags"
                    && self.sign(at + 2, "(")
                    && (self.sign(at.wrapping_sub(1), "(")
                        || self.sign(at.wrapping_sub(1), ",")) =>
                {
                    self.tags(at + 2);
                }
                _ => {}
            }
            return;
        }
        // `$context` is a property wrapper, not the value in it.
        if token.kind != Kind::Word || token.after_dot || at > 0 && self.sign(at - 1, "$") {
            return;
        }
        match token.text {
            "struct" | "class" | "enum" | "actor" | "protocol" | "extension" => self.type_scope(at),
            "func" | "init" | "subscript" if !self.sign(at + 1, ".") => self.function_scope(at),
            "let" | "var" => self.binding(at),
            "for" => self.loop_scope(at),
            "if" | "while" | "catch" => {
                self.condition = self.body(at + 1).map(|brace| (brace, self.after(brace)));
                if let Some((brace, _)) = self.condition {
                    self.opening.entry(brace).or_default().flows = true;
                }
            }
            "guard" => self.condition = None,
            "switch" => {
                let (subject, _) = self.value(at + 1);
                if let Some(brace) = self.body(at + 1) {
                    let scope = self.opening.entry(brace).or_default();
                    (scope.subject, scope.flows) = (subject, true);
                }
            }
            "case" => self.case_patterns(at),
            "return" => {
                let left = self.scopes.iter().rev().find(|scope| !scope.flows);
                let result = left.and_then(|scope| scope.result.clone());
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
        let name = self.word(at).eq("func").then(|| self.word(at + 1));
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
        // A local function hides a method of the same name.
        if let Some(name) = name
            && self.scopes.last().is_some_and(|scope| !scope.is_type)
        {
            self.bind(name, result.clone(), at);
        }
        let tokens = self.tokens;
        let bindings = parameters(tokens, open)
            .into_iter()
            .filter_map(|parameter| {
                let name = (open..end).find(|i| tokens[*i].text == parameter.name)?;
                Some(Binding {
                    name: tokens[name].text,
                    kind: parameter.kind,
                    from: end,
                    until: usize::MAX,
                })
            })
            .collect();
        self.opening.insert(end, Scope { bindings, result, ..Scope::default() });
    }

    pub fn bind(&mut self, name: &'t str, kind: Option<Type<'t>>, from: usize) {
        let until = match self.condition {
            Some((brace, end)) if from <= brace => end,
            _ => usize::MAX,
        };
        if let Some(scope) = self.scopes.last_mut() {
            scope.bindings.push(Binding { name, kind, from, until });
        }
    }

    pub fn lookup(&mut self, name: &'t str, at: usize) -> Option<Type<'t>> {
        if let Some(found) = self.bound(name, at) {
            return match &found.kind {
                Some(Type::Named("Self")) => self.owner().map(Type::Named),
                kind => kind.clone(),
            };
        }
        let owner = self.owner()?;
        // The name can be a function or a variable outside of any type.
        self.member_if_any(&Type::Named(owner), name, at)
    }

    pub fn bound(&self, name: &str, at: usize) -> Option<&Binding<'t>> {
        let holds = |b: &&Binding<'t>| b.name == name && b.from <= at && at < b.until;
        self.scopes.iter().rev().find_map(|scope| scope.bindings.iter().rev().find(holds))
    }

    pub fn owner(&self) -> Option<&'t str> {
        self.scopes.iter().rev().find_map(|scope| scope.owner)
    }

    pub fn record(&mut self, owner: Option<&Type<'t>>, name: &'t str, at: usize) {
        if let Some(owner) = owner {
            self.member(owner, name, at);
        }
    }

    pub fn report(&mut self, owner: &'t str, name: &'t str, at: usize, fault: Fault) {
        let line = self.tokens[at.min(self.tokens.len() - 1)].line;
        self.found.problems.push(Problem { line, owner, name, fault });
    }

    /// Notes the use of a member and returns its type. It reports one that cannot be used.
    pub fn member(&mut self, owner: &Type<'t>, name: &'t str, at: usize) -> Option<Type<'t>> {
        let owner = owner.unwrapped();
        if let Type::Named(owner) = owner
            && !matches!(name, "init" | "subscript" | STRING_LITERAL)
            && !self.aliases.contains_key(owner)
            && let Some(fault) = self.index.fault(self.file, owner, name)
        {
            self.report(owner, name, at, fault);
        }
        self.member_if_any(owner, name, at)
    }

    fn member_if_any(&mut self, owner: &Type<'t>, name: &'t str, at: usize) -> Option<Type<'t>> {
        match owner.unwrapped() {
            Type::Named(owner) => {
                let line = self.tokens[at.min(self.tokens.len() - 1)].line;
                let Some((declared_on, result)) = self.index.member(owner, name, &self.view) else {
                    if self.index.system.contains_key(&(*owner, "")) {
                        self.found.uses.entry(Use { owner, name }).or_insert(line);
                    }
                    return None;
                };
                self.found.uses.entry(Use { owner: declared_on, name }).or_insert(line);
                result
            }
            Type::List(element) if ELEMENT.contains(&name) => Some((**element).clone()),
            Type::List(_) | Type::Map(_) if SAME.contains(&name) => Some(owner.unwrapped().clone()),
            Type::Map(value) if name == "values" => Some(Type::List(value.clone())),
            Type::List(_) | Type::Map(_) | Type::Maybe(_) => None,
        }
    }

    /// `.name` where the place around it tells the type.
    pub fn implicit(&mut self, at: usize, kind: Option<&Type<'t>>) {
        let kind = kind.map(Type::unwrapped);
        if self.sign(at, "\"") {
            self.record(kind, STRING_LITERAL, at);
        } else if self.sign(at, "[")
            && let Some(Type::List(element)) = kind
            && !self.chains(self.after(at))
        {
            self.implicit(at + 1, Some(element));
        } else if self.sign(at, ".") && !self.word(at + 1).is_empty() {
            self.record(kind, self.word(at + 1), at + 1);
            if self.sign(at + 2, "(")
                && let Some(kind) = kind
            {
                self.arguments(at + 2, kind, self.word(at + 1));
            }
        }
    }

    fn tags(&mut self, open: usize) {
        for at in open..self.after(open) {
            if self.sign(at, ".") {
                self.record(Some(&Type::Named("Tag")), self.word(at + 1), at + 1);
            }
        }
    }
}

fn ends(tokens: &[Token<'_>]) -> Vec<usize> {
    let mut ends = vec![tokens.len(); tokens.len()];
    let mut open = Vec::new();
    for (at, token) in tokens.iter().enumerate().filter(|(_, token)| token.kind == Kind::Sign) {
        match token.text {
            "(" | "[" | "{" => open.push(at),
            ")" | "]" | "}" => {
                if let Some(start) = open.pop() {
                    ends[start] = at + 1;
                }
            }
            _ => {}
        }
    }
    ends
}

/// The type every overload gives a parameter, or none when they differ.
pub fn agreed<'b, 'a: 'b>(kinds: impl Iterator<Item = &'b Option<Type<'a>>>) -> Option<Type<'a>> {
    let mut kinds = kinds.peekable();
    let first = kinds.peek().copied()?;
    if kinds.all(|kind| kind == first) { first.clone() } else { None }
}
