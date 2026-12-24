public import OpenSkyConditions
public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the world adapters use of `CellScene`.
public protocol CellScenePort {
    associatedtype CellLoadSummary: CellLoadSummaryPort
    /// The `FULL` names of the cell and of its world.
    var cellName: LString? { get }
    var worldspaceName: LString? { get }
    /// An exterior cell's name by the map names of its regions, else by its own name.
    var placeName: String? { get }
    var doors: [PlacedDoor] { get }
    var localMapHidePlanes: [LocalMapHidePlane] { get }
    var encounterZone: FormID? { get }
    var interactions: [FormID: PlacedInteraction] { get }
    var forbidsWaiting: Bool { get }
    var forbidsFastTravel: Bool { get }
    var isInterior: Bool { get }
    var location: CellSceneLocation? { get }
    var locationKey: CellLocationKey { get }
    var locationLink: FormID? { get }
    var owner: RecordOwnership? { get }
    var ownerPluginName: String? { get }
    var referenceCell: ReferenceCell? { get }
    var references: RuntimeReferenceIndex { get }
    var stateSequence: UInt64 { get }
    var summary: CellLoadSummary { get }
    var trespass: CellTrespassFlags { get set }
}
