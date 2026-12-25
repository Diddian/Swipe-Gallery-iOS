#!/usr/bin/env python3
"""Source contracts for the requested 300ms hold and fixed-canvas local metadata.
Run against exact baseline and candidate; native XCUITest / parser test are separate.
"""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n): return (root/"SwipeGallery"/(n+".swift")).read_text()
g,c,m = map(read, ("ReviewStageGesture","ReviewCard","PhotosMedia"))
hold = g.partition("func didHold(")[2].partition("func didPinch")[0]
shell = c.partition("var body: some View")[2].partition("private var stage")[0]
info = c.partition("private var metadata: some View")[2].partition("private var panelTransition")[0]
reader = m.partition("static func localMetadata(")[2].partition("static func preview(")[0]
png = m.partition("static func pngText(at")[2].partition("private static func inflatePNGText")[0]
settings = read("GalleryExperienceViews")
checks = {
    "shared native information glass, no second nested glass": "content.galleryGlass(in: shape)" in c and "content.background(.regularMaterial, in: shape)" in c and "secondarySystemBackground" in c and "MetadataInformationSurface(reduceTransparency:" in info and "GallerySlidingActions(items: metadataHeaderItems" in info and "galleryPlate(" not in info and "GalleryControlGroup {" not in info.partition("private var metadataHeaderItems:")[0],
    "one local persisted preference owner, deterministic read/write and reset": "MediaMetadataPreferences.storageKey" in c and "@AppStorage(MediaMetadataPreferences.storageKey)" in settings and "JSONEncoder()" in m and ".sortedKeys" in m and "preferences.normalized" in m and "stored = next.encoded" in settings and "MediaMetadataPreferences.defaults.encoded" in settings,
    "actual native settings visibility/order, compact default independent": "GalleryMetadataSettingsView()" in settings and "Toggle(title, isOn: visibility(title))" in settings and ".onMove" in settings and "EditButton()" in settings and "prefix(12)" in settings and "MediaMetadataPresentation.basicRows(metadataSummaryRows)" in c,
    "hold dispatch at 300ms .began, never at .ended": "recognizer.state == .began" in hold and ".ended" not in hold and "hold.minimumPressDuration = 0.30" in g,
    "one contact consumed before route and drag reset": "recognizer.numberOfTouches == 1" in hold and "run.claimGalleryHold()" in hold and hold.index("run.claimGalleryHold()") < hold.index("parent.hold()") and "parent.reviewDrag(.zero)" in hold,
    "consumed run suppresses tap, pinch and pan, resets on next independent contact": "galleryHoldClaimed = false" in g.partition("if activeContacts == 0 {")[2].partition("}")[0] and "galleryHoldClaimed = true" in g and g.count("!run.galleryHoldClaimed") >= 2 and "!pinched && !galleryHoldClaimed && !zoomed" in g,
    "pinch and allowable hold movement unchanged": "if activeContacts + newContacts > 1 { pinched = true }" in g and "hold.allowableMovement = 11" in g and "tap.require(toFail: hold)" in g,
    "one native stage and fixed separate video transport; tools and panels overlays": "stage\n                .frame(maxWidth: .infinity, maxHeight: .infinity)\n                .overlay(alignment: .bottom)" in shell and "if asset.mediaType == .video { videoTransportSlot }" in shell and shell.index("toolRail") < shell.index("if asset.mediaType == .video { videoTransportSlot }"),
    "details/rating never allow stage gestures or accessibility actions underneath": ".allowsHitTesting(!editing && panel == .none)" in c and ".accessibilityHidden(editing || panel != .none)" in c and "disabled: disabled || editing || panel != .none" in c,
    "metadata lazy per actual panel and fingerprint; stale completion discarded": ".task(id: panel == .details ? asset.fingerprint : nil)" in shell and ".task(id: panel == .details && metadataExpanded ? asset.fingerprint : nil)" in shell and "guard !Task.isCancelled, panel == .details, metadataExpanded, asset.fingerprint == fingerprint" in shell and "metadataFingerprint = fingerprint" in shell and "detailsFingerprint == asset.fingerprint" in c and "metadataSummary" not in c.partition("private func load() async")[2].partition("struct AssetThumbnail")[0],
    "both local original request options forbid network, no save or upload": reader.count("options.isNetworkAccessAllowed = false") == 2 and "options.version = .original" in reader and "requestContentEditingInput" in reader and "requestAVAsset" in reader and "performChanges" not in reader and "URLSession" not in reader,
    "ImageIO and XMP read no pixel cache, IPTC names only exact namespace": "CGImageSourceCopyPropertiesAtIndex" in m and "CGImageSourceCopyMetadataAtIndex" in m and "kCGImageSourceShouldCache as String: false" in m and 'namespace == "http://iptc.org/std/Iptc4xmpExt/2008-02-29/"' in m and "AIPromptInformation" in m,
    "PNG text bounded, seek past pixels, check CRC and compressed output": all(x in png for x in ('"tEXt", "zTXt", "iTXt"', "readBytes + length > totalLimit", "chunks <= visitLimit", "fields.count < fieldCountLimit", "validPNGCRC", "file.seek(toOffset: start + UInt64(length) + 4)", "Task.isCancelled")) and "count <= fieldLimit" in m and "COMPRESSION_ZLIB" in m and "expected" in m.partition("private static func inflatePNGText")[2] and m.index("let png = pngText(at: url)") < m.index("CGImageSourceCreateWithURL") and "if png.isPNG && png.omitted" in m,
    "scrollable verbatim expanded metadata, descriptive first, no clipping": "ScrollView {" in info and "Text(verbatim: preview)" in info and "String(field.value.prefix(16_384))" in info and "copyMetadata(field.value)" in info and ".fixedSize(horizontal: false, vertical: true)" in info and ".lineLimit(" not in info.partition("private var expandedMetadata")[2] and "MediaMetadataPresentation.expandedRows" in c and "return preference.order.flatMap" in m,
    "compact bottom overlay default, less than forty percent stage, expanded only on intent": "@State private var metadataExpanded = false" in c and "metadataExpanded ? area.size.height * 0.82 : min(178, area.size.height * 0.38)" in shell and "if metadataExpanded {\n                expandedMetadata\n            } else {\n                compactMetadata" in info and "guard !metadataExpanded, value.translation.height < -24" in info and "media-details-more" in info and "media-details-less" in info,
    "compact identity selectable with accessible IDs, no technical rows until expanded": all(x in info for x in ("media-details-filename", "media-details-created", "media-details-dimensions", "media-details-compact")) and "MediaMetadataPresentation.basicRows" in c and "metadataExpanded = false" in shell,
    "human semantic labels, no raw region labels and original values retained": "static func label(for title: String)" in m and '"region", "facerect"' in m and "let field = MediaMetadataField(title: label, value: raw.value)" in m and "guard seen.insert(field).inserted" in m and "return preference.order.flatMap" in m,

    "copy row/all explicit local pasteboard and no diagnostic payload": "media-details-copy-all" in info and "media-metadata-copy-" in info and "media-details-copy-status" in info and ".localOnly: true" in info and "GalleryDiagnostics" not in info and ".textSelection(" not in info,
    "truthful unavailable/empty/omitted status": "Original metadata is not available locally" in m and "No embedded metadata was exposed" in m and "Some oversized or unreadable metadata fields were omitted" in m and "media-details-source-status" in info,
    "video actual asynchronous metadata and technical rates": "source.load(.metadata)" in reader and "item.load(.stringValue)" in reader and "track.load(.nominalFrameRate)" in reader and "track.load(.estimatedDataRate)" in reader,
    "reduce motion and close retain existing panel owner": ".transition(panelTransition)" in shell and "reduceMotion ? .identity : .move(edge: .bottom)" in c and "panel = .none" in info and "media-details-close" in info,
}
for name, passed in checks.items(): print(("PASS " if passed else "FAIL ") + name)
print(f"{sum(checks.values())}/{len(checks)} review overlay and metadata source contracts")
sys.exit(not all(checks.values()))
