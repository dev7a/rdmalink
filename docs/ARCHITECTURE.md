# RDMALink architecture

RDMALink is a non-sandboxed macOS 27 utility that prepares Thunderbolt 5 ports
on the Mac it runs on so they can carry RDMA over Thunderbolt: it removes a
port from Thunderbolt Bridge, gives it its own network service with IPv4
off and IPv6 link-local only, saves an undo note, and can put everything back.
It changes only the Mac it runs on. There is no peer channel.

The user experience is specified in [UX_SPEC.md](UX_SPEC.md). Every string in
the app comes from there. The 3D stage is prototyped in
[prototype/stage.html](prototype/stage.html); its port catalogue is the
geometry reference for the real model, down to the Mac Studio's back grille,
which `Chassis.grille` carries as a rectangle in face fractions and the stage
draws as one strip on the shell's own outline wearing one alpha-masked tile.
That tile is the only texture in the app, and it is generated at run time,
never loaded: nothing the stage shows comes from an asset. The chassis is the
same silver in both appearances — dark mode changes the light, never the
metal (UX_SPEC §3.4) — and no text is ever drawn on the model: §4.8's legend
and receptacle callout are SwiftUI overlays over the render surface, placed
from `StageMath.project`.

## Decisions (2026-09-19)

| Topic | Decision |
|---|---|
| Distribution | GitHub download, Developer ID + notarized. Never the App Store. |
| Sandbox | Off. Hardened Runtime on. |
| Bridge membership | Edited in-app through the private `SCBridgeInterface*` SPI, probed with `dlsym` before use, remove-only, verified by reading the kernel back. A missing symbol stops the change and rolls it back (R10); the manual System Settings steps are the documented route (§6.2 R18, R20). |
| Privilege | No helper daemon. `AuthorizationCopyRights` for `system.services.systemconfiguration.network`, then `SCPreferencesCreateWithAuthorization`. The credential is non-shared and lasts about 30 s, so every write of one operation happens in a single burst right after the prompt. |
| RDMA switch | Not the app's to flip. Detected from NVRAM `rdma-enable` and `ibv_devices`; the app deep-links to System Settings › Privacy & Security › Developer Tools (`x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_DevTools`) and re-checks after the restart. |
| Scope per run | Local Mac only. The user runs the app on each Mac and picks the ports. |
| 3D | Go. Real proportions and port positions, generic surfaces, no logo. Renderer decision (RealityKit vs three.js in a WebView) is open until ML1. |
| Milestones | `ML0` foundations and spikes · `ML1` read-only inspector with the stage · `ML2` configure and undo · `ML3` polish, change log, settings — and the command-line tool loses its mutating half: since ML3 the app is the only thing that writes, and `rdmalink` reads only. The hardware proofs recorded below for 2026-09-20 were run with its former write commands. Never write `M0`. |

## Verified constraints (macOS 27.2, Mac Studio M3 Ultra, 2026-09-19)

"The rig" below is the two-Mac bench these were measured on: a Mac Studio
(M3 Ultra, Mac15,14) and a MacBook Pro (14-inch, M5 Max, Mac17,7), cabled
by Thunderbolt 5. Example addresses in this document and the spec are
made up; they are not the rig's.

- `SCBridgeInterface*` is in no public header. Eleven symbols resolve under
  their plain names; `SCBridgeInterfaceCopyActive` and
  `SCBridgeInterfaceUpdateConfiguration` resolve only as
  `_SCBridgeInterfaceCopyActive` / `_SCBridgeInterfaceUpdateConfiguration`.
  There is no `kSCNetworkInterfaceTypeBridge` constant in the SDK either.
  `networksetup` and `scutil` have no bridge verbs.
- The authorization right `system.services.systemconfiguration.network`
  resolves through `authenticate-admin-nonshared` (shared=false, timeout 30 s).
  `system.preferences.network` is the Network pane's own right and does not
  satisfy configd.
- Everything the old script did (per-port `SCNetworkServiceCreate`, IPv4 off,
  IPv6 `kSCValNetIPv6ConfigMethodLinkLocal`, commit, apply, restore) is public
  API. Only bridge membership is not.
- Public IOKit keys that are load-bearing: `AppleThunderboltIPPort` →
  `IOLocation` (receptacle index) and `IOLinkStatus`; its `IOEthernetInterface`
  child → `BSD Name`. Never derive `enN` from the receptacle index.
  `IOLinkStatus` is 3 for a linked Mac and 1 for empty *and* for a dock;
  `IOLinkSpeed` is a constant and useless.
- Physical position is derivable at runtime on the Mac Studio through
  undocumented IODeviceTree keys: `hpm0..5` (`AppleARMSPMIDevice`) carry
  `port-location` (`back-left`, `front-right`, …) and an `acio-parent` phandle
  that resolves to the `acioN` node holding the `AppleThunderboltIPPort`.
  Treat as best-effort enrichment behind a public-key fallback; unverified on
  other models.
- **What macOS calls this Mac** (verified on Mac15,14 2026-09-20): the device
  tree's `product` node, `IORegistryEntryFromPath(kIOMainPortDefault,
  "IODeviceTree:/product")`, carries `product-name` and `product-description`
  (`Mac Studio (2025)`), `product-soc-name` (`Apple M3 Ultra`),
  `builtin-battery` (0) and `fdr-product-type` (`Mac15,14`, the same as
  `hw.model` and `hw.product`), each a NUL-terminated C string in `Data`.
  Recognition (UX_SPEC §4.7) is the identifier catalogue first; a Mac it does
  not list is recognized when the family parsed from `product-name` (the
  text before the parenthesis) and the `port-location` layout it reports
  match one archetype's Thunderbolt table exactly, and stays unknown
  otherwise. The layout is one position per Thunderbolt-IP receptacle
  macOS lists, not per position the probe placed: a receptacle the probe
  could not join to a `port-location` node counts as a hole and refuses,
  so a partial probe can never shrink a six-port Studio into the four-port
  table. Undocumented, so enrichment under rule 5: absent, the Mac is
  called `Mac` and the app is in UX_SPEC §6.2 R31's read-only mode — no
  chassis is drawn (there is no stand-in), the ports are numbered, and
  every operation refuses. A Mac recognized by family and layout is drawn
  but not set up: it has no row in the Thunderbolt generation table, so the
  app is in UX_SPEC §6.2 R32's read-only mode until a release catalogues
  it. Verified on the rig's MacBook Pro
  (Mac17,7, 2026-09-20): `product-name` is `MacBook Pro (14-inch, M5 Max)`
  and the `port-location` spellings are `right`, `left-back` and
  `left-front`; the read-only tool built before that identifier was in the
  catalogue reported `notebook`, recognized by product family and layout.
- The only public live event is `SCDynamicStore`
  `State:/Network/Interface/<bsd>/Link` (and `/IPv6`), which fires on
  Thunderbolt-IP link transitions only. Dock plug/unplug may not fire
  anything; a one-second state diff runs underneath. The diff reads a cheap
  `PortStateSignature` every second — the registry pass, `getifaddrs` for
  the Thunderbolt ports and bridges, and a `stat` of the network preferences
  and the notes folder — and the full port read (the kernel's interfaces,
  both `SCPreferences` passes, the notes) runs only when that moves or the store
  speaks, on every tick for five seconds after, and at least every ten
  (`PortReadGate`).
- **Thunderbolt domain identity** (measured 2026-09-20, `IOThunderboltFamily`
  9.3.3, unprivileged `ioreg`): the private key `Domain UUID` is published in
  two places. `IOThunderboltLocalNode`, the parent of the
  `AppleThunderboltIPService` above each `AppleThunderboltIPPort`, carries the
  receptacle's own domain — one per controller, and on Apple Silicon one
  controller per receptacle (six local nodes on Mac15,14, one under each
  `acioN`), so it is per port, not per Mac. `IOThunderboltXDomainLink`, under
  the local switch on the same controller, carries the far end's domain plus
  `Device Name` (`Mac17,7`). The values are symmetric across two Macs: the
  MacBook's local nodes report exactly what this Mac's XDomain links say, and
  vice versa. Docks put an `IOThunderboltSwitch*` under the local switch and
  no XDomain link; empty receptacles have neither. So R2 is "the peer domain
  on port P is the own domain of another port Q of this Mac", mutual and
  unique, and it never fires on anything but that equality. Private keys, so
  enrichment under rule 5: absent → `domainUUID` nil, `peerDomainUUIDs`
  empty, `loopedBackTo` nil, R2 silent. Not in any SDK header. Compared at
  one instant only, never persisted. A real self-link was **not** observed:
  no loopback cable on the rig, so whether macOS brings up an XDomain link
  between two of its own controllers is untested.
- Kernel bridge membership is visible in `ifconfig` output (`member:` lines
  under `bridgeN`; `ifconfig -a` and `ifconfig bridge0` both print them). A
  port must be out of every bridge, even an inactive one. The app reads the
  same facts in-process (`KernelInterfaces`): `getifaddrs`, `SIOCGIFXMEDIA`
  for `status: active` and `SIOCGIFAFLAG_IN6` for tentative addresses, as
  `ifconfig` does, and membership through `_SCBridgeInterfaceCopyActive`,
  which makes `ifconfig`'s own `SIOCGDRVSPEC`/`BRDGGIFS` call. configd's
  function skips bridges numbered 100 and up (Internet Sharing, virtual
  machines) and any that answer `EBUSY`, so when `getifaddrs` shows a bridge
  it did not report, or the SPI is missing, the read runs `ifconfig -a`
  instead. Verified field for field against `ifconfig -a` on Mac15,14, all 39
  interfaces (2026-09-30), and on every run of `NetworkKernelInterfacesTests`. The kernel list can
  change without RDMALink writing anything: when the first real write failed
  on 2026-09-20 the app's own read showed `bridge0` with no members at all,
  and twenty minutes later `ifconfig` listed `en5` in it again — no membership
  write had been committed in between.
- Two Thunderbolt cables between the same pair of Macs loop only when a
  bridge forwards between them, so R1 counts a linked Mac only through a
  bridge: it fires when two ports with a Mac on the end share a bridge. Two
  cables on two standalone ports are two point-to-point links — the finished
  state — and pass.
- **`RealityViewCameraContent.project(point:to:)` does not give the stage's
  screen positions** (measured 2026-09-20, macOS 27.2): with the stage's own
  `PerspectiveCamera` active and a 580 × 668 pt view, the camera's target
  projected 13 pt off the viewport's centre and 5 cm at 0.5 m came back as
  14.5 pt where the rig's 37.85° field of view puts it at 97 pt. So the two
  §4.8 overlays — the legend that yields to the chassis and the callout
  beside a receptacle — are laid out from `StageMath.project`, the rig's own
  look-at and perspective over the pose the scene is holding, which is also
  the pose the review capture renders with. Hit testing runs the same
  projection backwards: `StageMath.ray` through the pointer, tested against
  each receptacle's collider box. Two consequences of laying
  out from the projection: the callout is shown only while its receptacle's
  face is the one in front (every other face's centres project too, onto
  the far side of the chassis), and it stands off the top of the whole row
  on that face, because a row seen three-quarters on rises across the
  screen and the neighbours' rings sit above the hovered centre. The legend
  moves to the top-trailing corner only when that corner is clear; the
  chassis's projected bounds span nearly the stage's width, so a box that
  reaches one top corner can reach both, and then the legend stays. §S8's
  `Other Mac:` pop-up is not placed from the projection at all: it holds the
  top-trailing corner (`StageMath.topBand`, which also sets the narration
  capsule below its row rather than let the two meet), the legend does not
  yield into that corner while it is there, and the callout drops below its
  row rather than reach it. It keeps its widest item's width whichever Mac is
  picked (`StageOtherMacPicker`), so that corner, the capsule's drop and the
  callout's keep-out never change with the pick.
- **Bridge membership is two facts, not one** (measured 2026-09-20). The
  network preferences keep their own member list —
  `VirtualNetworkInterfaces` → `Bridge` → `bridgeN` → `Interfaces`, with
  `UserDefinedName` beside it — and it can disagree with the kernel:
  `bridge0` stored with `en5` in it while the kernel `bridge0` had no members
  at all. While the stored list claims a port, `SCNetworkServiceCreate`
  refuses on it with `kSCStatusFailed` (1001), whose `SCErrorString` is the
  single word `Failed!`. So a port is "in a bridge" when **either** read says
  so, both are read without privilege (`SCPreferencesCreate` plus
  `SCBridgeInterfaceCopyAll`, falling back to the world-readable
  `/Library/Preferences/SystemConfiguration/preferences.plist`), and every
  membership change is verified against both.
- `_SCBridgeInterfaceUpdateConfiguration` is root-only in practice: from the
  authorized but non-root CLI it fails with `bridge0: could not set MAC
  address: Operation not permitted` (2026-09-20). configd runs the same call
  itself a few milliseconds after every `SCPreferencesApplyChanges` that
  changes the bridge configuration (`InterfaceNamer`). An apply that changes
  nothing makes it attempt nothing (measured 05:06:49): applying again is
  not a retry.
- **The kernel refuses a member that still has IP attached.** Measured three
  times on 2026-09-20 as `could not add interface "en5" to bridge "bridge0":
  Operation not supported on socket`: System Settings' own add at 03:57:59
  (which is how the stored/kernel disagreement that broke the first write
  came about), RDMALink's restore at 04:45:55, and again at 05:06:45 — where
  the log shows the order: apply, configd's add attempt 8 ms later and
  refused, IPConfiguration's `SIOCPROTODETACH_IN6` on the port 40 ms after
  that. With the port quiet (down, no service, no addresses) the add was
  taken on the first apply at 05:03:37, 9 ms after it. So a service is
  deleted in a commit of its own, the port is given until the window closes
  to go quiet (`KernelVerification.waitUntilQuiet`), and only then is the
  membership written and committed (`BridgeRejoin`). When the kernel still
  has not followed, the retry is to take the membership out and put it back
  in commits of their own; R20 keeps the note if that fails too. Proven at
  11:36:42: a stored list that already had `en5` (left by a refused
  restore) was rewritten in two commits 275 ms apart, and configd added the
  member 14 ms after the second apply. At 11:38:01 a restore with the
  service present went through first time: deletion applied, IPv6 detached
  47 ms later, the port quiet within 470 ms, membership applied, member
  added 35 ms after that. Return to Bridge on a port removed by hand in
  System Settings passed at 11:40:23 the same way (note written, no service
  to delete, member added 9 ms after the apply).

## Layout

```
RDMALink.xcodeproj        the app (App/) linking the local package
App/                      SwiftUI app: window, stage, assistant column
  AppIcon.icon/           the app icon, for Icon Composer (see "App icon")
Packages/RDMALinkCore/    everything shared with the CLI and tests
  Sources/RDMALinkCore/
    Inventory/            hardware model, ports, positions, live watcher
    Network/              ifconfig/SC reads, authorization, setup, bridge SPI
    Status/               RDMA switch and devices
    Store/                baseline (undo note), change log, and the moment
                          format the copy quotes (`Moment`: the locale's
                          short time, never a 12-hour hour without AM/PM)
    Refusals/             the hard rules as pure functions
  Sources/rdmalink/       command-line companion: read-only diagnostics
  Tests/RDMALinkCoreTests Swift Testing
docs/                     spec, this file, prototype
script/                   test.sh, build and packaging
```

## App icon

The icon is an Icon Composer document, `App/AppIcon.icon`, drawn to UX_SPEC
§3.3: two lanes that merge, on deep navy. macOS renders it in Liquid Glass
and makes the dark, tinted and clear appearances itself, so the document
holds the default appearance only. It is a folder of two text files, and
they are the whole source:

- `icon.json`, the background and the glass. The background is a linear
  gradient from Display P3 0.12/0.17/0.29 at the top to 0.04/0.06/0.13 at
  the bottom. One group holds the one foreground layer, at 100 % scale, with
  Icon Composer's neutral shadow at 50 % and translucency at 10 %; glass and
  the specular highlight are left at their defaults, which are on. There are
  no appearance specializations.
- `Assets/Lanes.svg`, the foreground on the 1024-point canvas: two stroked
  paths, 98 pt wide with round caps. Each runs level from x = 150 to 250,
  bends on one cubic curve to x = 576, and runs level again to x = 874, so
  with its caps it spans 101 to 923 pt and stops short of both edges. The
  upper lane goes from y = 258 down to 442, the lower from y = 740 up to
  572, which leaves a 32 pt gap between them on the right. Each lane's
  colour is a horizontal gradient across the canvas, x = 0 to 1024:
  #8FA6CF at 45 % opacity at 0, #4E8FE8 at 85 % (upper) or #3A64D8 at 90 %
  (lower) at 36 %, and from 60 % on the full colour, cyan #18B8FF to
  #22C8FF above and blue #1F5BFF to #2A70FF below. There is no glow, shadow or highlight in the SVG: the glass
  supplies the specular edge and the shadow under the lanes.

The lanes end in round caps rather than fading out: the glass draws its
specular edge round the whole stroked shape whatever its opacity, so a lane
faded towards the edge keeps a thin bright outline all the way to it
(measured with ictool on 2026-09-30). At 16 px the two lanes on the right
cover four rows with no background row between them and read as one bar,
cyan over blue, with the two dim lanes meeting it from the left; at 32 px
the gap between them shows. In the dark appearance macOS replaces the navy
with its own near-black, since the document has no dark specialization.

To change it, edit the SVG or `icon.json` by hand, or open the document in
Icon Composer, which ships inside Xcode at
`Xcode.app/Contents/Applications/Icon Composer.app`. To preview a change from
the command line, use the `ictool` inside Icon Composer. `xcrun ictool`
resolves to a different tool in `Developer/usr/bin` that rejects
`--export-image`.

```sh
ICTOOL="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
"$ICTOOL" App/AppIcon.icon --export-image --output-file /tmp/icon.png \
  --platform macOS --rendition Default --width 512 --height 512 --scale 1
```

`--rendition` takes `Default`, `Dark`, `ClearLight`, `ClearDark`,
`TintedLight` or `TintedDark`. The PNG is full bleed, with no margin, and
tagged Display P3, so a viewer that ignores the profile shows the blue
washed out.

The target names the icon with `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`
in both configurations, and the synchronized `App/` group puts the document
in the target, so nothing in the project file names it. `actool` compiles it
into `Contents/Resources/Assets.car`, which holds the layer as a vector, an
icon stack for the light, dark and tintable appearances, and flattened PNG
fallbacks from 32 to 1024 px (see `assetutil --info`). It also writes the
compatibility `AppIcon.icns` (16 and 128 pt at 1x and 2x) and both
`CFBundleIconFile` and `CFBundleIconName` into the built `Info.plist`, which
is why `App/Info.plist` names no icon.

## Packaging

`script/package_dmg.sh` builds what a GitHub release ships. Release signs
with the Developer ID Application identity of team BV5XC39R5P (manual
signing, hardened runtime, secure timestamp); Debug stays ad-hoc so
`script/test.sh` and daily builds need no identity. The script requires
exactly one such identity in the Keychain and passes its SHA-1 to the
archive, the export and the image's `codesign`, so no same-named identity
can be picked up. It archives Release for arm64 only (macOS 27 runs on
Apple silicon only), exports with `method: developer-id`, and verifies the
exported app before it ships: `codesign --verify --strict --deep`, Developer
ID authority and team, hardened-runtime flag (`0x10000` in the CodeDirectory
flags), secure timestamp, empty signed entitlements (the bridge SPI is reached
with `dlsym` and the Authorization API needs none), and every Mach-O file
arm64 only. The app goes into a UDZO image (volume `RDMALink`, with an
Applications link), checked with `hdiutil verify`, signed with the same
identity, and mounted once to confirm the code hash on the image is the
exported one. Without `--notarize` the script stops there, writes
`dist/RDMALink-<version>-unnotarized.dmg` and prints the notarize command;
with it, the script first checks that the `rdmalink` notarytool Keychain
profile exists (`NOTARY_PROFILE` overrides the name; it is created once with
`xcrun notarytool store-credentials rdmalink …`), then submits the app
(zipped) through it and staples it before it goes into the image, submits and
staples the image too, assesses both with `spctl` (`source=Notarized Developer
ID` required) and writes `dist/RDMALink-<version>.dmg`, the file a release
ships.

The same script runs the release on a GitHub runner, where two things in the
environment change what it does and nothing else does. `NOTARY_KEY_PATH`,
`APPLE_API_KEY_ID` and `APPLE_API_ISSUER_ID` — all three or none — make
`notarytool` authenticate with an App Store Connect API key instead of the
`rdmalink` Keychain profile. `RELEASE_TAG`, `RELEASE_SHA` and
`RELEASE_TAG_OBJECT` make it a release run: it checks that `HEAD` is that
commit and that the tag names `App/Info.plist`'s version, and, after the
image is stapled and assessed, calls `script/release/receipt.sh` to write
`dist/release-assets/` with the image, `SHA256SUMS` over its stapled bytes
and `release.json`. `release.json` records the tag, commit and tag object,
version and build, architecture and minimum macOS, team and bundle
identifier, both notarization results and the Xcode version.

## Continuous integration and releases

Three workflows, all with `permissions: {}` at the top and job-level scopes
only; the third, `pages.yml`, publishes the website (see "Website"). Every
third-party action is pinned to a commit hash with its tag in a comment, and
every checkout uses `persist-credentials: false`, so no job keeps a usable
token in `.git/config`. Every macOS job runs on GitHub's `xcode-27` preview
image (macOS 27.0, Xcode 27.0 build 27A266a at the time of writing): the Core
package declares `.macOS("27.0")` and the app's deployment target is 27.0, so
nothing here builds on an older image. The label is a preview one and is
listed in `.github/actionlint.yaml` so `actionlint` recognizes it.

`.github/workflows/ci.yml` runs on pushes to `main`, on pull requests and on
demand, one job, `contents: read`: `script/test.sh` (the same gate a
developer runs), then `bash -n` and `shellcheck` over `script/*.sh` and
`script/release/*.sh` (shellcheck is installed from Homebrew on the runner —
the one network fetch in CI, a linter in a job that holds no credential),
then the three release-script tests. The app builds
Debug, which is ad-hoc signed, so CI needs no identity and no secret. A
pull request's newer push cancels its older run; a push to `main` is grouped
by its commit, so two merges in quick succession never cancel or replace
each other and every push to `main` keeps its own CI run.

`.github/workflows/release.yml` is the tag-driven release. The event flow:

1. **Event** — a push of a tag matching `v*`, or a manual run naming an
   existing tag, which is allowed only from `main` (where the approval keys
   live).
2. **preflight** (`ubuntu-24.04`, `contents: read`) checks out the full
   history at the pushed ref, reads `script/release/trusted-signers.asc` from
   `refs/remotes/origin/main` — never from the tag's own contents, or a tag
   could approve itself — and runs `script/release/verify-tag.sh`, which
   imports those keys into a throwaway `GNUPGHOME` so no other key on the
   runner can authorize a release. The tag must be annotated, signed by an
   approved key, and match `^v[0-9]+\.[0-9]+\.[0-9]+$`; its commit must be an
   ancestor of `main`; on a push the commit must equal `github.sha`; and
   `CFBundleShortVersionString` in `App/Info.plist` *at that commit* must
   equal the tag without its `v`, and `CHANGELOG.md` at that commit must have
   a non-empty section for that version (`script/release/changelog.py`). The
   job outputs the tag, the commit and the tag object hash. Nothing moving is carried forward: later jobs check out
   the commit, not the tag or a branch.
3. **test** (`xcode-27`, `contents: read`, no environment) checks out that
   commit, records the runner's Xcode build, and runs `script/test.sh`. The
   workflow never consults CI's verdict on `main`, so the gate is a job of
   its own, as lnpctl's `make test` is; it holds no secret, so test code never
   runs where the signing credentials are, and the approval request for
   notarize comes only once the commit has passed.
4. **notarize** (`xcode-27`, `contents: read`, environment `release`) first
   checks that its runner has the Xcode build the test job recorded, so the
   release is built with the toolchain its tests ran on. It checks
   out that commit, imports the Developer ID certificate into a temporary
   keychain whose password is random and masked, decodes the App Store
   Connect key to `$RUNNER_TEMP/notary-key.p8`, and asserts that the imported
   keychain really holds a Developer ID Application identity for
   `BV5XC39R5P` — there is no signing-identity variable, because
   `script/package_dmg.sh` finds the one identity for the team and pins its
   SHA-1. The script then runs with `--notarize`; `NOTARY_KEY_PATH`,
   `APPLE_API_KEY_ID` and `APPLE_API_ISSUER_ID` together switch `notarytool`
   from the local Keychain profile to that API key, and `RELEASE_TAG`,
   `RELEASE_SHA` and `RELEASE_TAG_OBJECT` make it assert that `HEAD` is the
   release commit and the tag names the version it is about to build. After
   the image is stapled and assessed it writes `dist/release-assets/` — the
   DMG, `SHA256SUMS` over the stapled bytes and `release.json`, the receipt
   (`script/release/receipt.sh`). The directory is uploaded as an artifact
   named for the run and the attempt. An `always()` step deletes the keychain
   and both key files whatever happened.
5. **publish** (`ubuntu-24.04`, `contents: write` — the only writable token
   in this workflow) checks out the same commit, downloads *this* run and
   attempt's artifact, and runs `script/release/publish.sh`, which reads the
   version's section of `CHANGELOG.md` from that checkout before it asks
   GitHub anything and publishes it as the release notes, followed by what
   the assets are.
6. **Result** — a published release at `v<version>` carrying the DMG,
   `SHA256SUMS` and `release.json`, with that version's changelog as its
   notes.

What is pinned and what moves: the actions are pinned by commit hash, the
tag's object hash and commit are pinned by preflight and rechecked on GitHub
before and after the upload, and the artifact name carries the run and
attempt. What moves — `main` and the tag ref on GitHub — is checked against
the pinned value. The `xcode-27` image is not pinned to a build: what is held
fixed is that test and notarize report the same Xcode build,
and `release.json` records which one it was. When GitHub updates the image,
releases carry on with the new toolchain for both jobs.

Failure, rerun and partial failure:

- **Unapproved, unsigned, lightweight or mismatched tag** — preflight fails
  and nothing is built. A tag that names a version the plist does not carry
  fails there too, and so does one whose commit has no `CHANGELOG.md` notes
  for that version — before the hour of notarization, not after it. publish
  checks the notes again before creating anything, so they can never be
  empty on a published release.
- **A tag that was deleted and repointed after preflight** — publish compares
  the tag object hash *and* the peeled commit on GitHub before creating the
  draft and again after the upload, and refuses.
- **A release already published for that tag** — publish refuses to touch it.
  A *draft* is resumed only if its target commit is this release's commit.
- **A failed or interrupted upload** — the release is still a draft, so
  nothing half-uploaded is visible. Rerunning the workflow rebuilds and
  notarizes (Apple dedupes submissions by content), and `gh release upload
  --clobber` replaces the assets of that validated draft only.
- **A stale artifact** — impossible to publish by accident: the artifact name
  contains the run id and the attempt number, so a rerun of all jobs never
  downloads an earlier attempt's assets. Re-running only a failed publish
  reuses notarize's output and downloads the artifact that attempt made,
  which publish validates like any other. Before uploading, publish checks that the three
  files are exactly the expected three, that `release.json` names this tag,
  commit and tag object, that both notarizations were accepted, and that
  `SHA256SUMS` matches the bytes on disk; after uploading, that every asset
  on GitHub has the size it has locally.
- **The `xcode-27` image changes between test and notarize** — the jobs get
  separate runners and notarize's is assigned only after approval, so an
  image update in between, or a rollout in progress, can give them different
  Xcode builds. notarize then stops before it checks out anything or touches
  a secret. Re-running all jobs tests again on the current image (during a
  rollout it may take more than one attempt); re-running only notarize keeps
  the recorded build and passes only if its new runner has that build.
- **Concurrency** — release runs for one tag are serialized, and a run in
  progress is never cancelled, because a cancelled run can leave a draft that
  the next attempt has to see whole. (A run still waiting is replaced if a
  third one queues for the same tag.)

Where the trust actually sits: for a tag push GitHub runs the workflow file
*from the tagged commit*, and the release scripts are checked out from it too.
Reading the approval keys from `main` stops a tag from approving itself with
keys it carries, and the ancestor check stops a tag off `main` from shipping,
but both of those checks live in code that comes from the tag. Anyone who can
push a tag to this repository can therefore change them. The boundary that
holds is who may create a `v*` tag — a repository ruleset restricts creating,
moving and deleting `refs/tags/v*` to the repository's administrators, so a
collaborator or a fork cannot cut a release — and the `release` environment,
which holds the signing secrets and requires the owner's approval before the
notarize job runs — the approval is asked for only after the test job has
passed. A pull request from a fork reaches neither: it gets no
environment secrets and cannot create tags. This is the same boundary as in
the model repository; it is written down here so it is a decision and not an
oversight, and it does not depend on the repository being private.

What the repository owner must configure once. First, the settings the
paragraph above leans on:

- **Settings → Rules → Rulesets**, a ruleset over `refs/tags/v*` that
  restricts tag creation, update and deletion to the repository's
  administrators (ruleset id 23810512). Without it any collaborator could cut
  a release.
- **Settings → Environments → `release` → Required reviewers**, set to the
  repository owner, so the notarize job — and with it every signing secret —
  waits for a human. GitHub allows this protection rule on public repositories
  on every plan, and on private ones only on paid plans.
- **Settings → Environments → `release` → Deployment branches and tags**,
  "Selected branches and tags": the tag pattern `v*` and the branch `main`.
  A tag push and a manual run from `main` reach the environment; a manual run
  from any other branch is refused by GitHub before the approval, not only by
  preflight's `if:`, which a branch's own copy of the workflow could drop.

Three more that keep the workflows honest (set 2026-10-06):

- **Settings → Actions → General**: only actions created by GitHub are
  allowed, and actions must be pinned to a full-length commit SHA. Every
  workflow already uses only `actions/*` pinned by hash; these make it a rule
  rather than a habit.
- **Settings → Rules → Rulesets**, "main: CI must pass" (ruleset id
  24578869): a change reaches `main` only once CI's "Build and test" (from
  GitHub Actions) has passed on it. Branches need not be up to date first.
  Repository administrators may bypass it, but must say so (`gh pr merge
  --admin`); nothing merges a failing pull request by accident.

Then, under **Settings → Environments → `release`** (create the environment
first; its protection rules are what gate the signing secrets):

| Kind | Name | Value |
| --- | --- | --- |
| Secret | `DEVELOPER_ID_P12_BASE64` | base64 of the Developer ID Application `.p12` |
| Secret | `DEVELOPER_ID_P12_PASSWORD` | that `.p12`'s password |
| Secret | `APPLE_API_KEY_BASE64` | base64 of the App Store Connect `.p8` key |
| Variable | `APPLE_TEAM_ID` | `BV5XC39R5P` (asserted; anything else fails) |
| Variable | `APPLE_API_KEY_ID` | the key's id |
| Variable | `APPLE_API_ISSUER_ID` | the key's issuer id |

Secrets reach the scripts only through `env:`, never through an `if:`
expression, and none is ever printed. `script/release/README.md` has the
step-by-step for cutting a release.

## Core contracts

These types are the seams between modules. Keep them small and value-typed.

```swift
public enum Archetype: Sendable { case studioFour, studioSix, mini, notebook, unknown }
public enum Recognition: Sendable { case identifier, familyAndLayout, none }

public struct HardwareModel: Sendable {
    public var identifier: String        // hw.model, e.g. "Mac15,14"
    public var marketingName: String     // "Mac Studio": the catalogue's name, else the
                                         // device tree's product family, else "Mac"
    public var chip: String              // "M3 Ultra"
    public var archetype: Archetype
    public var recognition: Recognition  // which UX_SPEC §4.7 rule decided the archetype

    // The identifier catalogue's row, for drawing a Mac the app is only told
    // about (UX_SPEC §S8's other Mac) — never for recognizing this one.
    public static func archetype(forIdentifier: String) -> Archetype?
}

public enum PortFace: String, Sendable { case back, front, left, right }
public enum LinkState: Sendable { case empty, device, macLinkComingUp, macLinked }

public struct ThunderboltPort: Sendable, Identifiable {
    public var id: String                // stable: the IORegistry entry id or BSD name
    public var receptacle: Int           // IOLocation, 1-based
    public var bsdName: String           // "en6"
    public var face: PortFace?           // from port-location when known
    public var positionName: String      // "Back, far left" or "Thunderbolt port 3"
    public var isThunderbolt: Bool       // false for USB-only receptacles
    public var link: LinkState
    public var bridges: [BridgeMembership]  // kernel ∪ stored, each with its source
    public var linkLocal: [String]       // fe80:: addresses without the %scope
    public var domainUUID: String?       // own Thunderbolt domain, nil when not published
    public var peerDomainUUIDs: [String] // far-end domains on this controller
    public var loopedBackTo: String?     // the other receptacle on the same cable (R2)
}

public struct Inventory: Sendable {
    public var model: HardwareModel
    public var ports: [ThunderboltPort]  // physical order
    public var rdma: RDMAStatus
}

public enum RDMAStatus: Sendable { case unknown, off, onAfterRestart, on(devices: [String]) }
```

Mutations go through one type per operation, each with `preview()` (what would
change, no writes), `perform(session:)` (all writes in one authorized burst,
baseline written first) and read-back verification. No mutation exists without
its inverse.

Every operation's preview and perform ask `Refusals.macRecognized(_:)` — R31,
`RefusalCode.macNotRecognized` — before any other refusal, and refuse on a Mac
neither rule in UX_SPEC §4.7 recognized; notes included, so `AdoptPort` and
`StopManaging` refuse too. The model rides in `PreflightContext.hardware`,
which `ObservedWorld` carries and re-reads inside the burst, and in
`OperationEnvironment.hardware` for the one operation that reads no world.
`ReceptacleCatalogue.chassis(for:)` is `nil` for `Archetype.unknown`: there is
no stand-in chassis, and the stage draws R31's block in its place.

R23 and R32 are the app's, not Core's: the Thunderbolt generation table is
`App/Presentation/ThunderboltGeneration.swift`, and set-up is offered only on
a Mac it calls Thunderbolt 5. The hub's footer leaves the button out, its one
door (`HubActionsModel.perform`) refuses, and `RootView.startSetUp` refuses
again before the assistant opens. The command-line tool writes nothing.

## Rules the code must keep

1. The baseline is written before the first write. If it cannot be written,
   nothing is changed.
2. Services are matched by identifier, never by name.
3. The app never creates or deletes a bridge. It only removes a member, and
   only puts a member back.
4. Every refusal in the spec is a pure function over observed state, with a
   test. There is no override.
5. Public IOKit and SystemConfiguration keys are load-bearing; undocumented
   keys and the bridge SPI degrade cleanly when absent.
6. Swift 6 language mode, strict concurrency, warnings are errors.

## Website

`site/` is the website at <https://dev7a.github.io/rdmalink/>: one static page
in plain HTML, CSS and JavaScript, with no dependencies. It was ported once from
the Claude Design canvas, which is only a design reference now. `python3
site/build.py` copies `site/src` into a clean `site/dist`, puts in the two
animated Why diagrams (`site/tools/why.py`) and stamps the version of the newest
released section of `CHANGELOG.md`; `python3 site/check.py` then checks the
result. Both use only the Python standard library, and the same input gives
byte-identical output. `site/README.md` covers the page, the build and where
each asset comes from. The page runs: the hero, How it works, Why, See it, Then
the other Mac, What it changes, Hardware and Install, and the header's links
follow that order.

The motion is plain JavaScript and CSS, and only `transform`, `opacity` and the
hero lanes' `stroke-dashoffset` move. Four scripts drive it: `motion.js` (the
hero's opening cue, the section reveals and the pinned How it works story),
`hero.js` (a plain machine in 3D, not any real Mac, that turns to its back as
the logo's lanes run into its ports), `why3d.js` (the two Why diagrams in 3D)
and `viewer.js` (the 3D viewer, which See it first plays as a pinned scroll
sequence through the Mac Studio, the MacBook Pro and the Mac mini, with the
picker as its progress indicator). The 3D parts share `mac-scene.js`, the
canvas's three.js scene split into a kit (`createMacKit`) and a stage
(`createMacScene`), and with it one request for three.js; `motion.js` makes the
one WebGL check: before the first paint from 1024 px without reduced motion,
where the hero's layout depends on it, and otherwise when the first script asks.
They hold at most three WebGL contexts (the hero, the viewer, and one for both
Why diagrams), draw only while on screen with the tab showing, and stop drawing
once nothing moves. The 3D hero is there from 1024 px; narrower, How it works,
right under the hero, opens on the app's own picture of the Mac. Without
JavaScript or WebGL the page is complete: the hero is the centred copy with the
static lanes behind the headline, the diagrams are why.py's drawings and the
viewer shows its fallback picture. With reduced motion the hero is the centred
one, the Why diagrams hold one frame, See it is the plain viewer and How it
works changes step at once.

Nothing is fetched from another origin. The fonts, three.js r128 and the
screenshots are served from the site, every URL on the page is relative (so
it works under `/rdmalink/`, on `localhost` and from `file://`), and a
Content-Security-Policy meta (`script-src 'self'`, `connect-src 'none'`)
holds the browser to it. `check.py` fails on any absolute URL that would load
something, on an `@import` or an inline script, on a changed CSP, and when
three.js no longer matches its pinned SHA-384.

`.github/workflows/pages.yml` builds and publishes it. `permissions: {}` at
the top, job-level scopes, actions pinned by commit hash, and
`concurrency: pages-<ref>` with `cancel-in-progress: false`: one run per ref
at a time. A deploy in progress finishes; a newer run replaces one still
waiting, so the latest commit is the one published. The event flow:

1. **Event**: a pull request, or a push to `main`, that touches `site/**`,
   the workflow or `CHANGELOG.md` (a release changes the page's version), or
   a manual run. The version PR's merge deploys the new version at once, so
   the page names it before the release is published (after the signed tag,
   notarization and the `release` approval, about half an hour for 0.3.8);
   until then the Download link and brew still give the previous release.
2. **build** (`ubuntu-24.04`, `contents: read`) checks out the commit with
   `persist-credentials: false` and runs `build.py` and `check.py` on the
   runner's own `python3`: no setup action, no pip, no download. It names the
   artifact `github-pages-<run id>-<attempt>`, as lnpctl does, so a re-run
   never deploys another run's artifact. Only for a push or a manual run on
   `main` does it upload `site/dist` with `actions/upload-pages-artifact`.
3. **deploy** (same condition; `pages: write` and `id-token: write`;
   environment `github-pages`) hands that artifact to `actions/deploy-pages`.
   It checks nothing out and runs no repository code.

A pull request, a fork's included, only builds and checks, with a read-only
token. The `github-pages` environment allows only `main`; that rule, not the
workflow's `if:`, keeps any other ref from deploying. The repository's Pages
source must be set to GitHub Actions.
