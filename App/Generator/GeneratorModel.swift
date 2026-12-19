import Observation
import SwiftUI
import TubeKit

/// State and actions for the maze generator.
@MainActor
@Observable
final class GeneratorModel {
    static let radiusRange = 1...6
    /// How many columns of tiles wide the bounds may be.
    static let boundsColumnRange = 3...12
    /// Rings of cells kept ready under the bounds. Enough for the tallest
    /// bounds at their widest.
    private static let boundsRadiusLimit = 16

    private(set) var maze: Maze {
        didSet {
            guard maze != oldValue else { return }
            // Worked out once per change, not on every redraw, so zooming
            // and panning stay smooth.
            paths = maze.paths
            weave = maze.weave()
            // Any other change leaves nothing sensible to go back to.
            beforeLoopDeletes = []
            scheduleAutosave()
        }
    }
    /// Every path through the maze, kept up to date with it.
    private(set) var paths: MazePaths
    /// Over and under for every crossing, kept up to date with the maze.
    private(set) var weave: Weave
    /// The maze as it was before each loop deleted since anything else
    /// changed, the latest last.
    private var beforeLoopDeletes: [Maze] = []
    /// How far the canvas is zoomed in and where it has been dragged to.
    var viewport = Viewport()
    var symmetry: Symmetry = .none {
        didSet { if symmetry != oldValue { scheduleAutosave() } }
    }
    /// Whether the generator may make up tiles the library does not have.
    var allowsGeneratedTiles: Bool {
        didSet { remember(allowsGeneratedTiles, for: Self.makesUpTilesKey) }
    }
    /// Whether a cell is first offered the tiles already in the maze, so a
    /// few tiles come round again and again.
    var prefersReuse: Bool {
        didSet { remember(prefersReuse, for: Self.reusesTilesKey) }
    }
    /// What a symmetric maze keeps the same in a cell that maps onto
    /// itself: its pipes, or only its ports.
    var symmetryMatch: SymmetryMatch {
        didSet {
            if !SampleData.isRequested { UserDefaults.standard.set(symmetryMatch.rawValue, forKey: Self.symmetryMatchKey) }
        }
    }
    /// How readily made-up tiles send out new pipes, 0 to 1.
    var growth = 0.5
    /// Colours each path so separate loops can be told apart.
    var showsPaths = true {
        // Locking or deleting a loop means picking it out by its colour.
        didSet { if !showsPaths, tool.picksLoops { tool = .place } }
    }
    /// What a tap on the maze does.
    var tool: Tool = .place {
        didSet {
            guard tool != oldValue else { return }
            selected = nil
            message = nil
            if tool.picksLoops { showsPaths = true }
            // Picking up the tool for the bounds puts some there to move.
            if tool == .bounds, !hasBounds { setBounds(true) }
        }
    }
    /// Pipe ends on loops that merging must leave alone.
    private(set) var kept: Set<PortRef> = [] {
        didSet { if kept != oldValue { scheduleAutosave() } }
    }
    /// The saved maze this one was opened from or last saved to, if any.
    private(set) var documentID: UUID?
    private(set) var selected: HexCoord?
    private(set) var activity: Activity?
    private(set) var message: String?

    enum Activity {
        case growing, merging
    }

    /// One thing at a time: a tap on the maze does what the tool in use says.
    enum Tool: CaseIterable {
        /// Fills an empty cell, or swaps a tile for another that fits.
        case place
        /// Removes a tile.
        case delete
        /// Makes a cell a goal, or opens an entrance or exit on the outline.
        case endpoint
        /// Keeps a loop out of merging, or releases it.
        case lock
        /// Takes a whole loop out, leaving the other pipes of its tiles.
        case deleteLoop
        /// Opens the editor to draw a tile for a cell.
        case design
        /// Moves the bounds the maze is kept inside.
        case bounds

        var picksLoops: Bool { self == .lock || self == .deleteLoop }
    }

    var isRunning: Bool { activity != nil }

    /// Hands a cell over to the editor, to have a tile drawn for it.
    var onDesign: ((GapBrief) -> Void)?

    private let library: LibraryModel
    private let archive: MazeArchive
    private var warnsOfPortCount = false
    private var runner: Task<Void, Never>?
    private var autosave: Task<Void, Never>?
    private var random = SystemRandomNumberGenerator()

    init(library: LibraryModel, archive: MazeArchive) {
        self.library = library
        self.archive = archive
        // As they were last left. Sample data starts from the defaults.
        let saved = SampleData.isRequested ? nil : UserDefaults.standard
        allowsGeneratedTiles = saved?.object(forKey: Self.makesUpTilesKey) as? Bool ?? false
        prefersReuse = saved?.object(forKey: Self.reusesTilesKey) as? Bool ?? true
        symmetryMatch = saved?.string(forKey: Self.symmetryMatchKey).flatMap(SymmetryMatch.init) ?? .paths
        let start: Maze
        if let working = archive.loadWorkingCopy() {
            // Pick up where the last session left off.
            start = working.maze
            symmetry = working.symmetry
            kept = working.kept
            // Taken on trust until the saved mazes have loaded.
            documentID = working.documentID
        } else {
            start = Maze(
                portsPerEdge: library.current.portsPerEdge, radius: 3, gauge: library.current.gauge,
                tiling: Self.tiling(for: library.current)
            )
        }
        maze = start
        paths = start.paths
        weave = start.weave()
    }

    private static let makesUpTilesKey = "generatorMakesUpTiles"
    private static let reusesTilesKey = "generatorReusesTiles"
    private static let symmetryMatchKey = "generatorSymmetryMatch"

    private func remember(_ value: Bool, for key: String) {
        if !SampleData.isRequested { UserDefaults.standard.set(value, forKey: key) }
    }

    // MARK: Saving

    /// Called once the saved mazes have loaded: lets go of the one this maze
    /// came from if it is no longer there.
    func archiveLoaded() {
        guard archive.isReady, documentID != nil, archive.maze(id: documentID) == nil else { return }
        documentID = nil
    }

    /// Whether the maze differs from its saved version, or has never been
    /// saved at all.
    var hasUnsavedChanges: Bool {
        guard let saved = archive.maze(id: documentID) else { return true }
        return saved.maze != maze || saved.symmetry != symmetry || saved.kept != kept
    }

    /// Saves over the maze this one came from, or as a new maze if it has
    /// never been saved.
    func save() {
        guard !maze.cells.isEmpty else { return }
        var saved = archive.maze(id: documentID) ?? SavedMaze(name: archive.unusedName(), maze: maze)
        saved.maze = maze
        saved.symmetry = symmetry
        saved.kept = kept
        saved.modified = Date()
        if saved.libraryName == nil { saved.libraryName = activeLibrary?.name }
        store(saved)
    }

    /// Saves a separate copy and carries on working on the copy.
    func saveAsNew() {
        guard !maze.cells.isEmpty else { return }
        store(SavedMaze(
            name: archive.unusedName(), maze: maze, symmetry: symmetry, kept: kept,
            libraryName: activeLibrary?.name
        ))
    }

    private func store(_ saved: SavedMaze) {
        do {
            try archive.save(saved)
            documentID = saved.id
            message = "Saved as \u{201C}\(saved.name)\u{201D}."
            writeWorkingCopy()
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }

    func open(_ saved: SavedMaze) {
        stop()
        maze = saved.maze
        symmetry = saved.symmetry
        kept = saved.kept
        documentID = saved.id
        selected = nil
        message = nil
        viewport = Viewport()
        writeWorkingCopy()
    }

    /// Clears the generator and detaches it from any saved maze.
    func startNewMaze() {
        documentID = nil
        clear()
        writeWorkingCopy()
    }

    func delete(_ saved: SavedMaze) {
        try? archive.delete(id: saved.id)
        if documentID == saved.id {
            documentID = nil
            writeWorkingCopy()
        }
    }

    /// Writes the working copy shortly after the last change, so a burst of
    /// changes (a maze growing step by step) costs one write.
    private func scheduleAutosave() {
        autosave?.cancel()
        autosave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.writeWorkingCopy()
        }
    }

    /// Writes the working copy now. Called when the app is about to leave
    /// the foreground, as well as after changes settle.
    func writeWorkingCopy() {
        autosave?.cancel()
        archive.saveWorkingCopy(WorkingCopy(maze: maze, symmetry: symmetry, kept: kept, documentID: documentID))
    }

    // MARK: Derived state

    var portsPerEdge: Int { maze.portsPerEdge }
    var radius: Int { maze.radius }
    var openCells: [HexCoord] { maze.openCells }
    /// The kind of tile the maze takes, as in "hexagon tiles with 6 ports
    /// per edge".
    var mazeDescription: String {
        let shapes = maze.tiling.shapes
        let tiles = shapes.count == 1 ? shapes[0].tilesTitle : maze.tiling.shapesTitle.lowercased()
        return "\(tiles) with \(portsPerEdge) ports per edge"
    }

    /// The tiling a maze grown from a library is laid on: the first one the
    /// library has every shape for.
    static func tiling(for library: TileLibrary) -> Tiling {
        library.tilings.first ?? Tiling(shape: library.shapes[0])
    }

    static func describe(_ library: TileLibrary) -> String {
        "\(library.tilesTitle) with \(library.portsPerEdge) ports per edge"
    }

    /// Whether a library's tiles could go in this maze: the same shape of
    /// tile and the same number of ports.
    private func suits(_ library: TileLibrary) -> Bool {
        library.portsPerEdge == portsPerEdge && library.tilings.contains(maze.tiling)
    }

    /// The library the generator draws from: the current one, provided its
    /// tiles suit the maze.
    var activeLibrary: TileLibrary? {
        suits(library.current) ? library.current : nil
    }

    var currentLibrary: TileLibrary { library.current }
    var libraries: [TileLibrary] { library.libraries }
    var libraryTileCount: Int { activeLibrary?.tiles.count ?? 0 }
    /// How many different tiles the maze is made of, counting a tile turned
    /// or flipped as the same tile.
    var differentTileCount: Int {
        BuildSheet(maze: maze, flippedIsSame: true).entries.count
    }

    var generatedTileCount: Int { maze.cells.values.filter(\.isGenerated).count }

    /// The maze as a drawing to share. Path colours are included while they
    /// are shown on screen; otherwise the tubes are plain white.
    var drawing: MazeDrawing {
        let saved = archive.maze(id: documentID)
        return MazeDrawing(maze: maze, options: MazeDrawing.options(
            for: maze, kept: kept, colours: showsPaths, name: saved?.name, libraryName: saved?.libraryName
        ))
    }

    /// Indexes of the paths that are being kept as they are.
    func keptPaths(in paths: MazePaths) -> Set<Int> {
        Set(kept.compactMap { paths.index(of: $0) })
    }

    var summary: String {
        if maze.cells.isEmpty { return "Empty. Tap a cell, or press Grow." }
        let open = openCells.count
        guard open == 0 else { return "\(maze.cells.count) of \(maze.cellCount) cells · \(open) open" }
        let count = paths.paths.count
        let isOpen = maze.endCount > 0
        let what = count == 1 ? "one path" : "\(count) \(isOpen ? "paths" : "loops")"
        return "Sealed · \(maze.cells.count) tiles · " + what
    }

    /// How tiles are made up: in the library's kinds when it applies to
    /// this maze, so they match its hand-made tiles.
    private var synthesis: MazeGenerator.Synthesis {
        if let activeLibrary {
            return .init(growth: growth, following: activeLibrary)
        }
        return .init(growth: growth)
    }

    private var generator: MazeGenerator {
        MazeGenerator(
            tiles: activeLibrary?.tiles ?? [],
            synthesis: allowsGeneratedTiles ? synthesis : nil,
            prefersReuse: prefersReuse,
            matching: symmetryMatch
        )
    }

    // MARK: Setup

    // MARK: Bounds

    /// The proportions the bounds can take, short side to long side.
    enum BoundsAspect: String, CaseIterable, Identifiable {
        case square, fourByFive, threeByFour, card, paper, twoByThree, nineBySixteen

        var id: String { rawValue }

        var ratio: Double {
            switch self {
            case .square: 1
            case .fourByFive: 4.0 / 5
            case .threeByFour: 3.0 / 4
            case .card: 2.5 / 3.5
            case .paper: 1 / (2.0).squareRoot()
            case .twoByThree: 2.0 / 3
            case .nineBySixteen: 9.0 / 16
            }
        }

        var title: String {
            switch self {
            case .square: "Square"
            case .fourByFive: "4 : 5"
            case .threeByFour: "3 : 4"
            case .card: "2.5 : 3.5"
            case .paper: "A4, A3\u{2026}"
            case .twoByThree: "2 : 3"
            case .nineBySixteen: "9 : 16"
            }
        }
    }

    var hasBounds: Bool { maze.mask != nil }
    private var boundsShape: Mask.Shape? { maze.mask?.shapes.first }

    /// How many columns of tiles fit across the bounds.
    var boundsColumns: Int {
        guard let shape = boundsShape else { return 0 }
        return maze.tiling.columns(inWidth: shape.width)
    }

    var boundsAspect: BoundsAspect {
        guard let shape = boundsShape else { return .threeByFour }
        let ratio = min(shape.width, shape.height) / max(shape.width, shape.height)
        return BoundsAspect.allCases.min { abs($0.ratio - ratio) < abs($1.ratio - ratio) } ?? .threeByFour
    }

    var boundsAreUpright: Bool {
        guard let shape = boundsShape else { return true }
        return shape.height >= shape.width
    }

    /// Puts the maze inside a rectangle, or lets it have its hexagon back.
    /// Tiles that keep to the new shape stay where they are.
    func setBounds(_ on: Bool) {
        guard on != hasBounds else { return }
        if on {
            addBounds(.threeByFour)
        } else {
            reshape(mask: nil, radius: min(radius, Self.radiusRange.upperBound))
            if tool == .bounds { tool = .place }
        }
    }

    private func addBounds(_ aspect: BoundsAspect) {
        // About as wide as the hexagon the maze has now.
        let columns = min(max(2 * radius + 1, Self.boundsColumnRange.lowerBound), Self.boundsColumnRange.upperBound)
        applyBounds(columns: columns, aspect: aspect, upright: true, center: .zero)
    }

    func setBoundsColumns(_ columns: Int) {
        guard hasBounds, Self.boundsColumnRange.contains(columns), columns != boundsColumns else { return }
        applyBounds(columns: columns, aspect: boundsAspect, upright: boundsAreUpright, center: boundsShape?.center ?? .zero)
    }

    /// The proportions of the bounds, or nil for none: the maze has its
    /// whole hexagon.
    var proportions: BoundsAspect? { hasBounds ? boundsAspect : nil }

    /// Puts the maze inside bounds of the given proportions, changes the
    /// bounds it has, or with nil takes them away.
    func setProportions(_ aspect: BoundsAspect?) {
        guard let aspect else { return setBounds(false) }
        guard hasBounds else { return addBounds(aspect) }
        setBoundsAspect(aspect)
    }

    private func setBoundsAspect(_ aspect: BoundsAspect) {
        guard hasBounds, aspect != boundsAspect else { return }
        applyBounds(columns: boundsColumns, aspect: aspect, upright: boundsAreUpright, center: boundsShape?.center ?? .zero)
    }

    /// Slides the bounds over the grid, in tile units. The centre of the
    /// grid, which symmetry turns about, is kept inside them.
    func moveBounds(by offset: Point) {
        guard let shape = boundsShape, offset != .zero else { return }
        applyBounds(
            columns: boundsColumns, aspect: boundsAspect, upright: boundsAreUpright,
            center: shape.center + offset
        )
    }

    private func applyBounds(columns: Int, aspect: BoundsAspect, upright: Bool, center: Point) {
        let width = maze.tiling.width(ofColumns: columns)
        let height = upright ? width / aspect.ratio : width * aspect.ratio
        // Keep the centre of the grid inside, with a little to spare.
        let reachX = max(width / 2 - 1, 0)
        let reachY = max(height / 2 - 1, 0)
        let clamped = Point(x: min(max(center.x, -reachX), reachX), y: min(max(center.y, -reachY), reachY))
        let mask = Mask.rectangle(center: clamped, width: width, height: height)
        guard mask != maze.mask else { return }
        reshape(mask: mask, radius: Maze.radius(covering: mask, limit: Self.boundsRadiusLimit, tiling: maze.tiling))
    }

    private func reshape(mask: Mask?, radius: Int) {
        stop()
        let before = maze.cells.count
        maze = maze.reshaped(radius: radius, mask: mask)
        selected = nil
        viewport = Viewport()
        pruneKept()
        let lost = before - maze.cells.count
        message = switch lost {
        case 0: nil
        case 1: "One tile no longer fitted and was taken out."
        default: "\(lost) tiles no longer fitted and were taken out."
        }
    }

    func setRadius(_ radius: Int) {
        guard radius != maze.radius, Self.radiusRange.contains(radius) else { return }
        reset(portsPerEdge: portsPerEdge, radius: radius)
    }

    /// Switches the library the generator draws from. A maze keeps the port
    /// count it was started with, so a library with a different count only
    /// takes over an empty generator.
    func chooseLibrary(_ id: UUID) {
        library.select(id)
        libraryChanged()
    }

    /// Called when the current library changes, here or on another screen.
    func libraryChanged() {
        let current = library.current
        if maze.cells.isEmpty, maze.tiling != Self.tiling(for: current) {
            // Nothing to lose, so the empty maze is laid out the way the
            // library is made for.
            warnsOfPortCount = false
            reset(portsPerEdge: current.portsPerEdge, radius: radius, tiling: Self.tiling(for: current))
            return
        }
        guard !suits(current) else {
            // Only the warning below is out of date now. Anything else, such
            // as word of a tile just saved and placed, stays up.
            if warnsOfPortCount { message = nil }
            warnsOfPortCount = false
            if current.gauge != maze.gauge {
                // The library's pipes got thicker or thinner, and the maze
                // made from it follows.
                stop()
                let before = maze.cells.count
                maze = maze.regauged(current.gauge)
                pruneKept()
                let lost = before - maze.cells.count
                if lost > 0 {
                    message = lost == 1
                        ? "One tile no longer fitted inside the bounds and was taken out."
                        : "\(lost) tiles no longer fitted inside the bounds and were taken out."
                }
            }
            return
        }
        if maze.cells.isEmpty {
            reset(portsPerEdge: current.portsPerEdge, radius: radius, tiling: Self.tiling(for: current))
        } else {
            warnsOfPortCount = true
            message = "This maze has \(mazeDescription). Clear it to use \u{201C}\(current.name)\u{201D}, which has \(Self.describe(current))."
        }
    }

    /// Empties the generator. The next maze takes its port count from the
    /// current library.
    ///
    /// Goals, entrances and exits stay where they are. Clearing a maze
    /// that has nothing else left takes those away too.
    func clear() {
        if maze.cells.isEmpty {
            maze.setOpenings([])
            maze.setGoals([])
        }
        reset(portsPerEdge: library.current.portsPerEdge, radius: radius)
        if maze.endCount > 0 { message = "The endpoints are kept. Press Clear again to remove them." }
    }

    /// Whether there is anything for Clear to take away.
    var canClear: Bool { !maze.cells.isEmpty || maze.endCount > 0 }

    /// The tilings the current library can lay, for choosing between.
    var tilings: [Tiling] { library.current.tilings }

    /// Lays the maze out another way. A cell of one tiling is not a cell
    /// of another, so the maze starts again empty.
    func setTiling(_ tiling: Tiling) {
        guard tiling != maze.tiling, tilings.contains(tiling) else { return }
        reset(portsPerEdge: library.current.portsPerEdge, radius: radius, tiling: tiling)
    }

    private func reset(portsPerEdge: Int, radius: Int, tiling chosen: Tiling? = nil) {
        stop()
        let openings = maze.openings
        let goals = maze.goals
        // Unless told otherwise, the maze keeps its tiling if the library
        // can lay it.
        let tiling = chosen ?? (tilings.contains(maze.tiling) ? maze.tiling : Self.tiling(for: library.current))
        let sameShape = portsPerEdge == maze.portsPerEdge && radius == maze.radius && tiling == maze.tiling
        maze = Maze(
            portsPerEdge: portsPerEdge, radius: radius, mask: maze.mask, gauge: library.current.gauge,
            tiling: tiling
        )
        // A different grid may not have the symmetry that was chosen.
        if !tiling.symmetries.contains(symmetry) { symmetry = .none }
        // Clearing the tiles keeps the goals, the entrance and the exit; a
        // different size or port count has different cells and a different
        // outline, so they are dropped.
        if sameShape {
            maze.setOpenings(openings)
            maze.setGoals(goals)
        } else {
            viewport = Viewport()
        }
        selected = nil
        kept = []
        message = nil
    }

    // MARK: Endpoints and symmetry

    /// Whether endpoints go in and come out in matching pairs. A mirror and
    /// a half turn each give a cell one twin, which is all the two ends of
    /// a path allow; the other turns would need three or more.
    private var pairsEndpoints: Bool { symmetry == .mirror || symmetry == .half }

    /// A cell and the cell that matches it under the symmetry, or just the
    /// cell if it is its own match or its match is outside the maze.
    private func twins(of coord: HexCoord) -> Set<HexCoord> {
        guard pairsEndpoints else { return [coord] }
        return Set(maze.images(of: coord, symmetry: symmetry).filter(maze.contains)).union([coord])
    }

    /// A port on the outline and the port that matches it under the
    /// symmetry, if that is on the outline too and the library allows it.
    private func twins(of ref: PortRef) -> Set<PortRef> {
        guard pairsEndpoints else { return [ref] }
        let images = maze.tiling.images(of: ref.coord, under: symmetry).map { cell, turn in
            PortRef(coord: cell, port: turn.apply(to: ref.port, portsPerEdge: maze.portsPerEdge))
        }
        return Set(images.filter { maze.isOnOutline($0) && allowsOpening(at: $0) }).union([ref])
    }

    // MARK: Entrance and exit

    /// Adds or removes an opening on the outline. A path needs two ends, so
    /// the maze is only patched up once there are none or two.
    /// Whether an opening may be put at a port: not if the library the maze
    /// is drawing from has that port switched off.
    func allowsOpening(at ref: PortRef) -> Bool {
        activeLibrary?.isLive(ref.port) ?? true
    }

    func toggleOpening(_ ref: PortRef) {
        stop()
        selected = nil
        var openings = maze.openings
        if openings.contains(ref) {
            openings.subtract(twins(of: ref))
        } else if !allowsOpening(at: ref) {
            message = "That port is switched off in this library."
            return
        } else if openings.count >= 2 {
            message = "There is already an entrance and an exit. Tap one to remove it first."
            return
        } else {
            // Its twin as well, when there is room for both.
            let pair = twins(of: ref)
            openings.formUnion(openings.count + pair.count <= 2 ? pair : [ref])
        }
        applyOpenings(openings)
    }

    private func applyOpenings(_ openings: Set<PortRef>) {
        stop()
        let hadTiles = !maze.cells.isEmpty
        maze.setOpenings(openings)
        settleEnds(hadTiles: hadTiles)
    }

    // MARK: Goals

    /// Makes a cell a goal, or stops it being one. A goal's tile ends a path
    /// in a room.
    func toggleGoal(_ coord: HexCoord) {
        stop()
        selected = nil
        var goals = maze.goals
        if goals.contains(coord) {
            goals.subtract(twins(of: coord))
        } else if goals.count >= 2 {
            message = "There are already two goals. Tap one to remove it first."
            return
        } else {
            // Its twin as well, when there is room for both.
            let pair = twins(of: coord)
            goals.formUnion(goals.count + pair.count <= 2 ? pair : [coord])
        }
        applyGoals(goals)
    }

    private func applyGoals(_ goals: Set<HexCoord>) {
        stop()
        let hadTiles = !maze.cells.isEmpty
        maze.setGoals(goals)
        settleEnds(hadTiles: hadTiles)
    }

    /// Every path has two ends, so openings and goals must come to an even
    /// number before the maze can be grown.
    private var hasPairedEnds: Bool {
        guard maze.endCount % 2 != 0 else { return true }
        message = "A path needs two ends. Add an entrance on the outline, or a second goal."
        return false
    }

    /// After openings or goals change: regrow what was taken out, or say
    /// what is still missing.
    private func settleEnds(hadTiles: Bool) {
        pruneKept()
        if !hasPairedEnds { return }
        if hadTiles {
            fill()
        } else {
            message = nil
        }
    }

    /// Forgets kept loops whose pipes are no longer in the maze.
    private func pruneKept() {
        let paths = paths
        kept = kept.filter { paths.index(of: $0) != nil }
    }

    // MARK: Growing

    /// Makes one move. Returns false when there is nothing more to do.
    @discardableResult
    func step() -> Bool {
        selected = nil
        guard hasPairedEnds else { return false }
        defer { pruneKept() }
        switch generator.step(&maze, symmetry: symmetry, using: &random) {
        case .placed, .cleared:
            message = nil
            return true
        case .sealed:
            message = nil
            return false
        case .stuck:
            message = allowsGeneratedTiles
                ? "Nothing fits here. Try clearing, or a different symmetry."
                : "No library tile fits. Add tiles, or turn on \u{201C}Make up tiles\u{201D} in Options."
            return false
        }
    }

    /// Grows step by step so the maze can be watched forming.
    func toggleRunning() {
        if activity == .growing {
            stop()
            return
        }
        stop()
        activity = .growing
        runner = Task { [weak self] in
            var steps = 0
            while let self, !Task.isCancelled {
                let limit = self.maze.cellCount * 30
                guard self.step() else { break }
                steps += 1
                if steps >= limit {
                    self.message = "Stopped after \(limit) moves without sealing."
                    break
                }
                try? await Task.sleep(for: .milliseconds(45))
            }
            if !Task.isCancelled { self?.activity = nil }
        }
    }

    // MARK: Paths

    /// Joins two loops by rewiring a tile they share. Returns false when
    /// nothing more can be joined.
    @discardableResult
    func mergeOnce() -> Bool {
        selected = nil
        guard maze.isSealed else {
            message = "Finish the maze first: some cells are still open."
            return false
        }
        let merger = LoopMerger(generator: generator)
        if merger.mergeStep(&maze, keeping: kept, symmetry: symmetry, using: &random) {
            message = nil
            return true
        }
        let paths = paths
        let free = paths.paths.count - keptPaths(in: paths).count
        if paths.paths.count == 1 {
            message = switch (maze.openings.count, maze.goals.count) {
            case (2, 0): "One path from entrance to exit."
            case (1, 1): "One path from the entrance to the goal."
            case (0, 2): "One path from room to room."
            default: "One continuous path."
            }
        } else if free <= 1 {
            message = "Only locked loops are left."
        } else if !allowsGeneratedTiles {
            message = "No library tile joins the remaining loops. Made-up tiles could."
        } else if symmetry == .mirror {
            message = "No more joins keep the mirror symmetry."
        } else {
            message = "The remaining loops share no tile that can be rewired."
        }
        return false
    }

    /// Joins loops one at a time so the paths can be watched combining.
    func toggleMerging() {
        if activity == .merging {
            stop()
            return
        }
        stop()
        activity = .merging
        runner = Task { [weak self] in
            while let self, !Task.isCancelled {
                guard self.mergeOnce() else { break }
                try? await Task.sleep(for: .milliseconds(350))
            }
            if !Task.isCancelled { self?.activity = nil }
        }
    }

    /// Keeps or releases the loop whose pipe is nearest a point in a tile.
    /// `local` is measured from the tile's centre, in tile units.
    private func toggleKept(at coord: HexCoord, local: Point) {
        let paths = paths
        guard let nearest = nearestPipe(at: coord, local: local), let index = paths.index(of: nearest, at: coord) else { return }
        let refs = paths.paths[index].portRefs
        if kept.isDisjoint(with: refs) {
            kept.insert(PortRef(coord: coord, port: nearest.a))
            message = "Loop locked. Merging will leave it alone."
        } else {
            kept.subtract(refs)
            message = "Loop released."
        }
    }

    private func nearestPipe(at coord: HexCoord, local: Point) -> Pipe? {
        let style = maze.style(at: coord)
        return maze.cells[coord]?.oriented.pipes.min {
            PipeShape($0, style: style).distance(to: local) < PipeShape($1, style: style).distance(to: local)
        }
    }

    /// Takes out the loop whose pipe is nearest a point in a tile, along
    /// with its images under the current symmetry. Locked loops stay.
    private func deleteLoop(at coord: HexCoord, local: Point) {
        guard let nearest = nearestPipe(at: coord, local: local) else { return }
        let ref = PortRef(coord: coord, port: nearest.a)
        let loops = maze.loops(through: ref, symmetry: symmetry, in: paths)
        guard let chosen = loops.first else {
            message = maze.isSealed
                ? "That path runs between two ends, so it stays. Only closed loops can be deleted."
                : "That path is not closed yet. Finish the maze first, or use Delete to remove a tile."
            return
        }
        guard kept.isDisjoint(with: chosen.portRefs) else {
            message = "That loop is locked. Release it with Lock loop first."
            return
        }
        let free = loops.filter { kept.isDisjoint(with: $0.portRefs) }
        let history = beforeLoopDeletes + [maze]
        maze = maze.removing(free, tiles: activeLibrary?.tiles ?? [])
        beforeLoopDeletes = history
        message = free.count == 1 ? "Loop deleted." : "\(free.count) matching loops deleted."
    }

    var canUndoLoopDelete: Bool { !beforeLoopDeletes.isEmpty }

    /// Puts back what the last loop delete took out.
    func undoLoopDelete() {
        stop()
        var history = beforeLoopDeletes
        guard let before = history.popLast() else { return }
        selected = nil
        maze = before
        beforeLoopDeletes = history
        message = "Put back."
    }

    /// Grows to completion in one go.
    func fill() {
        stop()
        selected = nil
        guard hasPairedEnds else { return }
        defer { pruneKept() }
        if generator.fill(&maze, symmetry: symmetry, using: &random) {
            message = nil
        } else if !maze.cells.isEmpty {
            message = "Could not seal every opening. Press Fill again to keep trying."
        } else {
            message = "Nothing fits. Add tiles, or turn on \u{201C}Make up tiles\u{201D} in Options."
        }
    }

    func stop() {
        runner?.cancel()
        runner = nil
        activity = nil
    }

    // MARK: Hand editing

    /// Applies the tool in use to the cell under the finger.
    func tap(_ coord: HexCoord?, local: Point = .zero) {
        stop()
        selected = nil
        guard let coord, maze.contains(coord) else { return }
        switch tool {
        case .place:
            if maze.cells[coord] == nil { place(at: coord) } else { swap(at: coord) }
        case .delete:
            delete(at: coord)
        case .endpoint:
            toggleGoal(coord)
        case .lock:
            if maze.cells[coord] != nil { toggleKept(at: coord, local: local) }
        case .deleteLoop:
            deleteLoop(at: coord, local: local)
        case .design:
            design(at: coord)
        case .bounds:
            break
        }
    }

    /// Sends a cell to the editor so a tile can be drawn to fit it.
    private func design(at coord: HexCoord) {
        guard activeLibrary != nil else {
            message = "This maze has \(mazeDescription) and the library has \(Self.describe(library.current)), so a new tile would not fit."
            return
        }
        guard let brief = maze.brief(at: coord) else { return }
        selected = coord
        onDesign?(GapBrief(brief: brief, coord: coord))
    }

    /// Puts a tile drawn in the editor into the cell it was drawn for,
    /// replacing whatever is there.
    func place(_ tile: Tile, at coord: HexCoord) {
        stop()
        selected = nil
        let placed = PlacedTile(tile)
        var mirrored = maze
        mirrored.remove(at: coord, symmetry: symmetry)
        var alone = maze
        alone.remove(at: coord)
        // With the symmetry if its images fit too, otherwise just the one.
        if let next = mirrored.placing(placed, at: coord, symmetry: symmetry, matching: symmetryMatch) ?? alone.placing(placed, at: coord) {
            maze = next
            message = "The new tile is in place."
            pruneKept()
        } else {
            message = "The maze has changed, so the new tile no longer fits there."
        }
    }

    /// A tap just outside the outline. Only the endpoint tool uses it.
    func tapOutline(_ ref: PortRef) {
        guard tool == .endpoint else { return }
        toggleOpening(ref)
    }

    private func place(at coord: HexCoord) {
        if let next = generator.placingRandomTile(in: maze, at: coord, symmetry: symmetry, using: &random) {
            maze = next
            message = nil
            pruneKept()
        } else {
            // Left marked, so it is clear which cell could not be filled.
            selected = coord
            message = "Nothing fits in that cell. The Design tool can draw a tile for it."
        }
    }

    /// Swaps a tile for a different one that fits the same spot.
    private func swap(at coord: HexCoord) {
        var trial = maze
        trial.remove(at: coord, symmetry: symmetry)
        if let next = generator.placingRandomTile(in: trial, at: coord, symmetry: symmetry, using: &random) {
            maze = next
            message = nil
            pruneKept()
        } else {
            message = "No other tile fits there."
        }
    }

    /// Removes a tile and its images under the current symmetry.
    private func delete(at coord: HexCoord) {
        guard maze.cells[coord] != nil else { return }
        maze.remove(at: coord, symmetry: symmetry)
        message = nil
        pruneKept()
    }
}
