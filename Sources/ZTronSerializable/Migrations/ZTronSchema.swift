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
    public static let studio = Model(Tables.studio)
        .field(Columns.name, Field(String.self).primaryKey())
        .field(Columns.position)
        .check("studio_position_gte_0", Columns.position >= 0)

    /// `GAME(name, position, studio)`, `PK(name)`, `FK(studio) → STUDIO(name)`, `position >= 0`.
    public static let game = Model(Tables.game)
        .field(Columns.name, Field(String.self).primaryKey())
        .field(Columns.position)
        .field(Columns.studio)
        .check("game_position_gte_0", Columns.position >= 0)
        .foreignKey("game_studio_fk", [Columns.studio], references: Tables.studio, [Columns.name], onUpdate: .cascade, onDelete: .cascade)

    /// `MAP(name, position, game)`, `PK(name, game)`, `FK(game) → GAME(name)`, `position >= 0`.
    public static let map = Model(Tables.map)
        .field(Columns.name)
        .field(Columns.position)
        .field(Columns.game)
        .primaryKey(Columns.name, Columns.game)
        .check("map_position_gte_0", Columns.position >= 0)
        .foreignKey("map_game_fk", [Columns.game], references: Tables.game, [Columns.name], onUpdate: .cascade, onDelete: .cascade)

    /// `HAS_SUBMAP(master, slave, game)`, `PK(slave, game)`, `FK(slave, game) → MAP(name, game)`.
    public static let hasSubmap = Model(Tables.hasSubmap)
        .field(Columns.master)
        .field(Columns.slave)
        .field(Columns.game)
        .primaryKey(Columns.slave, Columns.game)
        .foreignKey("has_submap_slave_fk", [Columns.slave, Columns.game], references: Tables.map, [Columns.name, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `TAB(name, position, rating, game, map)`, `PK(name, map, game)`, `FK(game, map) → MAP(game, name)`, `position >= 0`.
    public static let tab = Model(Tables.tab)
        .field(Columns.name)
        .field(Columns.position)
        .field(Columns.rating)
        .field(Columns.game)
        .field(Columns.map)
        .primaryKey(Columns.name, Columns.map, Columns.game)
        .check("tab_position_gte_0", Columns.position >= 0)
        .foreignKey("tab_map_fk", [Columns.game, Columns.map], references: Tables.map, [Columns.game, Columns.name], onUpdate: .cascade, onDelete: .cascade)

    /// `TOOL(name, position, assetsImageName, isSolver, tab, game, map)`, `PK(name, tab, map, game)`,
    /// `FK(tab, game, map) → TAB(name, game, map)`, `position >= 0`.
    public static let tool = Model(Tables.tool)
        .field(Columns.name)
        .field(Columns.position)
        .field(Columns.toolAssetsImageName)
        .field(Columns.isSolver)
        .field(Columns.tab)
        .field(Columns.game)
        .field(Columns.map)
        .primaryKey(Columns.name, Columns.tab, Columns.map, Columns.game)
        .check("tool_position_gte_0", Columns.position >= 0)
        .foreignKey("tool_tab_fk", [Columns.tab, Columns.game, Columns.map], references: Tables.tab, [Columns.name, Columns.game, Columns.map], onUpdate: .cascade, onDelete: .cascade)

    /// `GALLERY(name, position, assetsImageName, game, map, tab, tool)`, `PK(name, tool, tab, map, game)`,
    /// `FK(tool, tab, map, game) → TOOL(name, tab, map, game)`, `position >= 0`.
    public static let gallery = Model(Tables.gallery)
        .field(Columns.name)
        .field(Columns.position)
        .field(Columns.nullableAssetsImageName)
        .field(Columns.game)
        .field(Columns.map)
        .field(Columns.tab)
        .field(Columns.tool)
        .primaryKey(Columns.name, Columns.tool, Columns.tab, Columns.map, Columns.game)
        .check("gallery_position_gte_0", Columns.position >= 0)
        .foreignKey("gallery_tool_fk", [Columns.tool, Columns.tab, Columns.map, Columns.game], references: Tables.tool, [Columns.name, Columns.tab, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `HAS_SUBGALLERY(master, slave, game, map, tab, tool)`, `PK(slave, tool, tab, map, game)`,
    /// `FK(slave, tool, tab, map, game) → GALLERY(name, tool, tab, map, game)`.
    public static let hasSubgallery = Model(Tables.hasSubgallery)
        .field(Columns.master)
        .field(Columns.slave)
        .field(Columns.game)
        .field(Columns.map)
        .field(Columns.tab)
        .field(Columns.tool)
        .primaryKey(Columns.slave, Columns.tool, Columns.tab, Columns.map, Columns.game)
        .foreignKey("has_subgallery_slave_fk", [Columns.slave, Columns.tool, Columns.tab, Columns.map, Columns.game], references: Tables.gallery, [Columns.name, Columns.tool, Columns.tab, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `GALLERY_SEARCH_TOKEN(title, icon, iconColorHex, gallery, tool, tab, map, game)`, `PK(gallery, tool, tab, map, game)`,
    /// `FK(gallery, tool, tab, map, game) → GALLERY(name, tool, tab, map, game)`.
    public static let gallerySearchToken = Model(Tables.gallerySearchToken)
        .field(Columns.title)
        .field(Columns.tokenIcon)
        .field(Columns.iconColorHex)
        .field(Columns.gallery)
        .field(Columns.tool)
        .field(Columns.tab)
        .field(Columns.map)
        .field(Columns.game)
        .primaryKey(Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game)
        .foreignKey("gallery_search_token_gallery_fk", [Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game], references: Tables.gallery, [Columns.name, Columns.tool, Columns.tab, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `VISUAL_MEDIA(type, extension, name, description, position, searchLabel, gallery, tab, tool, map, game)`,
    /// `PK(name, gallery, tool, tab, map, game)`, `FK(gallery, tool, tab, map, game) → GALLERY(name, tool, tab, map, game)`, `position >= 0`.
    public static let visualMedia = Model(Tables.visualMedia)
        .field(Columns.type)
        .field(Columns.`extension`)
        .field(Columns.name)
        .field(Columns.description)
        .field(Columns.position)
        .field(Columns.searchLabel)
        .field(Columns.gallery)
        .field(Columns.tab)
        .field(Columns.tool)
        .field(Columns.map)
        .field(Columns.game)
        .primaryKey(Columns.name, Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game)
        .check("visual_media_position_gte_0", Columns.position >= 0)
        .foreignKey("visual_media_gallery_fk", [Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game], references: Tables.gallery, [Columns.name, Columns.tool, Columns.tab, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `IMAGE_VARIANT(master, slave, variant, bottomBarIcon, goBackBottombarIcon, boundingFrameOriginX, boundingFrameoriginY,
    /// boundingFrameWidth, boundingFrameHeight, gallery, tab, tool, map, game)`, `PK(slave, gallery, tool, tab, map, game)`,
    /// `FK(slave, gallery, tool, tab, map, game) → VISUAL_MEDIA(name, gallery, tool, tab, map, game)`.
    public static let imageVariant = Model(Tables.imageVariant)
        .field(Columns.master)
        .field(Columns.slave)
        .field(Columns.variant)
        .field(Columns.bottomBarIcon)
        .field(Columns.goBackBottomBarIcon)
        .field(Columns.boundingFrameOriginX)
        .field(Columns.boundingFrameOriginY)
        .field(Columns.boundingFrameWidth)
        .field(Columns.boundingFrameHeight)
        .field(Columns.gallery)
        .field(Columns.tab)
        .field(Columns.tool)
        .field(Columns.map)
        .field(Columns.game)
        .primaryKey(Columns.slave, Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game)
        .foreignKey("image_variant_slave_fk", [Columns.slave, Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game], references: Tables.visualMedia, [Columns.name, Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `OUTLINE(resourceName, colorHex, isActive, opacity, boundingBoxOriginX, boundingBoxOriginY, boundingBoxWidth, boundingBoxHeight,
    /// image, gallery, tab, tool, map, game)`, `PK(image, gallery, tab, tool, map, game)`,
    /// `FK(image, gallery, tab, tool, map, game) → VISUAL_MEDIA(name, gallery, tab, tool, map, game)`, every real in `[0, 1]`.
    public static let outline = Model(Tables.outline)
        .field(Columns.resourceName)
        .field(Columns.colorHex)
        .field(Columns.isActive)
        .field(Columns.opacity)
        .field(Columns.boundingBoxOriginX)
        .field(Columns.boundingBoxOriginY)
        .field(Columns.boundingBoxWidth)
        .field(Columns.boundingBoxHeight)
        .field(Columns.image)
        .field(Columns.gallery)
        .field(Columns.tab)
        .field(Columns.tool)
        .field(Columns.map)
        .field(Columns.game)
        .primaryKey(Columns.image, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game)
        .check("outline_opacity_in_unit", (0.0...1.0) ~= Columns.opacity)
        .check("outline_bbox_origin_x_in_unit", (0.0...1.0) ~= Columns.boundingBoxOriginX)
        .check("outline_bbox_origin_y_in_unit", (0.0...1.0) ~= Columns.boundingBoxOriginY)
        .check("outline_bbox_width_in_unit", (0.0...1.0) ~= Columns.boundingBoxWidth)
        .check("outline_bbox_height_in_unit", (0.0...1.0) ~= Columns.boundingBoxHeight)
        .foreignKey("outline_image_fk", [Columns.image, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game], references: Tables.visualMedia, [Columns.name, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `BOUNDING_CIRCLE(colorHex, isActive, opacity, idleDiameter, normalizedCenterX, normalizedCenterY, image, gallery, tab, tool, map, game)`,
    /// `PK(image, gallery, tab, tool, map, game)`, `FK(image, gallery, tool, tab, map, game) → VISUAL_MEDIA(name, gallery, tool, tab, map, game)`,
    /// `opacity` in `[0, 1]`.
    public static let boundingCircle = Model(Tables.boundingCircle)
        .field(Columns.colorHex)
        .field(Columns.isActive)
        .field(Columns.opacity)
        .field(Columns.idleDiameter)
        .field(Columns.normalizedCenterX)
        .field(Columns.normalizedCenterY)
        .field(Columns.image)
        .field(Columns.gallery)
        .field(Columns.tab)
        .field(Columns.tool)
        .field(Columns.map)
        .field(Columns.game)
        .primaryKey(Columns.image, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game)
        .check("bounding_circle_opacity_in_unit", (0.0...1.0) ~= Columns.opacity)
        .foreignKey("bounding_circle_image_fk", [Columns.image, Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game], references: Tables.visualMedia, [Columns.name, Columns.gallery, Columns.tool, Columns.tab, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// `LABEL(label, isActive, icon, assetsImageName, textColorHex, backgroundColorHex, opacity, maxAABBOriginX, maxAABBOriginY, maxAABBWidth,
    /// maxAABBHeight, image, gallery, tab, tool, map, game)`, `PK(label, image, gallery, tab, tool, map, game)`,
    /// `FK(image, gallery, tab, tool, map, game) → VISUAL_MEDIA(name, gallery, tab, tool, map, game)`, `opacity` in `[0, 1]`.
    public static let label = Model(Tables.label)
        .field(Columns.label)
        .field(Columns.isActive)
        .field(Columns.labelIcon)
        .field(Columns.nullableAssetsImageName)
        .field(Columns.textColorHex)
        .field(Columns.backgroundColorHex)
        .field(Columns.opacity)
        .field(Columns.maxAABBOriginX)
        .field(Columns.maxAABBOriginY)
        .field(Columns.maxAABBWidth)
        .field(Columns.maxAABBHeight)
        .field(Columns.image)
        .field(Columns.gallery)
        .field(Columns.tab)
        .field(Columns.tool)
        .field(Columns.map)
        .field(Columns.game)
        .primaryKey(Columns.label, Columns.image, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game)
        .check("label_opacity_in_unit", (0.0...1.0) ~= Columns.opacity)
        .foreignKey("label_image_fk", [Columns.image, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game], references: Tables.visualMedia, [Columns.name, Columns.gallery, Columns.tab, Columns.tool, Columns.map, Columns.game], onUpdate: .cascade, onDelete: .cascade)

    /// Every model, in the order `ZTronDataModel` creates the tables: each after the tables it references.
    public static let models: [Model] = [
        studio, game, map, tab, tool,
        gallery, hasSubgallery, gallerySearchToken, visualMedia,
        imageVariant, outline, boundingCircle, label, hasSubmap,
    ]
}
