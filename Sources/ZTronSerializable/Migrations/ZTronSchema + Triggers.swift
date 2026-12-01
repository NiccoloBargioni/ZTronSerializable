import Foundation
import SQLite

extension ZTronSchema {
    /// A trigger of the current schema: its name, the model it fires on, its `CREATE TRIGGER` statement and the
    /// models its body reads or writes.
    public struct Trigger: Sendable, Hashable {
        public let name: String
        public let model: String
        public let sql: String
        public let dependsOn: [String]
    }

    /// Every trigger, in the order `ZTronDataModel` creates them. The bodies are built with the same SQLite.swift
    /// calls `ZTronDataModel` uses, so a trigger created from here reads the same as one created by `DBMS.make()`.
    public static let triggers: [Trigger] = [
        // HAS_SUBGALLERY
        Trigger(name: "master_referential_integrity_subgallery", model: "HasSubgallery", sql: Triggers.masterReferentialIntegritySubgallery, dependsOn: ["Gallery"]),
        Trigger(name: "cascade_master_delete_from_gallery", model: "Gallery", sql: Triggers.cascadeMasterDeleteFromGallery, dependsOn: ["HasSubgallery"]),
        Trigger(name: "cascade_master_rename_from_gallery", model: "Gallery", sql: Triggers.cascadeMasterRenameFromGallery, dependsOn: ["HasSubgallery"]),
        Trigger(name: "forbid_master_containing_images", model: "HasSubgallery", sql: Triggers.forbidMasterContainingImages, dependsOn: ["VisualMedia"]),
        // VISUAL_MEDIA
        Trigger(name: "forbid_attaching_image_to_master", model: "VisualMedia", sql: Triggers.forbidAttachingImageToMaster, dependsOn: ["HasSubgallery"]),
        Trigger(name: "cascade_master_delete_from_image", model: "VisualMedia", sql: Triggers.cascadeMasterDeleteFromImage, dependsOn: ["ImageVariant"]),
        Trigger(name: "cascade_master_rename_from_image", model: "VisualMedia", sql: Triggers.cascadeMasterRenameFromImage, dependsOn: ["ImageVariant"]),
        Trigger(name: "forbid_empty_extension_for_video", model: "VisualMedia", sql: Triggers.forbidEmptyExtensionForVideo, dependsOn: []),
        // IMAGE_VARIANT
        Trigger(name: "master_referential_integrity_image_variant", model: "ImageVariant", sql: Triggers.masterReferentialIntegrityImageVariant, dependsOn: ["VisualMedia"]),
        Trigger(name: "image_variant_bounding_frame_nullity_validation", model: "ImageVariant", sql: Triggers.imageVariantBoundingFrameNullityValidation, dependsOn: []),
        // OUTLINE
        Trigger(name: "forbid_outline_on_video", model: "Outline", sql: Triggers.forbidOutlineOnVideo, dependsOn: ["VisualMedia"]),
        // BOUNDING_CIRCLE
        Trigger(name: "bounding_circle_not_null_constraint", model: "BoundingCircle", sql: Triggers.boundingCircleNotNullConstraint, dependsOn: []),
        Trigger(name: "forbid_bounding_circle_on_video", model: "BoundingCircle", sql: Triggers.forbidBoundingCircleOnVideo, dependsOn: ["VisualMedia"]),
        // LABEL
        Trigger(name: "label_not_null_constraints", model: "Label", sql: Triggers.labelNotNullConstraints, dependsOn: []),
        Trigger(name: "forbid_label_on_video", model: "Label", sql: Triggers.forbidLabelOnVideo, dependsOn: ["VisualMedia"]),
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


    /// The `CREATE TRIGGER` statements, ported one to one from `ZTronDataModel/Sources/ZTronDataModel/Tables/Triggers`.
    /// Keep the operands in the same order as there: the convergence test compares the statements textually.
    internal enum Triggers {
        private typealias C = Columns

        // MARK: HAS_SUBGALLERY

        /// Before an insert on `HAS_SUBGALLERY`, the master must already be in `GALLERY`, under the same tool, tab,
        /// map and game.
        static let masterReferentialIntegritySubgallery: String = {
            let isMaster = C.name == NEW[C.master]
            let sameTool = C.tool == NEW[C.tool]
            let sameTab = C.tab == NEW[C.tab]
            let sameMap = C.map == NEW[C.map]
            let sameGame = C.game == NEW[C.game]

            let masterExists = Tables.gallery
                .filter(isMaster && sameTool && sameTab && sameMap && sameGame)
                .exists

            return Tables.hasSubgallery.createTrigger(
                "master_referential_integrity_subgallery",
                .before,
                .insert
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
        static let cascadeMasterDeleteFromGallery: String = {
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

            return galleries.createTrigger(
                "cascade_master_delete_from_gallery",
                .after,
                .delete
            ) {
                // Remove all the slaves of the deleted gallery from GALLERY
                galleries.filter(galleryKey.in(slavesOfDeletedGallery)).delete()

                // Remove the relationship between the deleted gallery and its master, if exists
                subgalleries.filter(isRelationshipWithItsMaster).delete()
            }
        }()

        /// After the name of a gallery changes, the `HAS_SUBGALLERY` rows that name it as their master follow it.
        static let cascadeMasterRenameFromGallery: String = {
            let masterIsRenamed = C.master == OLD[C.name] &&
                C.tool == OLD[C.tool] &&
                C.tab == OLD[C.tab] &&
                C.map == OLD[C.map] &&
                C.game == OLD[C.game]

            return Tables.gallery.createTrigger(
                "cascade_master_rename_from_gallery",
                .after,
                .update(of: [C.name]),
                when: OLD[C.name] != NEW[C.name]
            ) {
                Tables.hasSubgallery.filter(masterIsRenamed).update(C.master <- NEW[C.name])
            }
        }()

        /// Before an insert on `HAS_SUBGALLERY`, the master must not have any visual media.
        static let forbidMasterContainingImages: String = {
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

            return Tables.hasSubgallery.createTrigger(
                "forbid_master_containing_images",
                .before,
                .insert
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
        static let forbidAttachingImageToMaster: String = {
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

            return Tables.visualMedia.createTrigger(
                "forbid_attaching_image_to_master",
                .before,
                .insert
            ) {
                caseWhen(
                    galleryIsMaster.condition,
                    then: raise(.abort, "Attempting to attach an image to a master gallery, on insert on table VISUAL_MEDIA")
                ).end
            }
        }()

        /// After a delete on `VISUAL_MEDIA`, removes the slaves of the deleted media from `VISUAL_MEDIA` (recursively)
        /// and the relationship between the deleted media and its master from `IMAGE_VARIANT`.
        static let cascadeMasterDeleteFromImage: String = {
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

            return images.createTrigger(
                "cascade_master_delete_from_image",
                .after,
                .delete
            ) {
                // Remove all the slaves of the deleted image from VISUAL_MEDIA
                images.filter(imageKey.in(slavesOfDeletedImage)).delete()

                // Remove the relationship between the deleted image and its master, if exists
                variants.filter(isRelationshipWithItsMaster).delete()
            }
        }()

        /// After the name of a visual media changes, the `IMAGE_VARIANT` rows that name it as their master follow it.
        static let cascadeMasterRenameFromImage: String = {
            let masterIsRenamed = C.master == OLD[C.name] &&
                C.gallery == OLD[C.gallery] &&
                C.tool == OLD[C.tool] &&
                C.tab == OLD[C.tab] &&
                C.map == OLD[C.map] &&
                C.game == OLD[C.game]

            return Tables.visualMedia.createTrigger(
                "cascade_master_rename_from_image",
                .after,
                .update(of: [C.name]),
                when: OLD[C.name] != NEW[C.name]
            ) {
                Tables.imageVariant.filter(masterIsRenamed).update(C.master <- NEW[C.name])
            }
        }()

        /// Before an insert on `VISUAL_MEDIA`, a video must have an extension and an image must not have one.
        static let forbidEmptyExtensionForVideo: String = {
            let type = NEW[C.type]
            let fileExtension = NEW[C.extension]

            let isVideoWithoutExtension = type == "video" && fileExtension == nil
            let isImageWithExtension = type == "image" && fileExtension != nil

            return Tables.visualMedia.createTrigger(
                "forbid_empty_extension_for_video",
                .before,
                .insert,
                when: isVideoWithoutExtension || isImageWithExtension
            ) {
                raise(.abort, "videos must have nonempty extension, image must not provide an extension.")
            }
        }()

        // MARK: IMAGE_VARIANT

        /// Before an insert on `IMAGE_VARIANT`, the master must already be in `VISUAL_MEDIA`, under the same gallery,
        /// tool, tab, map and game.
        static let masterReferentialIntegrityImageVariant: String = {
            let isMaster = C.name == NEW[C.master]
            let sameGallery = C.gallery == NEW[C.gallery]
            let sameTool = C.tool == NEW[C.tool]
            let sameTab = C.tab == NEW[C.tab]
            let sameMap = C.map == NEW[C.map]
            let sameGame = C.game == NEW[C.game]

            let masterExists = Tables.visualMedia
                .filter(isMaster && sameGallery && sameTool && sameTab && sameMap && sameGame)
                .exists

            return Tables.imageVariant.createTrigger(
                "master_referential_integrity_image_variant",
                .before,
                .insert
            ) {
                caseWhen(
                    !masterExists.condition,
                    then: raise(.abort, "Attempted to add a new image variant before inserting master into VISUAL_MEDIA")
                ).end
            }
        }()

        /// Before an insert on `IMAGE_VARIANT`, the bounding frame attributes must either be all `NULL`, or all
        /// `NOT NULL` with width and height in `[0, 1]`.
        static let imageVariantBoundingFrameNullityValidation: String = {
            let originX = NEW[C.boundingFrameOriginX]
            let originY = NEW[C.boundingFrameOriginY]
            let width = NEW[C.boundingFrameWidth]
            let height = NEW[C.boundingFrameHeight]

            let allNull = originX == nil && originY == nil && width == nil && height == nil
            let allNotNull = originX != nil && originY != nil && width != nil && height != nil
            let sizeInRange = (0.0...1.0) ~= width && (0.0...1.0) ~= height

            return Tables.imageVariant.createTrigger(
                "image_variant_bounding_frame_nullity_validation",
                .before,
                .insert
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
        static let forbidOutlineOnVideo: String = {
            return Tables.outline.createTrigger(
                "forbid_outline_on_video",
                .before,
                .insert,
                when: Self.mediaTypeOfNewImage != "image"
            ) {
                raise(.abort, "cannot attach an outline to a video")
            }
        }()

        /// Before an insert on `BOUNDING_CIRCLE`, the normalized center coordinates must either be all `NULL`, or all
        /// `NOT NULL` and in `[0, 1]`.
        static let boundingCircleNotNullConstraint: String = {
            let centerX = NEW[C.normalizedCenterX]
            let centerY = NEW[C.normalizedCenterY]

            let allNull = centerX == nil && centerY == nil
            let allNotNull = centerX != nil && centerY != nil
            let allInRange = (0.0...1.0) ~= centerX && (0.0...1.0) ~= centerY

            return Tables.boundingCircle.createTrigger(
                "bounding_circle_not_null_constraint",
                .before,
                .insert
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
        static let forbidBoundingCircleOnVideo: String = {
            return Tables.boundingCircle.createTrigger(
                "forbid_bounding_circle_on_video",
                .before,
                .insert,
                when: Self.mediaTypeOfNewImage != "image"
            ) {
                raise(.abort, "cannot attach a bounding circle to a video")
            }
        }()

        /// Before an insert on `LABEL`, the max AABB attributes must either be all `NULL`, or all `NOT NULL` and in `[0, 1]`.
        static let labelNotNullConstraints: String = {
            let originX = NEW[C.maxAABBOriginX]
            let originY = NEW[C.maxAABBOriginY]
            let width = NEW[C.maxAABBWidth]
            let height = NEW[C.maxAABBHeight]

            let allNull = originX == nil && originY == nil && width == nil && height == nil
            let allNotNull = originX != nil && originY != nil && width != nil && height != nil
            let originInRange = (0.0...1.0) ~= originX && (0.0...1.0) ~= originY
            let sizeInRange = (0.0...1.0) ~= width && (0.0...1.0) ~= height

            return Tables.label.createTrigger(
                "label_not_null_constraints",
                .before,
                .insert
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
        static let forbidLabelOnVideo: String = {
            return Tables.label.createTrigger(
                "forbid_label_on_video",
                .before,
                .insert,
                when: Self.mediaTypeOfNewImage != "image"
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
