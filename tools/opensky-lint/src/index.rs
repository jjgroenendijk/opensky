//! What the whole tree declares, for every rule that needs more than one file.

use crate::file::{Access, Parameter, SwiftFile};
use crate::hash::{HashMap, HashSet};
use crate::resolve::agreed;
use crate::types::Type;

#[derive(Clone)]
pub struct Place<'a> {
    pub is_type: bool,
    pub module: &'a str,
    pub access: Access,
    pub owner: Option<&'a str>,
    pub result: &'a Option<Type<'a>>,
    pub parameters: &'a [Parameter<'a>],
}

/// What a file sees: its own module and its imports.
pub struct View<'a> {
    pub module: &'a str,
    pub imports: HashSet<&'a str>,
}

/// Every declaration of the tree by name, and the modules each module can reach.
pub struct Index<'a> {
    /// The members of each type, by the type's name.
    owned: HashMap<&'a str, HashMap<&'a str, Vec<Place<'a>>>>,
    parents: HashMap<&'a str, Vec<&'a str>>,
    associated: HashMap<&'a str, &'a Type<'a>>,
    pub aliases: HashMap<&'a str, Vec<&'a str>>,
    pub types: HashMap<&'a str, Vec<Place<'a>>>,
    pub reach: HashMap<&'a str, HashSet<&'a str>>,
    pub testable: HashSet<(&'a str, &'a str)>,
    direct: HashSet<(&'a str, &'a str)>,
    /// The modules that declare each name.
    pub homes: HashMap<&'a str, HashSet<&'a str>>,
    pub declaring: HashSet<&'a str>,
    /// Each module with the types it declares, private ones too.
    pub own_types: HashSet<(&'a str, &'a str)>,
}

impl<'a> Index<'a> {
    pub fn new(files: &'a [SwiftFile<'a>]) -> Self {
        let mut index = Index {
            owned: HashMap::default(),
            parents: HashMap::default(),
            associated: HashMap::default(),
            aliases: HashMap::default(),
            types: HashMap::default(),
            reach: HashMap::default(),
            testable: HashSet::default(),
            direct: HashSet::default(),
            homes: HashMap::default(),
            declaring: HashSet::default(),
            own_types: HashSet::default(),
        };
        let mut imports: HashMap<&str, HashSet<&str>> = HashMap::default();
        for file in files {
            for import in &file.imports {
                imports.entry(file.module).or_default().insert(import.module);
                index.direct.insert((file.module, import.module));
                if import.testable {
                    index.testable.insert((file.module, import.module));
                }
            }
            for item in &file.declarations {
                index.declaring.insert(file.module);
                index.homes.entry(item.name).or_default().insert(file.module);
                let place = Place {
                    is_type: item.is_type,
                    module: file.module,
                    access: item.access,
                    owner: item.owner,
                    result: &item.result,
                    parameters: &item.parameters,
                };
                if let Some(owner) = place.owner {
                    let names = index.owned.entry(owner).or_default();
                    names.entry(item.name).or_default().push(place.clone());
                }
                if item.is_type {
                    index.own_types.insert((file.module, item.name));
                }
                if item.access == Access::Hidden {
                    continue;
                }
                if item.is_type {
                    index.types.entry(item.name).or_default().push(place);
                }
            }
            index.associated.extend(file.associated.iter().map(|(name, port)| (*name, port)));
            for (name, targets) in &file.aliases {
                index.aliases.entry(name).or_default().extend(targets.iter().copied());
            }
            for (name, parents) in &file.parents {
                index.parents.entry(name).or_default().extend(parents.iter().copied());
            }
        }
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
            index.reach.insert(module, seen);
        }
        index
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
            places.iter().all(|p| p.module != module && !view.imports.contains(p.module))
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
                |place: &&Place<'_>| place.module == module || place.access > Access::Hidden;
            if let Some(places) =
                self.places(next, name).filter(|places| places.iter().any(|p| usable(&p)))
            {
                let declared_on = places[0].owner?;
                let own: Vec<_> = places.iter().filter(|place| place.module == module).collect();
                let result = if own.is_empty() {
                    agreed(places.iter().filter(|p| p.access > Access::Hidden).map(|p| p.result))
                } else {
                    agreed(own.iter().map(|place| place.result))
                };
                return Some((declared_on, result.map(|result| self.nested(declared_on, result))));
            }
            queue.extend(self.parents.get(next).into_iter().flatten().copied());
        }
        None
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
                .flat_map(|place| place.parameters)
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
        agreed(places.map(|place| place.result)).unwrap_or_else(|| self.unaliased(kind))
    }

    /// Follows `typealias Name = Other`.
    pub fn unaliased(&self, kind: Type<'a>) -> Type<'a> {
        let Type::Named(name) = &kind else {
            return kind;
        };
        let places = self.types.get(name);
        places.and_then(|places| agreed(places.iter().map(|place| place.result))).unwrap_or(kind)
    }
}
