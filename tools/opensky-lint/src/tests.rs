//! Small trees with one planted mistake each.

use crate::file::{self, SwiftFile};
use crate::index::Index;
use crate::rules::missing_import::{missing, statement};
use crate::rules::public_import::mismatches;

const BODY: &str = "public struct Body {\n    public var phase: Phase = .idle\n    public var near: [Body] = []\n}\n";
const PHASE: &str = "public enum Phase { case idle, lost }\n";
const PORTS: &str = "import Bodies\nimport Phases\n";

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
        file::read("src/Sources/Game/Probe.swift", "Game", code),
        file::read("src/Sources/Game/Ports.swift", "Game", PORTS),
        file::read("src/Sources/Bodies/Body.swift", "Bodies", body),
        file::read("src/Sources/Phases/Phase.swift", "Phases", PHASE),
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
    let mut files = vec![file::read("src/Sources/Game/Probe.swift", "Game", code)];
    files.extend((0..count).map(|_| file::read("src/Sources/Game/Other.swift", "Game", other)));
    // Most files import nothing, so a shared import is no accident.
    files.extend((0..count * 3).map(|_| file::read("src/Sources/Game/Plain.swift", "Game", "")));
    files.push(file::read("src/Sources/Bodies/Body.swift", "Bodies", BODY));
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
