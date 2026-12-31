//! The Swift files of a checkout, and what every rule reads of them.

use crate::file::{self, SwiftFile};
use crate::git::Changes;
use crate::hash::HashSet;
use crate::index::{Index, View};
use crate::lexer;
use crate::parallel::{each_in_parallel, parallel, with_buffer};
use crate::resolve::{Resolved, Resolver};
use std::path::{Path, PathBuf};

/// The Swift files below a folder.
fn walk(folder: &Path, paths: &mut Vec<String>) {
    for entry in std::fs::read_dir(folder).into_iter().flatten().flatten() {
        // The listing knows the type, so this asks the disk nothing.
        let is_folder = entry.file_type().is_ok_and(|kind| kind.is_dir());
        let path = entry.path();
        if is_folder {
            walk(&path, paths);
        } else if path.extension().is_some_and(|extension| extension == "swift") {
            paths.push(path.to_string_lossy().into_owned());
        }
    }
}

/// The module of a file is its folder below `src/Sources` or `src/Tests`.
/// The sources live as long as the process, so everything read from them borrows.
pub fn read_tree() -> &'static [SwiftFile<'static>] {
    let roots = ["src/Sources", "src/Tests"].into_iter();
    let folders = roots.flat_map(|root| std::fs::read_dir(root).into_iter().flatten().flatten());
    let folders: Vec<PathBuf> = folders.map(|entry| entry.path()).collect();
    let found = each_in_parallel(&folders, |folder| {
        let mut paths = Vec::new();
        walk(folder, &mut paths);
        paths
    });
    let mut paths: Vec<String> = found.into_iter().flatten().collect();
    paths.sort_unstable();
    let paths: &'static [String] = paths.leak();
    let read = with_buffer(paths, |tokens, path| {
        let source: &'static str = std::fs::read_to_string(path).ok()?.leak();
        Some(file::read(path, path.split('/').nth(2)?, source, tokens))
    });
    read.into_iter().flatten().collect::<Vec<_>>().leak()
}

/// What every rule reads: the files the branch changed, the rest, and the index over both.
pub struct Tree<'a> {
    pub index: Index<'a>,
    pub changed: Vec<&'a SwiftFile<'a>>,
    pub rest: Vec<&'a SwiftFile<'a>>,
    /// What the resolver found in each changed file.
    pub resolved: Vec<Resolved<'a>>,
    /// The names that the branch declares no more, at least not where they were.
    pub removed: HashSet<&'a str>,
}

pub fn resolve_file<'a>(index: &Index<'a>, file: &'a SwiftFile<'a>) -> Resolved<'a> {
    resolve_without(index, file, None)
}

/// Follows the types through a file, as if it did not import `without`.
pub fn resolve_without<'a>(
    index: &Index<'a>,
    file: &'a SwiftFile<'a>,
    without: Option<&str>,
) -> Resolved<'a> {
    let tokens = lexer::tokens(file.source);
    let imports = file.imports.iter().map(|import| import.module);
    let view = View {
        module: file.module,
        imports: imports.filter(|module| Some(*module) != without).collect(),
    };
    Resolver::read(file, &tokens, index, view)
}

impl Tree<'static> {
    /// Indexes the files and follows the types in the changed ones.
    pub fn new(files: &'static [SwiftFile<'static>], branch: Changes) -> Self {
        let (changed, rest): (Vec<_>, Vec<_>) =
            files.iter().partition(|file| branch.files.contains(file.path));
        let index = Index::new(files, &rest, &changed);
        let resolved = parallel(&changed, |file| resolve_file(&index, file));
        Self { index, changed, rest, resolved, removed: branch.removed }
    }
}
