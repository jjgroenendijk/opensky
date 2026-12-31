//! Reads the declarations of one file: what other files can name, and what clients see of it.

use crate::file::{
    Access, Declaration, MODIFIERS, Parameter, Part, Signature, SwiftFile, What, access, modifiers,
    parameters, setter, sign, signature_end, word,
};
use crate::hash::HashMap;
use crate::lexer::{Kind, Token};
use crate::types::{self, Type};

struct Scope<'a> {
    /// `None` is a body: a function, a closure, an accessor.
    owner: Option<&'a str>,
    default: Access,
    is_public_enum: bool,
    /// Its stored properties are part of the layout.
    stores: bool,
    is_protocol: bool,
}

/// The member a text uses where a type of our own is expected.
pub const STRING_LITERAL: &str = "init(stringLiteral:)";

const BODY: Scope<'_> = Scope {
    owner: None,
    default: Access::Hidden,
    is_public_enum: false,
    stores: false,
    is_protocol: false,
};

/// One declaration keyword and what stands around it.
struct Site<'a> {
    at: usize,
    owner: Option<&'a str>,
    access: Access,
    setter: Access,
    is_static: bool,
    stores: bool,
    required: bool,
}

impl Site<'_> {
    fn is_public(&self) -> bool {
        self.access == Access::Public
    }
}

struct Reader<'r, 'a> {
    tokens: &'r [Token<'a>],
    file: &'r mut SwiftFile<'a>,
    scopes: Vec<Scope<'a>>,
    /// The scope the next `{` opens, by the index of that brace.
    opening: HashMap<usize, Scope<'a>>,
}

pub fn read<'a>(tokens: &[Token<'a>], file: &mut SwiftFile<'a>) {
    let mut reader = Reader { tokens, file, scopes: Vec::new(), opening: HashMap::default() };
    for (at, token) in tokens.iter().enumerate() {
        reader.step(at, token);
    }
}

/// The names in a range of tokens. A file in the middle of an edit can end too early.
fn names<'a>(tokens: &[Token<'a>], from: usize, to: usize) -> Vec<&'a str> {
    let range = tokens.get(from..to).unwrap_or_default();
    let named = range.iter().filter(|token| token.kind != Kind::Sign);
    named.map(|token| token.text.trim_start_matches('@')).collect()
}

/// The values a case holds, `(ESMRecord, at: Int)`, in order. Without a label it is `_`.
fn payload<'a>(tokens: &[Token<'a>], open: usize) -> Vec<Parameter<'a>> {
    let mut found = Vec::new();
    let mut depth = 0;
    for at in open..tokens.len() {
        let token = &tokens[at];
        let starts = depth == 1 && (tokens[at - 1].is("(") || tokens[at - 1].is(","));
        if starts && !token.is(")") {
            let labelled = sign(tokens, at + 1, ":");
            let label = if labelled { token.text } else { "_" };
            let kind = types::parse(tokens, if labelled { at + 2 } else { at }).0;
            found.push(Parameter { label, name: label, kind });
        }
        match token.text {
            "(" | "[" | "<" => depth += 1,
            ")" | "]" => depth -= 1,
            ">" if !tokens[at - 1].is("-") => depth -= 1,
            _ => {}
        }
        if depth == 0 {
            break;
        }
    }
    found
}

fn type_names<'a>(tokens: &[Token<'a>], from: usize, to: usize) -> Vec<&'a str> {
    let range = tokens.get(from..to).unwrap_or_default();
    range.iter().filter(|token| token.is_type_name()).map(|token| token.text).collect()
}

/// The names after a colon, without the arguments of a generic parent.
fn parent_names<'a>(tokens: &[Token<'a>], from: usize, to: usize) -> Vec<&'a str> {
    let mut depth = 0;
    let mut found = Vec::new();
    for token in tokens.get(from..to).unwrap_or_default() {
        match token.text {
            "<" => depth += 1,
            ">" => depth -= 1,
            name if depth == 0 && token.is_type_name() => found.push(name),
            _ => {}
        }
    }
    found
}

impl<'a> Reader<'_, 'a> {
    fn step(&mut self, at: usize, token: &Token<'a>) {
        match token.kind {
            Kind::Sign if token.is("{") => {
                self.scopes.push(self.opening.remove(&at).unwrap_or(BODY));
            }
            Kind::Sign if token.is("}") => {
                self.scopes.pop();
            }
            Kind::Sign => {}
            Kind::Marked => {
                self.file.opaque_public |= matches!(token.text, "@inlinable" | "@usableFromInline");
            }
            Kind::Word if token.after_dot || sign(self.tokens, at + 1, ":") => {}
            Kind::Word => self.keyword(at, token.text),
        }
    }

    fn keyword(&mut self, at: usize, keyword: &'a str) {
        let scope = self.scopes.last();
        // A local declaration is no API.
        if scope.is_some_and(|scope| scope.owner.is_none()) {
            return;
        }
        let default = scope.map_or(Access::Internal, |scope| scope.default);
        let marks = modifiers(self.tokens, at);
        // An override says the member comes from a type above, often one of the system's.
        if marks.contains(&"override") {
            return;
        }
        let mut site = Site {
            at,
            owner: scope.and_then(|scope| scope.owner),
            access: access(&marks, default),
            setter: setter(&marks, access(&marks, default)),
            is_static: marks.contains(&"static"),
            stores: scope.is_some_and(|scope| scope.stores),
            required: scope.is_some_and(|scope| scope.is_protocol) && !marks.contains(&"optional"),
        };
        match keyword {
            "struct" | "class" | "enum" | "actor" | "protocol" | "extension" => {
                self.type_or_extension(&site, keyword);
            }
            "func" | "init" | "subscript" => self.function(&site, keyword),
            "var" | "let" => self.property(&site),
            "typealias" => self.alias(&site),
            "associatedtype" => {
                let name = word(self.tokens, at + 1);
                self.file.associated_in.extend(site.owner.map(|owner| (name, owner)));
                if sign(self.tokens, at + 2, ":") {
                    let port = types::parse(self.tokens, at + 3).0;
                    self.file.associated.extend(port.map(|port| (name, port)));
                }
                let end = signature_end(self.tokens, at);
                self.file.constraints.push((name, type_names(self.tokens, at + 2, end)));
            }
            "case" => {
                let public = scope.is_some_and(|scope| scope.is_public_enum);
                site.access = if public { Access::Public } else { default.max(Access::Internal) };
                self.cases(&site);
            }
            _ => {}
        }
    }

    fn signature(&self, site: &Site<'a>, to: usize) -> Signature<'a> {
        Signature {
            line: self.tokens[site.at].line,
            public: site.is_public(),
            part: Part::Member,
            names: names(self.tokens, site.at, to),
            values: Vec::new(),
            owner: site.owner,
        }
    }

    fn declare(&mut self, site: &Site<'a>, name: &'a str, what: What, result: Option<Type<'a>>) {
        if !name.is_empty() {
            self.file.declarations.push(Declaration {
                name,
                line: self.tokens[site.at].line,
                what,
                access: site.access,
                setter: site.setter,
                required: site.required,
                stored: false,
                is_type: matches!(what, What::Holder | What::Enum | What::Protocol | What::Alias),
                owner: site.owner,
                result,
                parameters: Vec::new(),
            });
        }
    }

    fn type_or_extension(&mut self, site: &Site<'a>, keyword: &'a str) {
        let (tokens, at) = (self.tokens, site.at);
        let next = word(tokens, at + 1);
        // `class func`, and `class var`.
        if MODIFIERS.contains(&next) || matches!(next, "" | "func" | "var" | "let" | "subscript") {
            return;
        }
        // `case actor` is no type.
        if !tokens.get(at + 1).is_some_and(Token::is_type_name) {
            return;
        }
        let mut end = signature_end(tokens, at);
        while end < tokens.len() && !sign(tokens, end, "{") {
            end += 1;
        }
        let mut name_at = at + 1;
        while sign(tokens, name_at + 1, ".") {
            name_at += 2;
        }
        let name = word(tokens, name_at);
        let head = self.generics(name_at + 1);
        let body = (head..end).find(|i| tokens[*i].is("where")).unwrap_or(end);
        let colon = (head..body).find(|i| sign(tokens, *i, ":"));
        if let Some(colon) = colon {
            self.file.parents.push((name, parent_names(tokens, colon, body)));
        }
        self.file.scopes.push(name);
        if keyword == "protocol" {
            self.file.protocols.push(name);
        }
        let mut signature = self.signature(site, end);
        if keyword == "extension" {
            signature.names = names(tokens, colon.map_or(at + 1, |colon| colon + 1), end);
            signature.owner = Some(name);
            signature.public |= colon.is_some();
            if colon.is_some() {
                signature.part = Part::Conformance;
            }
        } else {
            signature.names = names(tokens, at + 2, end);
            signature.part = Part::Head;
            let what = match keyword {
                "enum" => What::Enum,
                "protocol" => What::Protocol,
                _ => What::Holder,
            };
            self.declare(site, name, what, Some(Type::Named(name)));
        }
        self.file.signatures.push(signature);
        // Only a public extension or protocol makes its members public. The cases of a public
        // enum are public too, but its other members are not.
        let default = match keyword {
            "extension" | "protocol" => site.access,
            _ => site.access.min(Access::Internal),
        };
        let scope = Scope {
            owner: Some(name),
            default,
            is_public_enum: keyword == "enum" && site.is_public(),
            stores: matches!(keyword, "struct" | "class" | "actor"),
            is_protocol: keyword == "protocol",
        };
        self.opening.insert(end, scope);
    }

    /// Notes the generic parameters when a `<` stands at `open`. Returns the index after them.
    fn generics(&mut self, open: usize) -> usize {
        if !sign(self.tokens, open, "<") {
            return open;
        }
        let mut depth = 0;
        for at in open..self.tokens.len() {
            match self.tokens[at].text {
                "<" => depth += 1,
                ">" => depth -= 1,
                name if depth == 1 && matches!(self.tokens[at - 1].text, "<" | "," | "each") => {
                    self.file.generics.push(name);
                }
                _ => {}
            }
            if depth == 0 {
                return at + 1;
            }
        }
        self.tokens.len()
    }

    fn function(&mut self, site: &Site<'a>, keyword: &'a str) {
        let (tokens, at) = (self.tokens, site.at);
        self.generics(if keyword == "func" { at + 2 } else { at + 1 });
        let end = signature_end(tokens, at);
        let arrow =
            (at + 1..end).rev().find(|i| sign(tokens, *i, ">") && sign(tokens, *i - 1, "-"));
        let (name, result) = match keyword {
            "init" => (keyword, site.owner.map(Type::Named)),
            "func" => {
                let equals = sign(tokens, at + 1, "=") && sign(tokens, at + 2, "=");
                let name = if equals { "==" } else { word(tokens, at + 1) };
                (name, arrow.and_then(|arrow| types::parse(tokens, arrow + 1).0))
            }
            _ => (keyword, arrow.and_then(|arrow| types::parse(tokens, arrow + 1).0)),
        };
        if keyword == "init" && word(tokens, at + 2) == "stringLiteral" {
            self.declare(site, STRING_LITERAL, What::Function, None);
        }
        self.declare_with_parameters(site, name, result, at + 1);
        self.file.signatures.push(self.signature(site, end));
    }

    fn declare_with_parameters(
        &mut self,
        site: &Site<'a>,
        name: &'a str,
        result: Option<Type<'a>>,
        from: usize,
    ) {
        if !name.is_empty() {
            self.declare(site, name, What::Function, result);
            if let Some(declared) = self.file.declarations.last_mut() {
                declared.parameters = parameters(self.tokens, from);
            }
        }
    }

    fn property(&mut self, site: &Site<'a>) {
        let (tokens, at) = (self.tokens, site.at);
        let end = signature_end(tokens, at);
        let equals = (at..end).find(|i| sign(tokens, *i, "="));
        let typed = sign(tokens, at + 2, ":");
        let result = if typed {
            types::parse(tokens, at + 3).0
        } else {
            // `let store = Store()`.
            let made = equals.and_then(|equals| tokens.get(equals + 1));
            let called = equals.is_some_and(|equals| sign(tokens, equals + 2, "("));
            made.filter(|made| called && made.is_type_name()).map(|made| Type::Named(made.text))
        };
        self.declare(site, word(tokens, at + 1), What::Property, result);
        self.file.opaque_public |= !typed && site.is_public();
        let split = equals.unwrap_or(end);
        let observed = matches!(word(tokens, end + 1), "didSet" | "willSet");
        let computed = sign(tokens, end, "{") && equals.is_none() && !observed;
        let mut signature = self.signature(site, split);
        if !computed && !site.is_static && site.stores {
            signature.part = Part::Layout;
            if let Some(declared) = self.file.declarations.last_mut() {
                declared.stored = true;
            }
        }
        if !typed {
            signature.values = names(tokens, split, end);
        }
        self.file.signatures.push(signature);
    }

    fn alias(&mut self, site: &Site<'a>) {
        let (tokens, at) = (self.tokens, site.at);
        let (name, end) = (word(tokens, at + 1), signature_end(tokens, at));
        self.file.aliases.push((name, type_names(tokens, at + 2, end)));
        let kind = (at + 2..end).find(|i| sign(tokens, *i, "="));
        // `typealias Host = Loader & Saver` has the members of both.
        if (at..end).any(|i| sign(tokens, i, "&")) {
            self.file.parents.push((name, type_names(tokens, at + 2, end)));
        }
        self.declare(site, name, What::Alias, kind.and_then(|i| types::parse(tokens, i + 1).0));
        self.file.signatures.push(self.signature(site, end));
    }

    fn cases(&mut self, site: &Site<'a>) {
        let (tokens, at) = (self.tokens, site.at);
        let end = signature_end(tokens, at);
        let mut depth = 0;
        for i in at + 1..end {
            let token = &tokens[i];
            if token.is("(") {
                depth += 1;
            } else if token.is(")") {
                depth -= 1;
            } else if depth == 0
                && token.kind == Kind::Word
                && (i == at + 1 || sign(tokens, i - 1, ","))
            {
                self.declare(site, token.text, What::Case, site.owner.map(Type::Named));
                if let Some(declared) = self.file.declarations.last_mut()
                    && sign(tokens, i + 1, "(")
                {
                    declared.parameters = payload(tokens, i + 1);
                }
            }
        }
        let mut signature = self.signature(site, end);
        signature.part = Part::Layout;
        self.file.signatures.push(signature);
    }
}
