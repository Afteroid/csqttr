# Theme archive format

A theme is a ZIP containing `theme.xml` at its root and optional assets under `assets/`. The archive is data only: it never runs Java, JavaScript, APKs, Dex, native libraries, shell, or class files. Interactions use the renderer's explicitly supported XML widgets and actions.

```xml
<theme id="winter" name="Зима" author="Ada" version="1.0">
    <!-- Screens, widgets and actions go here. -->
</theme>
```

- `id` is a stable lowercase identifier (1–64 ASCII letters, digits, dots, underscores or dashes, starting with a letter or digit). `main` is reserved for the built-in theme. File names inside the ZIP are case-sensitive; case-only duplicates are rejected.
- `name`, `author` and `version` must be nonempty and at most 96 characters. The manifest is UTF-8. DTDs, external entities, processing instructions, namespaces, and active elements such as `<script>` are rejected.
- ZIP paths are relative and use `/`. Do not include an extra top-level folder. Assets may be PNG, JPEG, non-animated WebP, TTF or OTF. Refer to them by their full archive path, e.g. `assets/icons/profile.png`. To reduce memory use, prefer images close to their display resolution.
- Limits: 8 MiB compressed, 16 MiB expanded, 128 entries, 256 KiB manifest and 4 MiB per asset. Images may be at most 4096 pixels per side, 4,194,304 pixels each and 25,165,824 pixels total.
- An import is validated before writing to app-private storage. It does not install an APK and does not change the active theme. A ZIP cannot replace the built-in theme or silently replace a different installed archive with the same ID.

Build the ZIP from the repository root:

```sh
python3 Frontend/pack_theme.py Frontend/MainTheme build/main.zip
```

The same content is packed in sorted order with fixed timestamps. The runtime validates the ZIP separately from the build-time packer.


## Layout and actions

MainTheme is the complete reference document. Use `<style>` for semantic colors,
optional dark colors and font asset paths. Screens (`<screen id="…">`) can be
listed in `<tabs>` for the bottom bar and horizontal pager. An optional
`<header>` appears above the active screen. A `<dialog id="…">` can be opened by a button.

Use `column`, `row`, `box` (overlay), `scroll`, `card`, `spacer`, `image`,
`text`, `icon`, `button`, `field`, `switch`, `checkbox`, `divider`, and `repeat`.
Common properties include `width`/`height` in dp or `fill`, `weight`, `gap`,
`padding`, `paddingX`, `paddingY`, `bg`, `border`, `radius`, and `align`.
A bounded nested scroll container should specify `maxHeight`.

`{key}` interpolates host state into normal text, `{field.x}` reads a local input,
and `{item.x}` reads the current `repeat` record. `when` supports boolean keys,
`!key`, `key=value`, and alternatives/conditions joined by `|`/`&amp;`.
For buttons, `action` is an explicit action name (not code), `target` is the
screen/dialog ID, and `arg-*` attributes pass data to that action.
The host permits imported themes to call only a small subset: switching/importing
themes, the fixed theme catalogue link, toggling the tunnel, and selecting a
profile by slot. Secrets, logs, network endpoints, file import/export and panel
administration are not exposed to imported themes. The Android Back action on
the first page of a custom theme brings back the original theme.

Use `presentation="popover"` to anchor a dialog to the button that opened it.
Configure `width`, `offsetY`, `shadow`, `blur`, `opacity`, `bg`, `border`, and
`radius` in the theme. The backdrop is sampled behind the menu on Android 12+
and replaced by a solid surface on older Android. Menu contents are not blurred.

Repeats are bounded; a repeat cannot contain another repeat. Images are reused
per theme instead of being decoded separately for every repeated widget.

## Private panel relay

The built-in theme can import a private, version-matched P2P pairing file from
a trusted administrator. Owner and volunteer grants are separate. The owner
chooses direct HTTPS or P2P per login; relay mode never falls back to direct.
The volunteer sees the exact confirmed public panel address and must opt in.
Sharing stops with VPN disconnection or suspension. Credentials stay in the
Android Keystore-backed store and never appear in archive themes, UI bindings,
repository files or build artifacts.
