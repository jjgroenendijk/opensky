//! What the whole tree declares, for every rule that needs more than one file.

use crate::file::{Access, Declaration, Parameter, SwiftFile, What};
use crate::hash::{HashMap, HashSet};
use crate::resolve::agreed;
use crate::system::Name;
use crate::types::Type;

/// A declaration and the file it stands in.
#[derive(Clone, Copy)]
pub struct Place<'a> {
    pub file: &'a SwiftFile<'a>,
    pub item: &'a Declaration<'a>,
}

impl<'a> Place<'a> {
    pub const fn module(&self) -> &'a str {
        self.file.module
    }
}

impl<'a> std::ops::Deref for Place<'a> {
    type Target = Declaration<'a>;

    fn deref(&self) -> &Declaration<'a> {
        self.item
    }
}

/// What a file sees: its own module and its imports.
pub struct View<'a> {
    pub module: &'a str,
    pub imports: HashSet<&'a str>,
}

/// Every declaration of the tree by name, and the modules each module can reach.
#[derive(Default)]
pub struct Index<'a> {
    /// The members of each type, by the type's name.
    owned: HashMap<&'a str, HashMap<&'a str, Vec<Place<'a>>>>,
    parents: HashMap<&'a str, Vec<&'a str>>,
    associated: HashMap<&'a str, &'a Type<'a>>,
    protocols: HashSet<&'a str>,
    generics: HashSet<&'a str>,
    /// The protocols that declare each associated type.
    ports: HashMap<&'a str, Vec<&'a str>>,
    /// What the associated types of a name must be.
    constraints: HashMap<&'a str, Vec<&'a str>>,
    pub aliases: HashMap<&'a str, Vec<&'a str>>,
    /// The aliases that have an extension, by each type they stand for.
    pub extended_aliases: HashMap<&'a str, Vec<&'a str>>,
    pub types: HashMap<&'a str, Vec<Place<'a>>>,
    pub reach: HashMap<&'a str, HashSet<&'a str>>,
    pub testable: HashSet<(&'a str, &'a str)>,
    direct: HashSet<(&'a str, &'a str)>,
    /// Every declaration of a name, whatever type it sits in.
    pub named: HashMap<&'a str, Vec<Place<'a>>>,
    /// The modules that declare each name.
    pub homes: HashMap<&'a str, HashSet<&'a str>>,
    pub declaring: HashSet<&'a str>,
    /// Each module with the types it declares, private ones too.
    pub own_types: HashSet<(&'a str, &'a str)>,
    /// The system module that every user of a name imports.
    pub system: HashMap<Name<'a>, &'a str>,
    /// The members that a file of another module uses and imports.
    pub vouched: HashMap<&'a str, u32>,
}

fn declarations<'a>(
    files: &'a [SwiftFile<'a>],
) -> impl Iterator<Item = (&'a SwiftFile<'a>, &'a Declaration<'a>)> {
    files.iter().flat_map(|file| file.declarations.iter().map(move |item| (file, item)))
}

/// The modules that each module can reach through its imports.
fn reach<'a>(imports: &HashMap<&'a str, HashSet<&'a str>>) -> HashMap<&'a str, HashSet<&'a str>> {
    let mut found = HashMap::default();
    for module in imports.keys() {
        let mut seen = HashSet::default();
        let mut queue = vec![*module];
        while let Some(next) = queue.pop() {
            for dependency in imports.get(next).into_iter().flatten() {
                if seen.insert(*dependency) {
                    queue.push(dependency);
                }
            }
        }
        found.insert(*module, seen);
    }
    found
}

impl<'a> Index<'a> {
    pub fn new(
        files: &'a [SwiftFile<'a>],
        sound: &[&'a SwiftFile<'a>],
        asked: &[&'a SwiftFile<'a>],
    ) -> Self {
        // The large tables share nothing, so each gets a thread.
        let (named, homes, owned, mut index) = std::thread::scope(|scope| {
            let named = scope.spawn(|| {
                let mut named: HashMap<&str, Vec<Place<'_>>> = HashMap::default();
                for (file, item) in declarations(files) {
                    named.entry(item.name).or_default().push(Place { file, item });
                }
                named
            });
            let homes = scope.spawn(|| {
                let mut homes: HashMap<&str, HashSet<&str>> = HashMap::default();
                for (file, item) in declarations(files) {
                    homes.entry(item.name).or_default().insert(file.module);
                }
                homes
            });
            let owned = scope.spawn(|| {
                let mut owned: HashMap<&str, HashMap<&str, Vec<Place<'_>>>> = HashMap::default();
                for (file, item) in declarations(files) {
                    if let Some(owner) = item.owner {
                        let members = owned.entry(owner).or_default();
                        members.entry(item.name).or_default().push(Place { file, item });
                    }
                }
                owned
            });
            let small = Self::small_tables(files);
            let done = "a table panicked";
            (named.join().expect(done), homes.join().expect(done), owned.join().expect(done), small)
        });
        (index.named, index.homes, index.owned) = (named, homes, owned);
        index.extend_aliases();
        (index.system, index.vouched) = crate::system::learn(sound, asked, &index);
        index
    }

    /// The tables that need little work.
    fn small_tables(files: &'a [SwiftFile<'a>]) -> Self {
        let mut index = Self::default();
        let mut imports: HashMap<&str, HashSet<&str>> = HashMap::default();
        for file in files {
            for import in &file.imports {
                imports.entry(file.module).or_default().insert(import.module);
                if import.testable {
                    index.testable.insert((file.module, import.module));
                }
            }
            for item in &file.declarations {
                index.declaring.insert(file.module);
                if item.is_type {
                    index.own_types.insert((file.module, item.name));
                }
                if item.access == Access::Hidden {
                    continue;
                }
                if item.is_type {
                    index.types.entry(item.name).or_default().push(Place { file, item });
                }
            }
            index.associated.extend(file.associated.iter().map(|(name, port)| (*name, port)));
            index.protocols.extend(&file.protocols);
            index.generics.extend(&file.generics);
            for (name, port) in &file.associated_in {
                index.ports.entry(name).or_default().push(port);
            }
            for (name, ports) in &file.constraints {
                index.constraints.entry(name).or_default().extend(ports.iter().copied());
            }
            for (name, targets) in &file.aliases {
                index.aliases.entry(name).or_default().extend(targets.iter().copied());
            }
            for (name, parents) in &file.parents {
                index.parents.entry(name).or_default().extend(parents.iter().copied());
            }
        }
        index.reach = reach(&imports);
        index.direct = imports
            .iter()
            .flat_map(|(module, on)| on.iter().map(|other| (*module, *other)))
            .collect();
        index
    }

    /// Notes the aliases that have members of their own, from an `extension Alias`.
    fn extend_aliases(&mut self) {
        for (alias, places) in &self.types {
            let is_alias = places.iter().all(|place| place.what == What::Alias);
            if is_alias && self.owned.contains_key(alias) {
                for place in places {
                    if let Some(Type::Named(target)) = &place.item.result {
                        self.extended_aliases.entry(target).or_default().push(alias);
                    }
                }
            }
        }
    }

    /// Whether a bare type name in the file can mean the associated type of a protocol.
    pub fn is_associated(&self, file: &SwiftFile<'a>, name: &str) -> bool {
        let Some(ports) = self.ports.get(name) else {
            return false;
        };
        let scopes = file.scopes.iter().copied();
        let mut queue: Vec<&str> = scopes.filter(|scope| self.protocols.contains(scope)).collect();
        let mut seen: HashSet<&str> = HashSet::default();
        while let Some(next) = queue.pop() {
            if ports.contains(&next) {
                return true;
            }
            if seen.insert(next) {
                queue.extend(self.parents.get(next).into_iter().flatten().copied());
            }
        }
        false
    }

    /// Whether the name can stand for a type that each user picks.
    pub fn is_generic(&self, name: &str) -> bool {
        self.generics.contains(name)
    }

    /// Whether the name is also the associated type of a protocol.
    pub fn is_port_name(&self, name: &str) -> bool {
        self.ports.contains_key(name) || self.generics.contains(name)
    }

    /// The types that the associated types of this name must adopt.
    pub fn constraints_of(&self, name: &str) -> impl Iterator<Item = &'a str> {
        self.constraints.get(name).into_iter().flatten().copied()
    }

    /// The types that name a parent.
    pub fn children(&self) -> impl Iterator<Item = &'a str> {
        self.parents.keys().copied()
    }

    pub fn parents_of(&self, name: &str) -> impl Iterator<Item = &'a str> {
        self.parents.get(name).into_iter().flatten().copied()
    }

    pub fn members(&self, owner: &str) -> impl Iterator<Item = (&&'a str, &Vec<Place<'a>>)> {
        self.owned.get(owner).into_iter().flatten()
    }

    pub fn is_testable(&self, module: &str, of: &str) -> bool {
        self.testable.contains(&(module, of))
    }

    pub fn is_dependency(&self, module: &str, on: &str) -> bool {
        self.direct.contains(&(module, on))
    }

    pub fn places(&self, owner: &str, name: &str) -> Option<&Vec<Place<'a>>> {
        self.owned.get(owner)?.get(name)
    }

    /// The type that declares a member, by the type itself or one it inherits from, and the
    /// type of the member when every declaration agrees.
    pub fn member(
        &self,
        owner: &str,
        name: &str,
        view: &View<'_>,
    ) -> Option<(&'a str, Option<Type<'a>>)> {
        let module = view.module;
        // `associatedtype CellScene: CellScenePort` shares its name with the type behind the
        // port. A file that does not import that type means the port.
        let hides = |places: &Vec<Place<'_>>| {
            places.iter().all(|p| p.module() != module && !view.imports.contains(p.module()))
        };
        let port = self.associated.get(owner).filter(|_| self.types.get(owner).is_none_or(hides));
        let first = match port {
            Some(Type::Named(port)) => port,
            _ => owner,
        };
        let mut queue: Vec<&str> = vec![first];
        let mut seen: HashSet<&str> = HashSet::default();
        while let Some(next) = queue.pop() {
            if !seen.insert(next) || seen.len() > 12 {
                continue;
            }
            let usable =
                |place: &&Place<'_>| place.module() == module || place.access > Access::Hidden;
            if let Some(places) =
                self.places(next, name).filter(|places| places.iter().any(|p| usable(&p)))
            {
                let declared_on = places[0].owner?;
                let own: Vec<_> = places.iter().filter(|place| place.module() == module).collect();
                let result = if own.is_empty() {
                    agreed(
                        places.iter().filter(|p| p.access > Access::Hidden).map(|p| &p.item.result),
                    )
                } else {
                    agreed(own.iter().map(|place| &place.item.result))
                };
                let result = result.map(|result| {
                    // `Self` is the type that was asked, not the protocol that declares it.
                    let meant = self.name(owner).map(|own| result.clone().meaning(own));
                    self.nested(declared_on, meant.unwrap_or(result))
                });
                return Some((declared_on, result));
            }
            queue.extend(self.parents.get(next).into_iter().flatten().copied());
        }
        None
    }

    /// The name as the index holds it, which lives longer than the question.
    fn name(&self, name: &str) -> Option<&'a str> {
        self.named.get_key_value(name).map(|(name, _)| *name)
    }

    /// The values a case holds, in order, when only one case has the name.
    pub fn payload(&self, owner: &str, name: &str) -> &'a [Parameter<'a>] {
        match self.places(owner, name).map(Vec::as_slice) {
            Some([place]) => &place.item.parameters,
            _ => &[],
        }
    }

    /// The type of a parameter; a struct without an `init` takes its properties.
    pub fn parameter(
        &self,
        owner: &str,
        name: &str,
        label: &str,
        view: &View<'_>,
    ) -> Option<Type<'a>> {
        let (declared_on, _) = match self.member(owner, name, view) {
            Some(found) => found,
            None if name == "init" => return self.member(owner, label, view)?.1,
            None => return None,
        };
        let places = self.places(declared_on, name)?;
        agreed(
            places
                .iter()
                .flat_map(|place| &place.item.parameters)
                .filter(|p| p.label == label)
                .map(|p| &p.kind),
        )
    }

    /// A type nested in the owner of a member wins over one of the same name outside.
    fn nested(&self, owner: &str, kind: Type<'a>) -> Type<'a> {
        let Type::Named(name) = &kind else {
            return kind;
        };
        let places = self.places(owner, name).into_iter().flatten().filter(|place| place.is_type);
        agreed(places.map(|place| &place.item.result)).unwrap_or_else(|| self.unaliased(kind))
    }

    /// Follows `typealias Name = Other`.
    pub fn unaliased(&self, kind: Type<'a>) -> Type<'a> {
        let Type::Named(name) = &kind else {
            return kind;
        };
        let places = self.types.get(name);
        places
            .and_then(|places| agreed(places.iter().map(|place| &place.item.result)))
            .unwrap_or(kind)
    }
}
