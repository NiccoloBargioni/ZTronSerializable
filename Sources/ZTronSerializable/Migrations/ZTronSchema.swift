import Foundation
import SQLite
import ZTronMigrations

/// The schema of the ZTron database, declared once for ZTronMigrations.
///
/// The models below describe the 14 tables, and `ZTronSchema.triggers` the 15 triggers, exactly as
/// `ZTronDataModel`'s `DBMS.make()` creates them at `SchemaMigrator` version 1: same columns in the same order,
/// same primary and foreign keys, same `CHECK`s, same trigger bodies. `0001_initial` creates them on a new
/// database, and is recorded without running on a database that already has the tables (Django's
/// `--fake-initial`). See `ZTronSchema.makeMigrations(on:)`.
///
/// ## Changing the schema in a later version
///
/// Edit the model or the trigger here, then write the migration that takes the history from the previous state
/// to the new one as a new `Migration` in `ZTronSchema + Migrations.swift`, after the previous one in
/// `ZTronSchema.migrations`. `ZTronMigrationsAuthoring` can write it from the difference between these models and
/// the registered migrations; `MakeMigrationsTests` fails while the two disagree.
public enum ZTronSchema {
    /// The label the migrations and the history rows are filed under.
    public static let appLabel: String = "ztron"

    /// The table that records the applied migrations. Its presence is what tells a database that
    /// `makeMigrations` has already run on it from one it has not.
    public static let historyTable: String = "ztron_migrations"

    // MARK: - Models

    /// `STUDIO(name, position)`, `PK(name)`, `position >= 0`.
    public static let studio = Model("Studio")
        .field("name", Field(String.self).primaryKey())
        .field("position", Field(Int.self))
        .table("STUDIO")
        .check("studio_position_gte_0", Columns.position >= 0)

    /// `GAME(name, position, studio)`, `PK(name)`, `FK(studio) → STUDIO(name)`, `position >= 0`.
    public static let game = Model("Game")
        .field("name", Field(String.self).primaryKey())
        .field("position", Field(Int.self))
        .field("studio", Field(String.self))
        .table("GAME")
        .check("game_position_gte_0", Columns.position >= 0)
        .foreignKey("game_studio_fk", ["studio"], references: "Studio", ["name"], onUpdate: .cascade, onDelete: .cascade)

    /// `MAP(name, position, game)`, `PK(name, game)`, `FK(game) → GAME(name)`, `position >= 0`.
    public static let map = Model("Map")
        .field("name", Field(String.self))
        .field("position", Field(Int.self))
        .field("game", Field(String.self))
        .primaryKey("name", "game")
        .table("MAP")
        .check("map_position_gte_0", Columns.position >= 0)
        .foreignKey("map_game_fk", ["game"], references: "Game", ["name"], onUpdate: .cascade, onDelete: .cascade)

    /// `HAS_SUBMAP(master, slave, game)`, `PK(slave, game)`, `FK(slave, game) → MAP(name, game)`.
    public static let hasSubmap = Model("HasSubmap")
        .field("master", Field(String.self))
        .field("slave", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("slave", "game")
        .table("HAS_SUBMAP")
        .foreignKey("has_submap_slave_fk", ["slave", "game"], references: "Map", ["name", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `TAB(name, position, rating, game, map)`, `PK(name, map, game)`, `FK(game, map) → MAP(game, name)`, `position >= 0`.
    public static let tab = Model("Tab")
        .field("name", Field(String.self))
        .field("position", Field(Int.self))
        .field("rating", Field(Int.self))
        .field("game", Field(String.self))
        .field("map", Field(String.self))
        .primaryKey("name", "map", "game")
        .table("TAB")
        .check("tab_position_gte_0", Columns.position >= 0)
        .foreignKey("tab_map_fk", ["game", "map"], references: "Map", ["game", "name"], onUpdate: .cascade, onDelete: .cascade)

    /// `TOOL(name, position, assetsImageName, isSolver, tab, game, map)`, `PK(name, tab, map, game)`,
    /// `FK(tab, game, map) → TAB(name, game, map)`, `position >= 0`.
    public static let tool = Model("Tool")
        .field("name", Field(String.self))
        .field("position", Field(Int.self))
        .field("assetsImageName", Field(String.self))
        .field("isSolver", Field(Bool.self))
        .field("tab", Field(String.self))
        .field("game", Field(String.self))
        .field("map", Field(String.self))
        .primaryKey("name", "tab", "map", "game")
        .table("TOOL")
        .check("tool_position_gte_0", Columns.position >= 0)
        .foreignKey("tool_tab_fk", ["tab", "game", "map"], references: "Tab", ["name", "game", "map"], onUpdate: .cascade, onDelete: .cascade)

    /// `GALLERY(name, position, assetsImageName, game, map, tab, tool)`, `PK(name, tool, tab, map, game)`,
    /// `FK(tool, tab, map, game) → TOOL(name, tab, map, game)`, `position >= 0`.
    public static let gallery = Model("Gallery")
        .field("name", Field(String.self))
        .field("position", Field(Int.self))
        .field("assetsImageName", Field(String.self).null())
        .field("game", Field(String.self))
        .field("map", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .primaryKey("name", "tool", "tab", "map", "game")
        .table("GALLERY")
        .check("gallery_position_gte_0", Columns.position >= 0)
        .foreignKey("gallery_tool_fk", ["tool", "tab", "map", "game"], references: "Tool", ["name", "tab", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `HAS_SUBGALLERY(master, slave, game, map, tab, tool)`, `PK(slave, tool, tab, map, game)`,
    /// `FK(slave, tool, tab, map, game) → GALLERY(name, tool, tab, map, game)`.
    public static let hasSubgallery = Model("HasSubgallery")
        .field("master", Field(String.self))
        .field("slave", Field(String.self))
        .field("game", Field(String.self))
        .field("map", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .primaryKey("slave", "tool", "tab", "map", "game")
        .table("HAS_SUBGALLERY")
        .foreignKey("has_subgallery_slave_fk", ["slave", "tool", "tab", "map", "game"], references: "Gallery", ["name", "tool", "tab", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `GALLERY_SEARCH_TOKEN(title, icon, iconColorHex, gallery, tool, tab, map, game)`, `PK(gallery, tool, tab, map, game)`,
    /// `FK(gallery, tool, tab, map, game) → GALLERY(name, tool, tab, map, game)`.
    public static let gallerySearchToken = Model("GallerySearchToken")
        .field("title", Field(String.self))
        .field("icon", Field(String.self))
        .field("iconColorHex", Field(String.self))
        .field("gallery", Field(String.self))
        .field("tool", Field(String.self))
        .field("tab", Field(String.self))
        .field("map", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("gallery", "tool", "tab", "map", "game")
        .table("GALLERY_SEARCH_TOKEN")
        .foreignKey("gallery_search_token_gallery_fk", ["gallery", "tool", "tab", "map", "game"], references: "Gallery", ["name", "tool", "tab", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `VISUAL_MEDIA(type, extension, name, description, position, searchLabel, gallery, tab, tool, map, game)`,
    /// `PK(name, gallery, tool, tab, map, game)`, `FK(gallery, tool, tab, map, game) → GALLERY(name, tool, tab, map, game)`, `position >= 0`.
    public static let visualMedia = Model("VisualMedia")
        .field("type", Field(String.self))
        .field("extension", Field(String.self).null())
        .field("name", Field(String.self))
        .field("description", Field(String.self))
        .field("position", Field(Int.self))
        .field("searchLabel", Field(String.self).null())
        .field("gallery", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .field("map", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("name", "gallery", "tool", "tab", "map", "game")
        .table("VISUAL_MEDIA")
        .check("visual_media_position_gte_0", Columns.position >= 0)
        .foreignKey("visual_media_gallery_fk", ["gallery", "tool", "tab", "map", "game"], references: "Gallery", ["name", "tool", "tab", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `IMAGE_VARIANT(master, slave, variant, bottomBarIcon, goBackBottombarIcon, boundingFrameOriginX, boundingFrameoriginY,
    /// boundingFrameWidth, boundingFrameHeight, gallery, tab, tool, map, game)`, `PK(slave, gallery, tool, tab, map, game)`,
    /// `FK(slave, gallery, tool, tab, map, game) → VISUAL_MEDIA(name, gallery, tool, tab, map, game)`.
    public static let imageVariant = Model("ImageVariant")
        .field("master", Field(String.self))
        .field("slave", Field(String.self))
        .field("variant", Field(String.self))
        .field("bottomBarIcon", Field(String.self))
        .field("goBackBottombarIcon", Field(String.self).null())
        .field("boundingFrameOriginX", Field(Double.self).null())
        .field("boundingFrameoriginY", Field(Double.self).null())
        .field("boundingFrameWidth", Field(Double.self).null())
        .field("boundingFrameHeight", Field(Double.self).null())
        .field("gallery", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .field("map", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("slave", "gallery", "tool", "tab", "map", "game")
        .table("IMAGE_VARIANT")
        .foreignKey("image_variant_slave_fk", ["slave", "gallery", "tool", "tab", "map", "game"], references: "VisualMedia", ["name", "gallery", "tool", "tab", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `OUTLINE(resourceName, colorHex, isActive, opacity, boundingBoxOriginX, boundingBoxOriginY, boundingBoxWidth, boundingBoxHeight,
    /// image, gallery, tab, tool, map, game)`, `PK(image, gallery, tab, tool, map, game)`,
    /// `FK(image, gallery, tab, tool, map, game) → VISUAL_MEDIA(name, gallery, tab, tool, map, game)`, every real in `[0, 1]`.
    public static let outline = Model("Outline")
        .field("resourceName", Field(String.self))
        .field("colorHex", Field(String.self))
        .field("isActive", Field(Bool.self))
        .field("opacity", Field(Double.self))
        .field("boundingBoxOriginX", Field(Double.self))
        .field("boundingBoxOriginY", Field(Double.self))
        .field("boundingBoxWidth", Field(Double.self))
        .field("boundingBoxHeight", Field(Double.self))
        .field("image", Field(String.self))
        .field("gallery", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .field("map", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("image", "gallery", "tab", "tool", "map", "game")
        .table("OUTLINE")
        .check("outline_opacity_in_unit", (0.0...1.0) ~= Columns.opacity)
        .check("outline_bbox_origin_x_in_unit", (0.0...1.0) ~= Columns.boundingBoxOriginX)
        .check("outline_bbox_origin_y_in_unit", (0.0...1.0) ~= Columns.boundingBoxOriginY)
        .check("outline_bbox_width_in_unit", (0.0...1.0) ~= Columns.boundingBoxWidth)
        .check("outline_bbox_height_in_unit", (0.0...1.0) ~= Columns.boundingBoxHeight)
        .foreignKey("outline_image_fk", ["image", "gallery", "tab", "tool", "map", "game"], references: "VisualMedia", ["name", "gallery", "tab", "tool", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `BOUNDING_CIRCLE(colorHex, isActive, opacity, idleDiameter, normalizedCenterX, normalizedCenterY, image, gallery, tab, tool, map, game)`,
    /// `PK(image, gallery, tab, tool, map, game)`, `FK(image, gallery, tool, tab, map, game) → VISUAL_MEDIA(name, gallery, tool, tab, map, game)`,
    /// `opacity` in `[0, 1]`.
    public static let boundingCircle = Model("BoundingCircle")
        .field("colorHex", Field(String.self))
        .field("isActive", Field(Bool.self))
        .field("opacity", Field(Double.self))
        .field("idleDiameter", Field(Double.self).null())
        .field("normalizedCenterX", Field(Double.self).null())
        .field("normalizedCenterY", Field(Double.self).null())
        .field("image", Field(String.self))
        .field("gallery", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .field("map", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("image", "gallery", "tab", "tool", "map", "game")
        .table("BOUNDING_CIRCLE")
        .check("bounding_circle_opacity_in_unit", (0.0...1.0) ~= Columns.opacity)
        .foreignKey("bounding_circle_image_fk", ["image", "gallery", "tool", "tab", "map", "game"], references: "VisualMedia", ["name", "gallery", "tool", "tab", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// `LABEL(label, isActive, icon, assetsImageName, textColorHex, backgroundColorHex, opacity, maxAABBOriginX, maxAABBOriginY, maxAABBWidth,
    /// maxAABBHeight, image, gallery, tab, tool, map, game)`, `PK(label, image, gallery, tab, tool, map, game)`,
    /// `FK(image, gallery, tab, tool, map, game) → VISUAL_MEDIA(name, gallery, tab, tool, map, game)`, `opacity` in `[0, 1]`.
    public static let label = Model("Label")
        .field("label", Field(String.self))
        .field("isActive", Field(Bool.self))
        .field("icon", Field(String.self).null())
        .field("assetsImageName", Field(String.self).null())
        .field("textColorHex", Field(String.self))
        .field("backgroundColorHex", Field(String.self))
        .field("opacity", Field(Double.self))
        .field("maxAABBOriginX", Field(Double.self).null())
        .field("maxAABBOriginY", Field(Double.self).null())
        .field("maxAABBWidth", Field(Double.self).null())
        .field("maxAABBHeight", Field(Double.self).null())
        .field("image", Field(String.self))
        .field("gallery", Field(String.self))
        .field("tab", Field(String.self))
        .field("tool", Field(String.self))
        .field("map", Field(String.self))
        .field("game", Field(String.self))
        .primaryKey("label", "image", "gallery", "tab", "tool", "map", "game")
        .table("LABEL")
        .check("label_opacity_in_unit", (0.0...1.0) ~= Columns.opacity)
        .foreignKey("label_image_fk", ["image", "gallery", "tab", "tool", "map", "game"], references: "VisualMedia", ["name", "gallery", "tab", "tool", "map", "game"], onUpdate: .cascade, onDelete: .cascade)

    /// Every model, in the order `ZTronDataModel` creates the tables: each after the tables it references.
    public static let models: [Model] = [
        studio, game, map, tab, tool,
        gallery, hasSubgallery, gallerySearchToken, visualMedia,
        imageVariant, outline, boundingCircle, label, hasSubmap,
    ]
}
