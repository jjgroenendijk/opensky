//! Small trees with one planted mistake each.

use crate::cli::{self, Check, Command, Scope, Topic};
use crate::file::{self, SwiftFile};
use crate::git::{self, Changes};
use crate::index::Index;
use crate::rules::RULES;
use crate::rules::missing_import::{missing, statement};
use crate::rules::public_import::mismatches;
use crate::tree::Tree;

const BODY: &str = "public struct Body {\n    public var phase: Phase = .idle\n    public var near: [Body] = []\n}\n";
const PHASE: &str = "public enum Phase { case idle, lost }\n";
const PORTS: &str = "import Bodies\nimport Phases\n";

fn read(path: &'static str, module: &'static str, source: &'static str) -> SwiftFile<'static> {
    file::read(path, module, source, &mut Vec::new())
}

/// The modules `code` misses, in a module that depends on `Bodies` and `Phases`.
fn found(code: &str) -> Vec<String> {
    let tree = tree(code);
    let index = Index::new(tree, &[], &[&tree[0]]);
    let mut modules: Vec<String> = missing(&index, &tree[0], None)
        .iter()
        .flat_map(|item| item.modules.iter().map(ToString::to_string))
        .collect();
    modules.sort();
    modules.dedup();
    modules
}

fn tree(code: &str) -> &'static [SwiftFile<'static>] {
    let body: &'static str = format!("public import Phases\n{BODY}").leak();
    let code: &'static str = code.to_owned().leak();
    vec![
        read("src/Sources/Game/Probe.swift", "Game", code),
        read("src/Sources/Game/Ports.swift", "Game", PORTS),
        read("src/Sources/Bodies/Body.swift", "Bodies", body),
        read("src/Sources/Phases/Phase.swift", "Phases", PHASE),
    ]
    .leak()
}

fn warnings(code: &str) -> Vec<(String, bool)> {
    let tree = tree(code);
    let index = Index::new(tree, &[], &[&tree[0]]);
    mismatches(&index, &tree[0])
        .into_iter()
        .map(|found| (found.module.into(), found.because.is_some()))
        .collect()
}

#[test]
fn a_type_name_needs_its_module() {
    assert_eq!(found("func f(_ body: Body) {}"), ["Bodies"]);
}

#[test]
fn a_case_needs_the_module_of_the_property_type() {
    for code in [
        "func f(_ body: Body) -> Bool { body.phase == .lost }",
        "func f(_ body: Body) { var body = body; body.phase = .lost }",
        "func f(_ body: Body) { switch body.phase { case .lost: break\n default: break } }",
        "func f(_ body: Body?) { if case .lost = body?.phase {} }",
        "func f(_ body: Body) { for other in body.near where other.phase == .lost {} }",
        "func f(_ body: Body) -> Bool { body.near.contains { $0.phase == .lost } }",
        "func f(_ body: Body) { guard let first = body.near.first else { return }\n _ = first.phase == .lost }",
        "struct S { private let body = Body()\n func f() -> Bool { body.phase == .lost } }",
        "func f(_ body: Body) -> String { \"\\(body.phase == .lost)\" }",
    ] {
        assert_eq!(found(&format!("import Bodies\n{code}")), ["Phases"], "{code}");
        assert!(found(&format!("import Bodies\nimport Phases\n{code}")).is_empty(), "{code}");
    }
}

#[test]
fn text_comments_and_own_types_need_nothing() {
    assert_eq!(found("// Body\nlet text = \"Body Phase\" /* Body */"), Vec::<String>::new());
    assert_eq!(
        found("struct Body { struct Phase {} }\nfunc f(_ body: Body) {}"),
        Vec::<String>::new()
    );
}

#[test]
fn a_local_hides_a_property() {
    let code = "import Bodies\nstruct S { let body: Body\n func f() { let body = make()\n _ = body.phase == .lost } }";
    assert_eq!(found(code), Vec::<String>::new());
}

#[test]
fn public_must_match_the_public_code() {
    assert_eq!(
        warnings("import Bodies\npublic func f(_ body: Body) {}"),
        [("Bodies".into(), true)]
    );
    assert_eq!(
        warnings("public import Bodies\npublic func f() { _ = Body() }"),
        [("Bodies".into(), false)]
    );
    // The compiler counts a stored property of a struct at any access.
    assert_eq!(
        warnings("public import Bodies\nstruct S { private let body: Body }"),
        Vec::<(String, bool)>::new()
    );
    assert_eq!(
        warnings("public import Bodies\npublic func f(_ body: Body) {}"),
        Vec::<(String, bool)>::new()
    );
}

#[test]
fn the_proposed_import_is_public_when_public_code_needs_it() {
    let tree = tree("public func f(_ body: Body) {}");
    assert_eq!(
        statement(&Index::new(tree, &[], &[&tree[0]]), &tree[0], "Bodies"),
        "public import Bodies"
    );
}

#[test]
fn the_type_is_found_through_common_swift_forms() {
    for code in [
        "func f(_ body: Body) throws { let first = try #require(body.near.first)\n _ = first.phase == .lost }",
        "struct S { let body: () -> Body?\n func f() -> Bool { body()?.phase == .lost } }",
        "func f(_ body: Body) -> Bool { body.near.map(\\.phase) == [.lost] }",
        "enum Found { case body(Body, at: Int) }\nfunc f(_ found: Found) { if case let .body(body, _) = found { _ = body.phase == .lost } }",
        "enum Found { case body(Body) }\nfunc f(_ found: Found) { switch found { case .body(let body): _ = body.phase == .lost } }",
        "func f(_ body: Body) { _ = body.near.sorted { $1.phase == .lost } }",
    ] {
        assert_eq!(found(&format!("import Bodies\n{code}")), ["Phases"], "{code}");
    }
}

#[test]
fn the_key_of_a_dictionary_type_needs_its_module() {
    assert_eq!(found("let all: [Phase: Int] = [:]"), ["Phases"]);
}

/// The modules `code` misses, beside `count` files that hold `other`.
fn found_beside(count: usize, other: &'static str, code: &'static str) -> Vec<String> {
    let mut files = vec![read("src/Sources/Game/Probe.swift", "Game", code)];
    files.extend((0..count).map(|_| read("src/Sources/Game/Other.swift", "Game", other)));
    // Most files import nothing, so a shared import is no accident.
    files.extend((0..count * 3).map(|_| read("src/Sources/Game/Plain.swift", "Game", "")));
    files.push(read("src/Sources/Bodies/Body.swift", "Bodies", BODY));
    let files: &'static [SwiftFile<'static>] = files.leak();
    let rest: Vec<_> = files.iter().skip(1).collect();
    let index = Index::new(files, &rest, &[&files[0]]);
    let items = missing(&index, &files[0], None);
    items.iter().flat_map(|item| item.modules.iter().map(ToString::to_string)).collect()
}

#[test]
fn the_tree_teaches_which_system_module_a_name_needs() {
    let other = "import Foundation\nlet data = Data()";
    assert_eq!(found_beside(20, other, "func f(_ data: Data) {}"), ["Foundation"]);
    assert_eq!(found_beside(3, other, "func f(_ data: Data) {}"), Vec::<String>::new());
    assert_eq!(
        found_beside(20, "let data = Data()", "func f(_ data: Data) {}"),
        Vec::<String>::new()
    );
    assert_eq!(
        found_beside(20, other, "import AppKit\nfunc f(_ data: Data) {}"),
        Vec::<String>::new()
    );
}

#[test]
fn a_member_of_an_unknown_type_needs_other_files_to_vouch_for_it() {
    let other = "import Bodies\nfunc f() { _ = make().near }";
    let code = "func f() { _ = make().near }";
    assert_eq!(found_beside(3, other, code), ["Bodies"]);
    assert_eq!(found_beside(3, code, code), Vec::<String>::new());
}

/// Checks two files of module `Game` and one of module `Base`, with every rule but the imports.
/// `Base` is changed too, so a mistake in it counts.
fn problems(code: &'static str, other: &'static str, base: &'static str) -> Vec<String> {
    let files = vec![
        read("src/Sources/Game/Probe.swift", "Game", code),
        read("src/Sources/Game/Other.swift", "Game", other),
        read("src/Sources/Base/Base.swift", "Base", base),
    ];
    let mut changes = Changes::default();
    changes.files.extend(files.iter().map(|file| file.path));
    let tree = Tree::new(files.leak(), changes);
    let rules = RULES.iter().filter(|rule| !rule.name.ends_with("import"));
    rules.flat_map(|rule| (rule.check)(&tree)).map(|finding| finding.text).collect()
}

const DOOR: &str = "public struct Door {
    public private(set) var isOpen = false
    public var near: [Door]?
    var lock = 1
    private var key = 2
    public func opened() -> Self { self }
}
public enum Lock: Equatable { case shut, open(Int) }
";

#[test]
fn a_member_that_no_type_declares_is_reported() {
    for (code, text) in [
        ("import Base\nfunc f(_ door: Door) { door.isOpn }", "Door has no member 'isOpn'"),
        ("import Base\nfunc f() -> Lock { .shot }", ""),
        ("import Base\nfunc f() -> Lock { return .shot }", "Lock has no member 'shot'"),
        ("import Base\nfunc f(_ d: Door) { d.opened().wide }", "Door has no member 'wide'"),
        ("import Base\nfunc f(_ d: Door) { d.near?.first?.wide }", "Door has no member 'wide'"),
        (
            "import Base\nfunc f(_ d: Door) { d.near?.filter { $0.wide } }",
            "Door has no member 'wide'",
        ),
        ("import Base\nfunc f(_ d: Door) { d.near.map { $0.count } }", ""),
        ("import Base\nfunc f(_ d: Lock) -> Side { return d == .shut ? .left : .right }", ""),
        ("import Base\nfunc f<Door>(_ door: Door) { door.wide }", ""),
        ("import Base\nextension Door: View {}\nfunc f(_ door: Door) { door.wide }", ""),
        ("import Base\nextension Door { var wide: Int { 1 } }\nfunc f(_ d: Door) { d.wide }", ""),
    ] {
        let expected: Vec<&str> = if text.is_empty() { vec![] } else { vec![text] };
        assert_eq!(problems(code, "", DOOR), expected, "{code}");
    }
}

#[test]
fn a_member_that_the_file_may_not_use_is_reported() {
    for (code, text) in [
        ("import Base\nfunc f(_ door: Door) { door.lock }", "Door.lock is internal to its module"),
        ("@testable import Base\nfunc f(_ door: Door) { door.lock }", ""),
        ("@testable import Base\nfunc f(_ door: Door) { door.key }", "Door.key is private"),
        ("import Base\nfunc f() { Door() }", "Door.init is internal to its module"),
        (
            "import Base\nfunc f(_ d: Door) { var d = d; d.isOpen = true }",
            "Door.isOpen can only be read here, by its 'private(set)'",
        ),
        ("import Base\nfunc f(_ door: Door) -> Bool { door.isOpen == true }", ""),
    ] {
        let expected: Vec<&str> = if text.is_empty() { vec![] } else { vec![text] };
        assert_eq!(problems(code, "", DOOR), expected, "{code}");
    }
}

#[test]
fn a_type_without_a_requirement_is_reported() {
    let port = "protocol Port { var size: Int { get }\n func open(at: Int) }\n";
    for (code, texts) in [
        ("struct A: Port { let size = 1\n func open(at: Int) {} }", vec![]),
        ("struct A: Port { func open(at: Int) {} }", vec!["A lacks 'size' of Port"]),
        (
            "struct A: Port { let size = 1\n func open(by: Int) {} }",
            vec!["A lacks 'open(at:)' of Port"],
        ),
        (
            "struct A {}\nextension A: Port { var size: Int { 1 } }",
            vec!["A lacks 'open(at:)' of Port"],
        ),
        ("struct A: Port, Codable { func open(at: Int) {} }", vec!["A lacks 'size' of Port"]),
        ("struct A: Port, View { func open(at: Int) {} }", vec![]),
        ("struct A<P: Port> { let port: P }", vec![]),
    ] {
        assert_eq!(problems(code, port, ""), texts, "{code}");
    }
    let given = "protocol Port { func open() }\nextension Port { func open() {} }";
    assert_eq!(problems("struct A: Port {}", given, ""), Vec::<String>::new());
}

#[test]
fn a_value_that_is_not_equatable_is_reported() {
    let text = "A cannot be Equatable: 'b' holds B, which is not";
    for (code, texts) in [
        ("struct A: Equatable { let b: B }", vec![text]),
        ("struct A: Equatable { let b: [B]? }", vec![text]),
        ("enum A: Equatable { case b(B) }", vec![text]),
        ("struct A: Equatable { var b: B { B() } }", vec![]),
        ("struct A: Equatable { let b: B\n static func == (l: A, r: A) -> Bool { true } }", vec![]),
        ("struct A: Equatable { let b: B }\nextension B: Equatable {}", vec![]),
    ] {
        assert_eq!(problems(code, "struct B {}", ""), texts, "{code}");
    }
}

#[test]
fn a_public_declaration_with_a_hidden_type_is_reported() {
    let text = "public code uses B, which is not public";
    for (code, texts) in [
        ("public func f(_ b: B) {}", vec![text]),
        ("public struct A { public var b: B? }", vec![text]),
        ("struct A { public var b: B? }", vec![]),
        ("public struct A { var b: B? }", vec![]),
        ("public struct A: P { let a = 1 }", vec![]),
    ] {
        assert_eq!(problems(code, "struct B {}\nprotocol P {}", ""), texts, "{code}");
    }
}

#[test]
fn a_diff_names_the_files_and_what_they_declare_no_more() {
    let changes = git::read(
        "diff --git a/src/A.swift b/src/A.swift
--- a/src/A.swift
+++ b/src/A.swift
@@ -3,3 +3,2 @@ struct A {
-    public var gone = 1
-    public func narrowed() {}
-    let kept = 2
+    func narrowed() {}
+    let kept = 3
diff --git a/src/B.swift b/src/B.swift
--- a/src/B.swift
+++ /dev/null
@@ -1 +0,0 @@
-struct Old {}
",
    );
    let mut removed: Vec<&str> = changes.removed.into_iter().collect();
    removed.sort_unstable();
    assert_eq!(removed, ["Old", "gone", "narrowed"]);
    assert_eq!(changes.files.into_iter().collect::<Vec<_>>(), ["src/A.swift"]);
}

fn parse(line: &str) -> Result<Command, String> {
    let words: Vec<String> = line.split_whitespace().map(ToOwned::to_owned).collect();
    cli::parse(&words)
}

#[test]
fn the_command_line_reads_commands_and_options() {
    let check = |scope| Ok(Command::Check(Check { scope, ..Check::default() }));
    assert_eq!(parse(""), Ok(Command::Check(Check::default())));
    assert_eq!(parse("check"), parse(""));
    assert_eq!(parse("--all"), check(Scope::All));
    assert_eq!(parse("check --base HEAD"), check(Scope::Since("HEAD".into())));
    assert_eq!(parse("check --base=HEAD"), parse("check --base HEAD"));
    assert_eq!(parse("check a.swift"), check(Scope::Files(vec!["a.swift".into()])));
    let strict = Check { rules: vec!["member".into()], strict: true, ..Check::default() };
    assert_eq!(parse("check -r member --strict"), Ok(Command::Check(strict)));
    assert_eq!(parse("rules member"), Ok(Command::Rules(Some("member".into()))));
    assert_eq!(parse("--version"), Ok(Command::Version));
}

#[test]
fn every_command_has_a_help_page() {
    assert_eq!(parse("--help"), Ok(Command::Help(None)));
    for (name, topic) in [
        ("check", Topic::Check),
        ("rules", Topic::Rules),
        ("replay", Topic::Replay),
        ("help", Topic::Help),
    ] {
        for line in [format!("help {name}"), format!("{name} --help")] {
            assert_eq!(parse(&line), Ok(Command::Help(Some(topic))), "{line}");
        }
        assert!(cli::help(None).contains(&format!("\n  {name} ")), "{name}");
        assert!(cli::help(Some(topic)).contains(&format!("opensky-lint {name}")), "{name}");
    }
}

#[test]
fn a_wrong_command_line_says_what_is_wrong() {
    for (line, text) in [
        ("chek", "there is no command 'chek'"),
        ("check --al", "unknown option '--al'"),
        ("check --base", "--base needs a value"),
        ("check --all --stdin", "give only one of"),
        ("check --rule imports", "there is no rule 'imports'"),
        ("rules --all", "unknown option '--all'"),
        ("replay", "replay needs a LIST"),
        ("replay a b", "unexpected argument 'b'"),
    ] {
        let error = parse(line).expect_err(line);
        assert!(error.contains(text), "{line}: {error}");
    }
}
