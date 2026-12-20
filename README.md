# Usage

A typical use case for this library is to write on a database images, their variants and overlays, galleries, their subgalleries, the images they contain and their search tokens,
in a controlled fashion. This library enforces the soft constraints expressed in [ZTronDataModel](https://github.com/NiccoloBargioni/ZTronDataModel) under Sources > ZTronDataModel > Tables. 

The serialization, from the perspective of the client of this code, follows a bottom-up approach: images (and their properties) exist first, then galleries of images. The suggested approach
is to serialize (ie invoke `write(to db: Connection)` or `writeIfNotExists(to db: Connection)`) only on objects of type `SerializableGalleryRouter`, instead of manually serialize individual elements.

Each gallery is a `ZTronRouter<Empty, SerializableImageNode, SerializableImageNode.NavigationParameters>` in the sense of [ZTronRouter](https://github.com/NiccoloBargioni/ZTronRouter). You programmatically create a new gallery instantiating an object of this type (initially empty and pointed to `[">"]` by default). 
You can add an image to this gallery by invoking 

```
let gallery = ZTronRouter<Empty, SerializableImageNode, SerializableImageNode.NavigationParameters>()

gallery.register(
  SerializableImageNode(
        name: "the name of the image in assets.xcassets",
        description: "The ID of the LocalizedStringKeys in localized files",
        position: The incremental position of the image in the gallery,
        searchLabel: "can use this field to specify a different string to use during search instead of description. Can be nil",
        overlays: = [] // [any SerializableOverlayNode], all the available overlays for an image
  ),
  at: ["this should be a valid image name"] 
)
```

Then when all the gallery are loaded with all the images they needs to contain, you can create a `SerializableGalleryRouter` object, whose responsibility is to 
automate serialization of a collection of galleries and their images. This still works when there's a single gallery to serialize, so that edge case should still be handled this way.

An example code of how to type it the following: 

```
let galleriesRouter: SerializableGalleryRouter = SerializableGalleryRouter()

// make some gallery and fill it with its images as described above.

galleriesRouter.register(someGallery, at: ["name of the gallery1 on db"])
// register other galleries if needed

do {
        try DBMS.transaction(#function) { dbConnection in
            
            let galleryFK = SerializableGalleryForeignKeys(
                tool: "tool name on db",
                tab: "tab name on db",
                map: "map name on db",
                game: "game name on db"
            )
            
            try galleriesRouter.writeIfNotExists(db: dbConnection, with: galleryFK, propagate: true)
            
            return .commit
        }
    } catch {
        fatalError(error.localizedDescription)
    }
```

When `propagate` is set to `true`, the node is recursively written on the database, therefore all of its images, and variants, are serialized. `writeIfNotExists` first checks if the content to serialize was already written on the db,
and desists to serialize if so, avoiding attempts to write records with the same primary key (which results in an exception), at the cost of more complexity. 


## Products

The package offers two libraries; depend on the one you need:

| Product | Contents |
| --- | --- |
| `ZTronSerializableCore` | What it takes to define serializable nodes of your own: `SerializableNode`, `SerializableForeignKeys`, `EmptyFK`, `SerializableNodeHost` and `SerializableAttachments`, `SerializableException`, `ForeignKey`, `Lowercased` and `Validator.validatePositions`. It depends on SQLite only: no ZTron node, router or validator, no ZTronDataModel. |
| `ZTronSerializable` | The ZTron nodes (studios down to images, videos and overlays), their foreign keys, routers and validators, and the `ZTronSchema` migrations. It includes and re-exports `ZTronSerializableCore`, so `import ZTronSerializable` gives access to everything, as before the split. |

```swift
.product(name: "ZTronSerializableCore", package: "ZTronSerializable") // protocols to define your own nodes
.product(name: "ZTronSerializable", package: "ZTronSerializable")     // ZTron nodes, routers, validators and migrations, plus the core
```


## Defining your own nodes

A node is a `SerializableNode`: it writes its own row and its subtree, tells whether they exist, deletes the rows below it that it no longer contains, and updates them. It receives the
foreign keys that reference its parent as `any SerializableForeignKeys`, and casts them to the type it expects. `validate(on:)` returns the first foreign key that references nothing, as a
`ForeignKey`; each module names its own entities:

```swift
import SQLite
import ZTronSerializableCore

extension ForeignKey {
    static let folder = ForeignKey("folder")
}

final class NoteForeignKeys: SerializableForeignKeys {
    let folder: String

    func validate(on db: Connection) throws -> ForeignKey? {
        return try (db.scalar("SELECT COUNT(*) FROM FOLDER WHERE name = ?", self.folder) as? Int64) == 1 ? nil : .folder
    }
    // ...
}
```

The ZTron entities are `.studio`, `.game`, `.map`, `.tab`, `.tool`, `.gallery` and `.image`. `ForeignKey` used to be an enum of those: a `switch` over it now needs a `default` case.

### Attaching nodes to the ZTron tree

To serialize a table of your own along with the ZTron rows it references, attach its node to the ZTron node it references, either through the `attachments:` parameter of its
initializer or later with `attach(_:)`:

```swift
let tool = SerializableToolNode(name: "armillary", position: 0, assetsImageName: "armillary.icon", galleryRouter: nil)
tool.attach(SolverStateNode(...))
```

Studios, games, maps, tabs, tools, galleries, images and videos are `SerializableNodeHost`s. A host passes every operation on to its attachments, after its own work, with the foreign keys
that reference its own row, `AttachmentForeignKeys`:

| Host | `AttachmentForeignKeys` |
| --- | --- |
| `SerializableStudioNode` | `SerializableGameForeignKeys` |
| `SerializableGameNode` | `SerializableMapForeignKeys` |
| `SerializableMapNode` | `SerializableTabForeignKeys` |
| `SerializableTabNode` | `SerializableToolForeignKeys` |
| `SerializableToolNode` | `SerializableGalleryForeignKeys` |
| `SerializableGalleryNode` | `SerializableImageForeignKeys` |
| `SerializableImageNode`, `SerializableVideoNode` | `SerializableImageOverlayForeignKeys` |

```swift
guard let tool = foreignKeys as? SerializableToolNode.AttachmentForeignKeys else { throw ... }
// tool.getTool(), tool.getTab(), tool.getMap(), tool.getGame()
```

- `writeTo` writes the attachments after the host's row and subtree.
- `existsOn` with `propagate: true` also requires every attachment to exist; with `propagate: false` only the host is checked. A missing attachment is therefore enough for
  `writeIfNotExists(propagate: true)` to write again.
- `deleteDanglingReferencesOn` and `updateOn` reach every attachment, with the `propagate` flag the host received.

Your own nodes can host attachments too: conform to `SerializableNodeHost`, keep a `SerializableAttachments`, and pass each operation on to it, as the ZTron nodes do. Galleries also take
media of your own (any `SerializableVisualMediaNode`) and images take overlays of your own (any `OverlaySerializableNode`).


## Schema migrations

`ZTronSchema` declares the database schema once, as [ZTronMigrations](https://github.com/NiccoloBargioni/ZTronMigrations) models and triggers, together with the migrations that
take an existing database to it. `ZTronSchema.makeMigrations(on:)` is what the host app runs at every launch (or at every app version change), before the data reconciliation of the
routers, which assumes the current schema:

```
let db = try DBMS.openDB(caller: #function)

// Schema: creates the tables on a new install, records `0001_initial` on a database written by `DBMS.make()`,
// applies the migrations added since the last run. Must run outside a transaction.
try ZTronSchema.makeMigrations(on: db)

// Data: the sequence the app already runs.
try DBMS.transaction(#function) { dbConnection in
    try root.deleteDanglingReferencesOn(db: dbConnection, with: foreignKeys, propagate: true)
    try root.writeTo(db: dbConnection, with: foreignKeys, shouldValidateFK: true)
    try root.updateOn(db: dbConnection, with: foreignKeys, propagate: true)
    return .commit
}
```

In Django's terms this is `migrate --fake-initial`: `ZTronSchema.databaseState(of:)` tells a `.fresh` database (every migration runs) from a `.legacy` one written by
`DBMS.make()` (the tables and triggers it lacks are created first, then `0001_initial` is recorded without running) and from one that is already `.migrated` (only new migrations run;
an up-to-date database costs a few reads). `DBMS.make()` does not need to run anymore.
`0002_schema_version_1_fixes` is the equivalent of `SchemaMigrator` version 1 of ZTronDataModel and is idempotent, so a version 0 database, a version 1 database and a new one all end up the same.

To change the schema, edit the model or trigger in `ZTronSchema`, then add the migration that describes the change to `ZTronSchema.migrations`. `MakeMigrationsTests` proves that a
database built by the migrations is the one `DBMS.make()` builds, and that the production dump under `Tests/ZTronSerializableTests/Dump` migrates to it.

## Keep in mind

### Naming conventions

This library uses the path of the images inside gallery routers to infer master->variant relationships between images, therefore the path components should match the name of actual images on the database, as well as it uses the path to establish the name of the variant. 

For instance, consider the following registration code snippet:

```
let puppetStringsGallery = ZTronRouter<Empty, SerializableImageNode, SerializableImageNode.NavigationParameters>() 

// Register master
puppetStringsGallery.register(
  SerializableImageNode(
    name: "upNAtoms",
    description: "Behind the Up 'n Atoms perk machine, outside of the spawn building.",
    position: 0,
    overlays: [SerializableBoundingCircleOverlay()]
  ),
  at: ["upNAtoms"] 
)


// Register variant: 

puppetStringsGallery.register(
  SerializableImageNode(
    name: "upNAtomsNoRave",
    description: "Behind the Up 'n Atoms perk machine, outside of the spawn building.",
    position: 0,
    overlays: [SerializableBoundingCircleOverlay()]
  ),
  at: ["upNAtoms", "NoRave"],
  withParameter: SerializableImageNode.NavigationParameters(
      bottomBarIcon: "image for no rave icon (usually systemName)",
      boundingFrame: CGRect.NORMALIZED_FULL_SIZE (or any normalized CGRect representing what part of the original image the variant represents"
  )
)
```

In this scenario, this library infers that there exists an image in `assets.xcassets` named `upNAtoms` and another one named `upNAtomsNoRave`, and that `upNAtomsNoRave` is the "NoRave" variant of `upNAtoms`. This is due to the specified path, not due to the naming of the images.
Mismatching casing (or id) between path and name property will result in failure, that is "upNAtoms" must be typed the same both at the registration time (as an image name), and at the time it is used as a master for a variant (in the path).


### Rules not enforced at compile-time

As of 12.10.2024, `SerializableImageNode` constructor should have a non-null `withParameter` parameter when the path has more than two components, so that every variant of an image has an associated icon and region on screen it represents. Failing to comply will result in a runtime error, causing the app to crash. 
