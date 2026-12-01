import Foundation
import SQLite

extension ZTronSchema {
    /// The tables of the domain model as SQLite.swift values, for the checks, the triggers and the Swift code of
    /// the migrations. Same names as the tables `ZTronDataModel` creates.
    internal enum Tables {
        static let studio = Table("STUDIO")
        static let game = Table("GAME")
        static let map = Table("MAP")
        static let hasSubmap = Table("HAS_SUBMAP")
        static let tab = Table("TAB")
        static let tool = Table("TOOL")
        static let gallery = Table("GALLERY")
        static let hasSubgallery = Table("HAS_SUBGALLERY")
        static let gallerySearchToken = Table("GALLERY_SEARCH_TOKEN")
        static let visualMedia = Table("VISUAL_MEDIA")
        static let imageVariant = Table("IMAGE_VARIANT")
        static let outline = Table("OUTLINE")
        static let boundingCircle = Table("BOUNDING_CIRCLE")
        static let label = Table("LABEL")

        /// Every table of the domain model, in the order `ZTronDataModel` creates them.
        static let allNames: [String] = [
            "STUDIO", "GAME", "MAP", "TAB", "TOOL",
            "GALLERY", "HAS_SUBGALLERY", "GALLERY_SEARCH_TOKEN", "VISUAL_MEDIA",
            "IMAGE_VARIANT", "OUTLINE", "BOUNDING_CIRCLE", "LABEL", "HAS_SUBMAP",
        ]
    }


    /// The columns of the domain model as typed SQLite.swift expressions. A column that has the same name and type
    /// in several tables is declared once. The spelling of `goBackBottombarIcon` and `boundingFrameoriginY` is the
    /// one the tables really have.
    internal enum Columns {
        // Keys and foreign keys
        static let name = SQLite.Expression<String>("name")
        static let studio = SQLite.Expression<String>("studio")
        static let game = SQLite.Expression<String>("game")
        static let map = SQLite.Expression<String>("map")
        static let tab = SQLite.Expression<String>("tab")
        static let tool = SQLite.Expression<String>("tool")
        static let gallery = SQLite.Expression<String>("gallery")
        static let image = SQLite.Expression<String>("image")
        static let master = SQLite.Expression<String>("master")
        static let slave = SQLite.Expression<String>("slave")

        // Ordering and ratings
        static let position = SQLite.Expression<Int>("position")
        static let rating = SQLite.Expression<Int>("rating")

        // TOOL, GALLERY, LABEL
        static let toolAssetsImageName = SQLite.Expression<String>("assetsImageName")
        static let nullableAssetsImageName = SQLite.Expression<String?>("assetsImageName")
        static let isSolver = SQLite.Expression<Bool>("isSolver")

        // GALLERY_SEARCH_TOKEN
        static let title = SQLite.Expression<String>("title")
        static let tokenIcon = SQLite.Expression<String>("icon")
        static let iconColorHex = SQLite.Expression<String>("iconColorHex")

        // VISUAL_MEDIA
        static let type = SQLite.Expression<String>("type")
        static let `extension` = SQLite.Expression<String?>("extension")
        static let description = SQLite.Expression<String>("description")
        static let searchLabel = SQLite.Expression<String?>("searchLabel")

        // IMAGE_VARIANT
        static let variant = SQLite.Expression<String>("variant")
        static let bottomBarIcon = SQLite.Expression<String>("bottomBarIcon")
        static let goBackBottomBarIcon = SQLite.Expression<String?>("goBackBottombarIcon")
        static let boundingFrameOriginX = SQLite.Expression<Double?>("boundingFrameOriginX")
        static let boundingFrameOriginY = SQLite.Expression<Double?>("boundingFrameoriginY")
        static let boundingFrameWidth = SQLite.Expression<Double?>("boundingFrameWidth")
        static let boundingFrameHeight = SQLite.Expression<Double?>("boundingFrameHeight")

        // Overlays
        static let resourceName = SQLite.Expression<String>("resourceName")
        static let colorHex = SQLite.Expression<String>("colorHex")
        static let isActive = SQLite.Expression<Bool>("isActive")
        static let opacity = SQLite.Expression<Double>("opacity")
        static let boundingBoxOriginX = SQLite.Expression<Double>("boundingBoxOriginX")
        static let boundingBoxOriginY = SQLite.Expression<Double>("boundingBoxOriginY")
        static let boundingBoxWidth = SQLite.Expression<Double>("boundingBoxWidth")
        static let boundingBoxHeight = SQLite.Expression<Double>("boundingBoxHeight")
        static let idleDiameter = SQLite.Expression<Double?>("idleDiameter")
        static let normalizedCenterX = SQLite.Expression<Double?>("normalizedCenterX")
        static let normalizedCenterY = SQLite.Expression<Double?>("normalizedCenterY")
        static let label = SQLite.Expression<String>("label")
        static let labelIcon = SQLite.Expression<String?>("icon")
        static let textColorHex = SQLite.Expression<String>("textColorHex")
        static let backgroundColorHex = SQLite.Expression<String>("backgroundColorHex")
        static let maxAABBOriginX = SQLite.Expression<Double?>("maxAABBOriginX")
        static let maxAABBOriginY = SQLite.Expression<Double?>("maxAABBOriginY")
        static let maxAABBWidth = SQLite.Expression<Double?>("maxAABBWidth")
        static let maxAABBHeight = SQLite.Expression<Double?>("maxAABBHeight")
    }
}


extension ScalarQuery where V: Value {
    /// The query as an operand of another expression: a scalar subquery, `(SELECT …)`.
    ///
    /// SQLite evaluates it to the value of the first row the query returns, or to `NULL` when it returns no row,
    /// hence the optional type. Same as the extension `ZTronDataModel` uses to build its triggers.
    internal var asScalarSubquery: SQLite.Expression<V?> {
        return SQLite.Expression<V?>("(\(self.expression.template))", self.expression.bindings)
    }
}
