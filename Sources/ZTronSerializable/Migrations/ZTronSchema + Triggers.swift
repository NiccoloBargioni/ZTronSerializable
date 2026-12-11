import Foundation
import SQLite
import ZTronMigrations

extension ZTronSchema {
    /// A trigger of the current schema, as the arguments of SQLite.swift's `Table.createTrigger`: its name, the table
    /// it fires on, when it fires, its body, and the tables its body reads or writes.
    public struct Trigger: Sendable {
        public let name: String
        public let table: Table
        public let timing: TriggerTiming
        public let event: TriggerEvent
        public let condition: SQLite.Expression<Bool?>?
        public let body: [any TriggerStatement]
        public let dependsOn: [Table]

        init(
            _ name: String,
            on table: Table,
            _ timing: TriggerTiming,
            _ event: TriggerEvent,
            when condition: (some TriggerCondition)? = SQLite.Expression<Bool?>?.none,
            dependsOn: [Table],
            @TriggerBodyBuilder body: () -> [any TriggerStatement]
        ) {
            self.name = name
            self.table = table
            self.timing = timing
            self.event = event
            self.condition = condition?.whenCondition
            self.body = body()
            self.dependsOn = dependsOn
        }

        /// The `CREATE TRIGGER` statement, as `Table.createTrigger` builds it.
        public var sql: String {
            guard let condition = self.condition else {
                return self.table.createTrigger(self.name, self.timing, self.event) { self.body }
            }
            return self.table.createTrigger(self.name, self.timing, self.event, when: condition) { self.body }
        }
    }

    /// Every trigger, in the order `ZTronDataModel` creates them. The bodies are built with the same SQLite.swift
    /// calls `ZTronDataModel` uses, so a trigger created from here reads the same as one created by `DBMS.make()`.
    public static let triggers: [Trigger] = [
        // HAS_SUBGALLERY
        Triggers.masterReferentialIntegritySubgallery,
        Triggers.cascadeMasterDeleteFromGallery,
        Triggers.cascadeMasterRenameFromGallery,
        Triggers.forbidMasterContainingImages,
        // VISUAL_MEDIA
        Triggers.forbidAttachingImageToMaster,
        Triggers.cascadeMasterDeleteFromImage,
        Triggers.cascadeMasterRenameFromImage,
        Triggers.forbidEmptyExtensionForVideo,
        // IMAGE_VARIANT
        Triggers.masterReferentialIntegrityImageVariant,
        Triggers.imageVariantBoundingFrameNullityValidation,
        // OUTLINE
        Triggers.forbidOutlineOnVideo,
        // BOUNDING_CIRCLE
        Triggers.boundingCircleNotNullConstraint,
        Triggers.forbidBoundingCircleOnVideo,
        // LABEL
        Triggers.labelNotNullConstraints,
        Triggers.forbidLabelOnVideo,
    ]


    /// The names of the triggers that `SchemaMigrator` version 1 of `ZTronDataModel` dropped and recreated, which
    /// `0002_schema_version_1_fixes` does again. See `SchemaVersion1Fixes`.
    internal static let triggersReplacedByVersion1: [String] = [
        "forbid_label_on_video",
        "forbid_outline_on_video",
        "forbid_bounding_circle_on_video",
        "cascade_master_delete_from_gallery",
        "cascade_master_delete_from_image",
        "forbid_attaching_image_to_master",
        "forbid_master_containing_images",
        "cascade_master_rename_from_gallery",
        "cascade_master_rename_from_image",
    ]


    /// The triggers, ported one to one from `ZTronDataModel/Sources/ZTronDataModel/Tables/Triggers`.
    /// Keep the operands in the same order as there: the convergence test compares the statements textually.
    internal enum Triggers {
        private typealias C = Columns

        // MARK: HAS_SUBGALLERY

        /// Before an insert on `HAS_SUBGALLERY`, the master must already be in `GALLERY`, under the same tool, tab,
        /// map and game.
        static let masterReferentialIntegritySubgallery: Trigger = {
            let isMaster = C.name == NEW[C.master]
            let sameTool = C.tool == NEW[C.tool]
            let sameTab = C.tab == NEW[C.tab]
            let sameMap = C.map == NEW[C.map]
            let sameGame = C.game == NEW[C.game]

            let masterExists = Tables.gallery
                .filter(isMaster && sameTool && sameTab && sameMap && sameGame)
                .exists

            return Trigger(
                "master_referential_integrity_subgallery",
                on: Tables.hasSubgallery,
                .before,
                .insert,
                dependsOn: [Tables.gallery]
            ) {
                caseWhen(
                    !masterExists.condition,
                    then: raise(.abort, "Attempted to add a new Subgallery before inserting master into Gallery")
                ).end
            }
        }()

        /// After a delete on `GALLERY`, removes the slaves of the deleted gallery from `GALLERY` (the trigger fires
        /// again for each, with `recursive_triggers` on) and the relationship between the deleted gallery and its
        /// master from `HAS_SUBGALLERY`.
        static let cascadeMasterDeleteFromGallery: Trigger = {
            let galleries = Tables.gallery
            let subgalleries = Tables.hasSubgallery

            let masterIsDeleted = C.master == OLD[C.name]
            let toolIsDeleted = C.tool == OLD[C.tool]
            let tabIsDeleted = C.tab == OLD[C.tab]
            let mapIsDeleted = C.map == OLD[C.map]
            let gameIsDeleted = C.game == OLD[C.game]

            // The slaves of the deleted gallery, as (name, tool, tab, map, game) keys of GALLERY.
            let slavesOfDeletedGallery = subgalleries
                .select(C.slave, C.tool, C.tab, C.map, C.game)
                .filter(masterIsDeleted && toolIsDeleted && tabIsDeleted && mapIsDeleted && gameIsDeleted)

            let galleryKey = RowValue(C.name, C.tool, C.tab, C.map, C.game)

            let slaveIsDeleted = C.slave == OLD[C.name]
            let isRelationshipWithItsMaster = slaveIsDeleted && toolIsDeleted && tabIsDeleted && mapIsDeleted && gameIsDeleted

            return Trigger(
                "cascade_master_delete_from_gallery",
                on: galleries,
                .after,
                .delete,
                dependsOn: [Tables.hasSubgallery]
            ) {
                // Remove all the slaves of the deleted gallery from GALLERY
                galleries.filter(galleryKey.in(slavesOfDeletedGallery)).delete()

                // Remove the relationship between the deleted gallery and its master, if exists
                subgalleries.filter(isRelationshipWithItsMaster).delete()
            }
        }()

        /// After the name of a gallery changes, the `HAS_SUBGALLERY` rows that name it as their master follow it.
        static let cascadeMasterRenameFromGallery: Trigger = {
            let masterIsRenamed = C.master == OLD[C.name] &&
                C.tool == OLD[C.tool] &&
                C.tab == OLD[C.tab] &&
                C.map == OLD[C.map] &&
                C.game == OLD[C.game]

            return Trigger(
                "cascade_master_rename_from_gallery",
                on: Tables.gallery,
                .after,
                .update(of: [C.name]),
                when: OLD[C.name] != NEW[C.name],
                dependsOn: [Tables.hasSubgallery]
            ) {
                Tables.hasSubgallery.filter(masterIsRenamed).update(C.master <- NEW[C.name])
            }
        }()

        /// Before an insert on `HAS_SUBGALLERY`, the master must not have any visual media.
        static let forbidMasterContainingImages: Trigger = {
            let I = Tables.visualMedia.alias("I")

            let masterHasMedia = I
                .filter(
                    I[C.gallery] == NEW[C.master] &&
                    I[C.tool] == NEW[C.tool] &&
                    I[C.tab] == NEW[C.tab] &&
                    I[C.map] == NEW[C.map] &&
                    I[C.game] == NEW[C.game]
                )
                .exists

            return Trigger(
                "forbid_master_containing_images",
                on: Tables.hasSubgallery,
                .before,
                .insert,
                dependsOn: [Tables.visualMedia]
            ) {
                caseWhen(
                    masterHasMedia.condition,
                    then: raise(
                        .abort,
                        "Attempting to create a relationship between two galleries where the master has at least one associated image, on insert on table HAS_SUBGALLERY"
                    )
                ).end
            }
        }()

        // MARK: VISUAL_MEDIA

        /// Before an insert on `VISUAL_MEDIA`, the gallery of the new row must not be the master of any subgallery
        /// under the same tool, tab, map and game.
        static let forbidAttachingImageToMaster: Trigger = {
            let S = Tables.hasSubgallery.alias("S")

            let galleryIsMaster = S
                .filter(
                    S[C.master] == NEW[C.gallery] &&
                    S[C.tool] == NEW[C.tool] &&
                    S[C.tab] == NEW[C.tab] &&
                    S[C.map] == NEW[C.map] &&
                    S[C.game] == NEW[C.game]
                )
                .exists

            return Trigger(
                "forbid_attaching_image_to_master",
                on: Tables.visualMedia,
                .before,
                .insert,
                dependsOn: [Tables.hasSubgallery]
            ) {
                caseWhen(
                    galleryIsMaster.condition,
                    then: raise(.abort, "Attempting to attach an image to a master gallery, on insert on table VISUAL_MEDIA")
                ).end
            }
        }()

        /// After a delete on `VISUAL_MEDIA`, removes the slaves of the deleted media from `VISUAL_MEDIA` (recursively)
        /// and the relationship between the deleted media and its master from `IMAGE_VARIANT`.
        static let cascadeMasterDeleteFromImage: Trigger = {
            let images = Tables.visualMedia
            let variants = Tables.imageVariant

            let masterIsDeleted = C.master == OLD[C.name]
            let galleryIsDeleted = C.gallery == OLD[C.gallery]
            let toolIsDeleted = C.tool == OLD[C.tool]
            let tabIsDeleted = C.tab == OLD[C.tab]
            let mapIsDeleted = C.map == OLD[C.map]
            let gameIsDeleted = C.game == OLD[C.game]

            // The slaves of the deleted image, as (name, gallery, tool, tab, map, game) keys of VISUAL_MEDIA.
            let slavesOfDeletedImage = variants
                .select(C.slave, C.gallery, C.tool, C.tab, C.map, C.game)
                .filter(masterIsDeleted && galleryIsDeleted && toolIsDeleted && tabIsDeleted && mapIsDeleted && gameIsDeleted)

            let imageKey = RowValue(C.name, C.gallery, C.tool, C.tab, C.map, C.game)

            let slaveIsDeleted = C.slave == OLD[C.name]
            let isRelationshipWithItsMaster = slaveIsDeleted && galleryIsDeleted && toolIsDeleted &&
                tabIsDeleted && mapIsDeleted && gameIsDeleted

            return Trigger(
                "cascade_master_delete_from_image",
                on: images,
                .after,
                .delete,
                dependsOn: [Tables.imageVariant]
            ) {
                // Remove all the slaves of the deleted image from VISUAL_MEDIA
                images.filter(imageKey.in(slavesOfDeletedImage)).delete()

                // Remove the relationship between the deleted image and its master, if exists
                variants.filter(isRelationshipWithItsMaster).delete()
            }
        }()

        /// After the name of a visual media changes, the `IMAGE_VARIANT` rows that name it as their master follow it.
        static let cascadeMasterRenameFromImage: Trigger = {
            let masterIsRenamed = C.master == OLD[C.name] &&
                C.gallery == OLD[C.gallery] &&
                C.tool == OLD[C.tool] &&
                C.tab == OLD[C.tab] &&
                C.map == OLD[C.map] &&
                C.game == OLD[C.game]

            return Trigger(
                "cascade_master_rename_from_image",
                on: Tables.visualMedia,
                .after,
                .update(of: [C.name]),
                when: OLD[C.name] != NEW[C.name],
                dependsOn: [Tables.imageVariant]
            ) {
                Tables.imageVariant.filter(masterIsRenamed).update(C.master <- NEW[C.name])
            }
        }()

        /// Before an insert on `VISUAL_MEDIA`, a video must have an extension and an image must not have one.
        static let forbidEmptyExtensionForVideo: Trigger = {
            let type = NEW[C.type]
            let fileExtension = NEW[C.extension]

            let isVideoWithoutExtension = type == "video" && fileExtension == nil
            let isImageWithExtension = type == "image" && fileExtension != nil

            return Trigger(
                "forbid_empty_extension_for_video",
                on: Tables.visualMedia,
                .before,
                .insert,
                when: isVideoWithoutExtension || isImageWithExtension,
                dependsOn: []
            ) {
                raise(.abort, "videos must have nonempty extension, image must not provide an extension.")
            }
        }()

        // MARK: IMAGE_VARIANT

        /// Before an insert on `IMAGE_VARIANT`, the master must already be in `VISUAL_MEDIA`, under the same gallery,
        /// tool, tab, map and game.
        static let masterReferentialIntegrityImageVariant: Trigger = {
            let isMaster = C.name == NEW[C.master]
            let sameGallery = C.gallery == NEW[C.gallery]
            let sameTool = C.tool == NEW[C.tool]
            let sameTab = C.tab == NEW[C.tab]
            let sameMap = C.map == NEW[C.map]
            let sameGame = C.game == NEW[C.game]

            let masterExists = Tables.visualMedia
                .filter(isMaster && sameGallery && sameTool && sameTab && sameMap && sameGame)
                .exists

            return Trigger(
                "master_referential_integrity_image_variant",
                on: Tables.imageVariant,
                .before,
                .insert,
                dependsOn: [Tables.visualMedia]
            ) {
                caseWhen(
                    !masterExists.condition,
                    then: raise(.abort, "Attempted to add a new image variant before inserting master into VISUAL_MEDIA")
                ).end
            }
        }()

        /// Before an insert on `IMAGE_VARIANT`, the bounding frame attributes must either be all `NULL`, or all
        /// `NOT NULL` with width and height in `[0, 1]`.
        static let imageVariantBoundingFrameNullityValidation: Trigger = {
            let originX = NEW[C.boundingFrameOriginX]
            let originY = NEW[C.boundingFrameOriginY]
            let width = NEW[C.boundingFrameWidth]
            let height = NEW[C.boundingFrameHeight]

            let allNull = originX == nil && originY == nil && width == nil && height == nil
            let allNotNull = originX != nil && originY != nil && width != nil && height != nil
            let sizeInRange = (0.0...1.0) ~= width && (0.0...1.0) ~= height

            return Trigger(
                "image_variant_bounding_frame_nullity_validation",
                on: Tables.imageVariant,
                .before,
                .insert,
                dependsOn: []
            ) {
                caseWhen(
                    !(allNull || (allNotNull && sizeInRange)),
                    then: raise(
                        .abort,
                        "bounding frame attributes must be either all NULL or all NOT NULL when inserting on table IMAGE_VARIANT"
                    )
                ).end
            }
        }()

        // MARK: Overlays

        /// Before an insert on `OUTLINE`, the visual media the new row references must be an image.
        static let forbidOutlineOnVideo: Trigger = {
            return Trigger(
                "forbid_outline_on_video",
                on: Tables.outline,
                .before,
                .insert,
                when: Self.mediaTypeOfNewImage != "image",
                dependsOn: [Tables.visualMedia]
            ) {
                raise(.abort, "cannot attach an outline to a video")
            }
        }()

        /// Before an insert on `BOUNDING_CIRCLE`, the normalized center coordinates must either be all `NULL`, or all
        /// `NOT NULL` and in `[0, 1]`.
        static let boundingCircleNotNullConstraint: Trigger = {
            let centerX = NEW[C.normalizedCenterX]
            let centerY = NEW[C.normalizedCenterY]

            let allNull = centerX == nil && centerY == nil
            let allNotNull = centerX != nil && centerY != nil
            let allInRange = (0.0...1.0) ~= centerX && (0.0...1.0) ~= centerY

            return Trigger(
                "bounding_circle_not_null_constraint",
                on: Tables.boundingCircle,
                .before,
                .insert,
                dependsOn: []
            ) {
                caseWhen(
                    !(allNull || (allNotNull && allInRange)),
                    then: raise(
                        .abort,
                        "\(C.normalizedCenterX.template) and \(C.normalizedCenterY.template) must either be all NULL or all NOT NULL when inserting on table BOUNDING_CIRCLE"
                    )
                ).end
            }
        }()

        /// Before an insert on `BOUNDING_CIRCLE`, the visual media the new row references must be an image.
        static let forbidBoundingCircleOnVideo: Trigger = {
            return Trigger(
                "forbid_bounding_circle_on_video",
                on: Tables.boundingCircle,
                .before,
                .insert,
                when: Self.mediaTypeOfNewImage != "image",
                dependsOn: [Tables.visualMedia]
            ) {
                raise(.abort, "cannot attach a bounding circle to a video")
            }
        }()

        /// Before an insert on `LABEL`, the max AABB attributes must either be all `NULL`, or all `NOT NULL` and in `[0, 1]`.
        static let labelNotNullConstraints: Trigger = {
            let originX = NEW[C.maxAABBOriginX]
            let originY = NEW[C.maxAABBOriginY]
            let width = NEW[C.maxAABBWidth]
            let height = NEW[C.maxAABBHeight]

            let allNull = originX == nil && originY == nil && width == nil && height == nil
            let allNotNull = originX != nil && originY != nil && width != nil && height != nil
            let originInRange = (0.0...1.0) ~= originX && (0.0...1.0) ~= originY
            let sizeInRange = (0.0...1.0) ~= width && (0.0...1.0) ~= height

            return Trigger(
                "label_not_null_constraints",
                on: Tables.label,
                .before,
                .insert,
                dependsOn: []
            ) {
                caseWhen(
                    !(allNull || (allNotNull && originInRange && sizeInRange)),
                    then: raise(
                        .abort,
                        "\(C.maxAABBOriginX.template),\(C.maxAABBOriginY.template), \(C.maxAABBWidth.template) and \(C.maxAABBHeight.template) must either be all NULL or all NOT NULL when inserting on table LABEL"
                    )
                ).end
            }
        }()

        /// Before an insert on `LABEL`, the visual media the new row references must be an image.
        static let forbidLabelOnVideo: Trigger = {
            return Trigger(
                "forbid_label_on_video",
                on: Tables.label,
                .before,
                .insert,
                when: Self.mediaTypeOfNewImage != "image",
                dependsOn: [Tables.visualMedia]
            ) {
                raise(.abort, "cannot attach a label to a video")
            }
        }()

        /// `(SELECT type FROM VISUAL_MEDIA WHERE <the media NEW references>)`: the type of the visual media an overlay
        /// row is being attached to, or `NULL` when there is none (the foreign key refuses the row then).
        private static let mediaTypeOfNewImage: SQLite.Expression<String?> = {
            let media = Tables.visualMedia

            let isNewImage = media[C.name] == NEW[C.image] &&
                media[C.gallery] == NEW[C.gallery] &&
                media[C.tool] == NEW[C.tool] &&
                media[C.tab] == NEW[C.tab] &&
                media[C.map] == NEW[C.map] &&
                media[C.game] == NEW[C.game]

            return media
                .select(media[C.type])
                .filter(isNewImage)
                .asScalarSubquery
        }()
    }
}
