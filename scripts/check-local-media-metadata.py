#!/usr/bin/env python3
"""Run the actual extracted product metadata parser with synthetic files on macOS.
No Photos, no internet, no real assets. Use same exact PhotosMedia.swift for CI.
"""
from pathlib import Path
import base64, shutil, subprocess, struct, tempfile, zlib, sys, hashlib
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
src=(root/'SwipeGallery/PhotosMedia.swift').read_text()
start=src.index('struct MediaMetadataField:')
end=src.index('struct CropPreparation',start)
swift=shutil.which("swiftc")
fixtures_only = "--fixtures-only" in sys.argv[2:]
if not swift and not fixtures_only:
    print("NOT RUN: swiftc/ImageIO/Compression macOS runtime unavailable"); sys.exit(77)
def chunk(t, d, bad=False):
    return struct.pack('>I',len(d))+t+d+struct.pack('>I',(zlib.crc32(t+d) ^ (1 if bad else 0))&0xffffffff)
def png(chunks):
    return b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',1,1,8,2,0,0,0))+b''.join(chunks)+chunk(b'IDAT',zlib.compress(b'\x00\x11\x22\x33'))+chunk(b'IEND',b'')
valid=[
    chunk(b'tEXt',b'parameters\x00Synthetic light\nA second line'),
    chunk(b'zTXt',b'comment\x00\x00'+zlib.compress(b'Synthetic compressed description')),
    chunk(b'iTXt',b'Prompt\x00\x00\x00yue\x00\x00'+'香港\n雨'.encode()),
    chunk(b'iTXt',b'Caption\x00\x01\x00\x00\x00'+zlib.compress('Café 雨'.encode())),
]
bad=valid+[chunk(b'tEXt',b'broken\x00must not be shown',True),chunk(b'zTXt',b'invalid\x00\x00'+zlib.compress(b'bad checksum')[:-1]+b'\x00')]
bomb=valid+[chunk(b'zTXt',b'bomb\x00\x00'+zlib.compress(b'x'*(4*1024*1024+1)))]
many=[chunk(b'tEXt',('entry%d\x00v'%i).encode()) for i in range(1025)]
# A deterministic 2x2 synthetic JPEG (pure blue-gray; no EXIF). The
# description is injected as raw TIFF ASCII tag 270 rather than trusting
# a metadata writer merely because it finalized a file.
jpeg_base=base64.b64decode(
    "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD8/KKKK908Q//Z")
description=b"Synthetic TIFF description\nSecond line\x00"
def ifd(entries):
    return struct.pack("<H",len(entries))+b"".join(struct.pack("<HHII",*e) for e in entries)+struct.pack("<I",0)
def exif_jpeg(description=description):
    assert jpeg_base[:2]==b"\xff\xd8" and b"Exif\x00\x00" not in jpeg_base
    payload=b"Exif\x00\x00II\x2a\x00"+struct.pack("<I",8)+ifd([(270,2,len(description),26)])+description
    assert len(payload)<65534
    return jpeg_base[:2]+b"\xff\xe1"+struct.pack(">H",len(payload)+2)+payload+jpeg_base[2:]
def standalone_tiff(description=description):
    # Valid 2x2 uncompressed grayscale TIFF, single strip, independent tag270.
    base=8+2+11*12+4
    pixel=base+len(description)
    if pixel%2: pixel+=1
    entries=[(256,4,1,2),(257,4,1,2),(258,3,1,8),(259,3,1,1),(262,3,1,1),
             (270,2,len(description),base),(273,4,1,pixel),(277,3,1,1),(278,4,1,2),
             (279,4,1,4),(284,3,1,1)]
    data=b"II\x2a\x00"+struct.pack("<I",8)+ifd(entries)+description
    return data+b"\x00"*(pixel-len(data))+b"\x11\x22\x33\x44"
def assert_raw_description(data, jpeg, description=description):
    if jpeg:
        assert data[:4]==b"\xff\xd8\xff\xe1"
        length=struct.unpack_from(">H",data,4)[0]
        assert data[6:12]==b"Exif\x00\x00"
        data=data[12:4+2+length-2] # APP1 TIFF payload only, not the JPEG pixels
    assert data[:4]==b"II\x2a\x00"
    offset=struct.unpack_from("<I",data,4)[0]
    count=struct.unpack_from("<H",data,offset)[0]
    entries=[struct.unpack_from("<HHII",data,offset+2+i*12) for i in range(count)]
    matches=[e for e in entries if e[0]==270]
    assert len(matches)==1
    _,typ,n,value=matches[0]
    assert typ==2 and n==len(description) and value+n<=len(data)
    assert data[value:value+n]==description
harness=r'''
@main struct MetadataRegression {
    static func main() throws {
        var count = 0
        func check(_ actual: @autoclosure () -> Bool, _ subject: String) {
            guard actual() else { fatalError("FAIL: \(subject)") }
            count += 1
        }
        let paths = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath:$0) }
        let clean = LocalMediaMetadata.pngText(at:paths[0])
        let expected = [
            MediaMetadataField(title:"PNG / parameters",value:"Synthetic light\nA second line"),
            MediaMetadataField(title:"PNG / comment",value:"Synthetic compressed description"),
            MediaMetadataField(title:"PNG / Prompt",value:"香港\n雨"),
            MediaMetadataField(title:"PNG / Caption",value:"Café 雨")
        ]
        check(clean.isPNG && !clean.omitted && clean.fields == expected,"exact Latin-1, zTXt, UTF-8 iTXt and compressed iTXt")
        let decoded = LocalMediaMetadata.image(at:paths[0])
        check(expected.allSatisfy{ decoded.fields.contains($0) },"normal production metadata image route retains exact raw PNG text")
        let damaged = LocalMediaMetadata.pngText(at:paths[1])
        check(damaged.isPNG && damaged.omitted && damaged.fields == expected,"bad CRC and damaged Adler checksum cannot produce false text")
        let safe = LocalMediaMetadata.image(at:paths[1])
        check(safe.fields == expected && safe.note != nil,"malformed PNG preflight retains valid text and skips ImageIO")
        let large = LocalMediaMetadata.image(at:paths[2])
        check(large.fields == expected && large.note != nil,"compressed text expansion cap before ImageIO")
        let capped = LocalMediaMetadata.pngText(at:paths[3])
        check(capped.fields.count == LocalMediaMetadata.fieldCountLimit && capped.omitted,"field-count cap")
        let empty = LocalMediaMetadata.pngText(at:paths[4])
        check(empty.isPNG && !empty.omitted && empty.fields.isEmpty,"valid PNG without text has no invented prompt")
        check(LocalMediaMetadata.pngTextField(type:"iTXt",data:Data([97,0,2,0,0,0,1])) == nil,"unsupported compression flag")
        check(LocalMediaMetadata.pngTextField(type:"tEXt",data:Data(repeating:1,count:LocalMediaMetadata.fieldLimit+1)) == nil,"direct oversized metadata field rejected")
        // Both independently encoded tag270 fixtures contain the exact
        // text by binary oracle. Print only synthetic ImageIO diagnostics if
        // native metadata normalization/omission differs from the raw tag.
        let description = "Synthetic TIFF description\nSecond line"
        for (index, label) in [(5,"JPEG EXIF"), (6,"standalone TIFF")] {
            let source = CGImageSourceCreateWithURL(paths[index] as CFURL, nil)
            let raw = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0,0,nil) as? [String:Any] }
            let tiff = raw?[kCGImagePropertyTIFFDictionary as String] as? [String:Any]
            let native = tiff?[kCGImagePropertyTIFFImageDescription as String] as? String
            let report = LocalMediaMetadata.image(at:paths[index])
            // ImageIO can map the independently encoded TIFF tag270 to
            // IPTC Caption/Abstract and XMP dc:description. These are native
            // semantic aliases, not different source text. Run #26 proved
            // both aliases preserve the exact multiline JPEG description
            // even when the TIFF dictionary has no ImageDescription key.
            let matching = report.fields.filter { field in
                let title = field.title.lowercased()
                return title == "{tiff} / imagedescription"
                    || title == "{iptc} / caption/abstract"
                    || title == "xmp / tiff:imagedescription"
                    || title == "xmp / dc:description"
                    || title.hasPrefix("xmp / dc:description[")
            }
            let diagnostic = "Synthetic \(label) ImageIO TIFF dictionary keys: \(tiff?.keys.sorted() ?? []), raw description: \(String(reflecting: native)); product description candidates: \(matching)\n"
            FileHandle.standardError.write(Data(diagnostic.utf8))
            check(source != nil,"\(label) valid image source")
            check(!matching.isEmpty,"\(label) has a native semantic description alias")
            check(matching.allSatisfy{ $0.value == description },"\(label) actual semantic descriptions all exact and untruncated")

        }
        // Presentation tests: source parser stays exact, aliases are collapsed
        // only at display boundary, and copied values remain byte-exact.
        let summaryRows = [MediaMetadataField(title:"Filename",value:"fixture.jpg"),
                           MediaMetadataField(title:"Created",value:"Dec 25, 2026"),
                           MediaMetadataField(title:"Dimensions",value:"2 × 2 px"),
                           MediaMetadataField(title:"File type",value:"JPEG image"),
                           MediaMetadataField(title:"Modified",value:"Dec 25, 2026"),
                           MediaMetadataField(title:"Location",value:"1°, 2°")]
        let sourceRows = [MediaMetadataField(title:"{TIFF} / ImageDescription",value:description),
                          MediaMetadataField(title:"{IPTC} / Caption/Abstract",value:description),
                          MediaMetadataField(title:"XMP / dc:description[x-default]",value:description),
                          MediaMetadataField(title:"{Exif} / UserComment",value:"Exact: comment [keep punctuation]"),
                          MediaMetadataField(title:"PNG / Prompt",value:"香港\n雨; (exact copy)"),
                          MediaMetadataField(title:"PNG / parameters",value:"Steps: 30; Seed: 42"),
                          MediaMetadataField(title:"{Exif} / ISOSpeedRatings [1]",value:"200"),
                          MediaMetadataField(title:"XMP / mwg-rs:Regions / RegionList [1] / Name",value:"Must not show region"),
                          MediaMetadataField(title:"{MakerApple} / InternalThing",value:"Must not show decoder internals"),
                          MediaMetadataField(title:"AI system version (IPTC)",value:"Test version")]
        let reversedSource = [MediaMetadataField(title:"{Exif} / UserComment",value:"Comment first in source"),
                              MediaMetadataField(title:"{TIFF} / ImageDescription",value:description)]
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:reversedSource).map(\.title)==["Description","User comment"],"default description precedes comment regardless of source order")
        var customized = MediaMetadataPreferences.defaults
        customized.move(from:IndexSet(integer:1),to:0)
        customized.setVisible(false,title:"Description")
        let suiteName = "SwipeGallery.MetadataRegression." + UUID().uuidString
        let suite = UserDefaults(suiteName:suiteName)!
        suite.set(customized.encoded,forKey:MediaMetadataPreferences.storageKey)
        let reopened = MediaMetadataPreferences.decode(UserDefaults(suiteName:suiteName)!.string(forKey:MediaMetadataPreferences.storageKey) ?? "")
        check(reopened == customized && reopened.order.first == "User comment" && !reopened.isVisible("Description"),"local preferences save and reopen")
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:reversedSource,preferences:reopened)==[MediaMetadataField(title:"User comment",value:"Comment first in source")],"hidden fields excluded from display and copy input")
        customized.setVisible(true,title:"Description")
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:reversedSource,preferences:customized).map(\.title)==["User comment","Description"],"user order preserved after restoring visibility")
        let legacy = MediaMetadataPreferences(order:["User comment","User comment","unknown"],hidden:["Description","unknown","Description"])
        let migrated = MediaMetadataPreferences.decode(legacy.encoded)
        check(migrated.order.count == Set(migrated.order).count && migrated.order.count == MediaMetadataPreferences.defaultOrder.count && migrated.order.first == "User comment" && migrated.hidden == ["Description"],"migration repairs duplicate/unknown labels and appends new fields")
        check(MediaMetadataPreferences.decode("not JSON") == .defaults,"invalid storage fails to defaults")
        var invalidMove = reopened
        invalidMove.move(from:IndexSet(integer:999),to:0)
        check(invalidMove == reopened,"invalid reorder leaves state unchanged")
        suite.set(MediaMetadataPreferences.defaults.encoded,forKey:MediaMetadataPreferences.storageKey)
        check(MediaMetadataPreferences.decode(suite.string(forKey:MediaMetadataPreferences.storageKey) ?? "") == .defaults,"reset restores defaults")
        suite.removePersistentDomain(forName:suiteName)
        let basic=MediaMetadataPresentation.basicRows(summaryRows)
        check(basic.map(\.title)==["Filename","Created","Dimensions","File type"],"compact only basic metadata, not modified/location or raw fields")
        let shown=MediaMetadataPresentation.expandedRows(summary:summaryRows,embedded:sourceRows)
        check(shown.filter{$0.title=="Description"}.count==1,"exact semantic aliases collapsed, no redundant EXIF tags")
        check(shown.first==MediaMetadataField(title:"Description",value:description),"actual description first, exact multiline preserved")
        check(shown.contains(.init(title:"User comment",value:"Exact: comment [keep punctuation]")),"comment exact including punctuation")
        check(shown.contains(.init(title:"AI prompt",value:"香港\n雨; (exact copy)")),"prompt exact, Unicode and punctuation retained")
        check(shown.contains(.init(title:"Generation parameters",value:"Steps: 30; Seed: 42")),"generation details not interpreted or truncated")
        check(shown.contains(.init(title:"ISO",value:"200")) && shown.contains(.init(title:"AI system version",value:"Test version")),"readable technical and generation labels")
        check(!shown.contains{ $0.value.contains("Must not show") },"region and internal decoder metadata excluded")
        check(!shown.contains{ $0.title.contains("/") || $0.title.contains("{") || $0.title.contains("[") || $0.title.contains("(IPTC)") },"no raw namespace, slash, brackets, suffixes in UI labels")
        check(shown.contains(.init(title:"Location",value:"1°, 2°")) && !basic.contains{$0.title=="Location"},"location only expanded, no network lookup")
        check(MediaMetadataPresentation.expandedRows(summary: [],embedded: []).isEmpty,"no invented metadata")

        // The Description is a source field, not a visibility dependency.
        // Generate only when a clear separator is present. These are synthetic
        // text examples, never actual user prompts or Photos-library data.
        let combined = "  Film-grain, Hong Kong\nDaylight\n- blurry, low-resolution\nnoise  "
        let positive = "Film-grain, Hong Kong\nDaylight"
        let negative = "blurry, low-resolution\nnoise"
        let combinedRows = [
            MediaMetadataField(title:"PNG / Description",value:combined),
            MediaMetadataField(title:"{TIFF} / ImageDescription",value:combined)
        ]
        let promptRows = MediaMetadataPresentation.expandedRows(summary:[],embedded:combinedRows)
        check(promptRows == [.init(title:"Description",value:combined), .init(title:"AI prompt",value:positive),
                             .init(title:"Negative prompt",value:negative)],"a single line-start dash derives separate prompts and preserves exact description aliases")
        var promptPrefs = MediaMetadataPreferences.defaults
        promptPrefs.setVisible(false,title:"Description")
        promptPrefs.move(from:IndexSet(integer:4),to:0)
        let savedPromptPrefs = MediaMetadataPreferences.decode(promptPrefs.encoded)
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:combinedRows,preferences:savedPromptPrefs) ==
              [.init(title:"Negative prompt",value:negative),.init(title:"AI prompt",value:positive)],"derived prompts remain visible and reorder independently when Description hidden")
        promptPrefs.setVisible(false,title:"AI prompt")
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:combinedRows,preferences:promptPrefs) ==
              [.init(title:"Negative prompt",value:negative)],"AI prompt toggle does not hide negative prompt")
        promptPrefs.setVisible(true,title:"AI prompt")
        promptPrefs.setVisible(false,title:"Negative prompt")
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:combinedRows,preferences:promptPrefs) ==
              [.init(title:"AI prompt",value:positive)],"negative prompt toggle does not hide AI prompt")
        let explicit = combinedRows + [
            .init(title:"PNG / PositivePrompt",value:"Explicit positive"),
            .init(title:"PNG / NegativePrompt",value:"Explicit negative"),
            .init(title:"XMP / NegativePrompt",value:"Explicit negative")
        ]
        let explicitRows = MediaMetadataPresentation.expandedRows(summary:[],embedded:explicit)
        check(explicitRows == [.init(title:"Description",value:combined),
             .init(title:"AI prompt",value:"Explicit positive"),.init(title:"Negative prompt",value:"Explicit negative")],
             "explicit prompts take precedence without duplicate derived or alias rows")
        let partial = MediaMetadataPresentation.expandedRows(summary:[],embedded:combinedRows + [.init(title:"PNG / Prompt",value:"Explicit positive")])
        check(partial == [.init(title:"Description",value:combined),.init(title:"AI prompt",value:"Explicit positive"),
            .init(title:"Negative prompt",value:negative)],"missing explicit negative falls back to clear Description split")
        for (text, pos, neg) in [
            ("Garden - Negative prompt: blur, noise","Garden","blur, noise"),
            ("Garden\r\nNegative prompt: blur","Garden","blur"),
            ("Garden\n-\nblur","Garden","blur"),
            ("東京\n- ぼけ","東京","ぼけ"),
            ("Film-grain\r\nDaylight\r\n-blurry\r\n-noise", "Film-grain\r\nDaylight", "blurry\r\n-noise"),
            ("東京\u{2028}–ぼけ\u{2028}—変形", "東京", "ぼけ\u{2028}—変形"),
            ("Garden\r−noise\r-blur", "Garden", "noise\r-blur"),
            ("one\n- two\n- three", "one", "two\n- three"),
            ("positive\n-2 exposure", "positive", "2 exposure"),
            ("positive\nNegative prompt: blur\n- noise", "positive", "blur\n- noise"),
            ("positive\n  —  glare\n- noise", "positive", "glare\n- noise")
        ] {
            let rows = MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:text)])
            check(rows == [.init(title:"Description",value:text),.init(title:"AI prompt",value:pos),.init(title:"Negative prompt",value:neg)],
                "explicit separator, newline variants and non-ASCII text")
        }
        for text in ["A normal description", "black-and-white", "one - two", "one — two",
                     "- no positive", "positive\n- ", "one\nNegative prompt:\n"] {
            check(MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:text)]) ==
                [.init(title:"Description",value:text)],"inline, absent or empty separators never fabricate prompts")
        }
        let realCombined = LocalMediaMetadata.image(at:paths[7])
        let realCombinedRows = MediaMetadataPresentation.expandedRows(summary:[],embedded:realCombined.fields)
        check(realCombinedRows.contains(.init(title:"Description",value:"Film-grain\n- blur")) &&
            realCombinedRows.contains(.init(title:"AI prompt",value:"Film-grain")) &&
            realCombinedRows.contains(.init(title:"Negative prompt",value:"blur")),
            "actual embedded PNG Description reaches three independent presentation fields")

        let aliases = [MediaMetadataField(title:"{TIFF} / ImageDescription", value:"A\r\nB\r\n-C\r\n-D"),
                       MediaMetadataField(title:"XMP / dc:description[x-default]", value:"A\nB\n-C\n-D")]
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:aliases).filter{$0.title=="AI prompt" || $0.title=="Negative prompt"} ==
              [.init(title:"AI prompt",value:"A\r\nB"),.init(title:"Negative prompt",value:"C\r\n-D")],"line-ending aliases do not suppress equivalent prompt pair; first exact text retained")
        let conflict = aliases + [.init(title:"PNG / Description",value:"Different\n-not same")]
        check(!MediaMetadataPresentation.expandedRows(summary:[],embedded:conflict).contains{$0.title=="AI prompt" || $0.title=="Negative prompt"},"conflicting genuine descriptions are not silently mixed")
        for (index,label) in [(8,"JPEG EXIF"),(9,"TIFF"),(10,"PNG iTXt")] {
            let report = LocalMediaMetadata.image(at: paths[index])
            let rows = MediaMetadataPresentation.expandedRows(summary:[],embedded:report.fields)
            let raw = rows.filter{$0.title=="Description"}
            let positives = rows.filter{$0.title=="AI prompt"}
            let negatives = rows.filter{$0.title=="Negative prompt"}
            check(!raw.isEmpty,"\(label) actual embedded Description reaches readable row")
            if index < 10 {
                check(positives.count == 1 && positives[0].value.replacingOccurrences(of:"\r\n",with:"\n") == "Film-grain\nDaylight" && negatives.count == 1 && negatives[0].value.replacingOccurrences(of:"\r\n",with:"\n") == "blurry\n-noise", "\(label) actual multi-paragraph/no-space metadata splits at first dash")
            } else {
                check(positives == [.init(title:"AI prompt",value:"東京\u{2028}光")] && negatives == [.init(title:"Negative prompt",value:"ぼけ\u{2028}—変形")], "PNG iTXt Unicode separators and dash are exact")
            }
            var prefs = MediaMetadataPreferences.defaults
            prefs.setVisible(false,title:"Description")
            check(MediaMetadataPresentation.expandedRows(summary:[],embedded:report.fields,preferences:prefs).filter{$0.title=="AI prompt" || $0.title=="Negative prompt"} == positives + negatives,"\(label) real derived rows independent from description visibility")
        }
        let ownerShape = "A green hillside under soft daylight.\n-noise, hard shadows, oversaturated\nSteps: 4, Sampler: DPM++ 2M, Seed: 123, Size: 768x1024"
        let ownerShapeRows = MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:ownerShape)])
        check(ownerShapeRows == [.init(title:"Description",value:ownerShape),.init(title:"AI prompt",value:"A green hillside under soft daylight."),.init(title:"Negative prompt",value:"noise, hard shadows, oversaturated"),.init(title:"Generation parameters",value:"Steps: 4, Sampler: DPM++ 2M, Seed: 123, Size: 768x1024")], "neutral exact reported grammar splits without prompt content disclosure")
        let steps = "Steps: 28, Sampler: Euler, CFG scale: 7, Seed: 42"
        let sourceWithSteps = "Garden\nDaylight\n-blur, noise\n" + steps
        let expectedSteps = [MediaMetadataField(title:"Description",value:sourceWithSteps),.init(title:"AI prompt",value:"Garden\nDaylight"),.init(title:"Negative prompt",value:"blur, noise"),.init(title:"Generation parameters",value:steps)]
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:sourceWithSteps)])==expectedSteps,"no-space first dash, line-leading Steps with generation signature splits separate exact suffix")
        var stepsPrefs = MediaMetadataPreferences.defaults; stepsPrefs.setVisible(false,title:"Description"); stepsPrefs.setVisible(false,title:"Generation parameters")
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:sourceWithSteps)],preferences:stepsPrefs)==Array(expectedSteps[1...2]),"prompt visibility independent from Description and generation parameters")
        for text in ["Garden\n-blur\nSteps: 28", "Garden\n-blur\nSteps: climbing stairs", "Garden\n-blur, Steps: 28, Sampler: phrase"] {
            let rows = MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:text)])
            check(!rows.contains{$0.title=="Generation parameters"} && rows.contains{$0.title=="Negative prompt" && $0.value.contains("Steps:")},"ordinary prose/inline/uncorroborated Steps not truncated")
        }
        let explicitGeneration = MediaMetadataPresentation.expandedRows(summary:[],embedded:[.init(title:"Description",value:sourceWithSteps),.init(title:"PNG / parameters",value:"Explicit settings")])
        check(explicitGeneration.filter{$0.title=="Generation parameters"} == [.init(title:"Generation parameters",value:"Explicit settings")],"explicit generation parameters take precedence")
        for (index,label) in [(11,"JPEG"),(12,"TIFF"),(13,"PNG")] {
            let rows = MediaMetadataPresentation.expandedRows(summary:[],embedded:LocalMediaMetadata.image(at:paths[index]).fields)
            check(expectedSteps.allSatisfy{rows.contains($0)},"\(label) real embedded source yields positive, negative, technical settings and exact raw description")
        }
        let actualJPEG = LocalMediaMetadata.image(at: paths[5])
        check(MediaMetadataPresentation.expandedRows(summary:[],embedded:actualJPEG.fields).filter{$0.title=="Description"} == [.init(title:"Description",value:description)],"actual normalized JPEG source produces one exact human label")
        print("PASS \(count) actual LocalMediaMetadata parser and presentation cases")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='swipe-metadata-qa-') as td:
    t=Path(td)
    fixtures=[]
    for i, chunks in enumerate((valid,bad,bomb,many,[])):
        p=t/f'{i}.png';p.write_bytes(png(chunks));fixtures.append(p)
    for filename,data,is_jpeg in (("description.jpg",exif_jpeg(),True),("description.tiff",standalone_tiff(),False)):
        assert_raw_description(data,is_jpeg)
        path=t/filename; path.write_bytes(data); fixtures.append(path)
    path=t/"combined-description.png"; path.write_bytes(png([chunk(b"tEXt",b"Description\x00Film-grain\n- blur")])); fixtures.append(path)
    prompt_description=b"Film-grain\r\nDaylight\r\n-blurry\r\n-noise\x00"
    for filename,data,is_jpeg in (("prompt-description.jpg",exif_jpeg(prompt_description),True),("prompt-description.tiff",standalone_tiff(prompt_description),False)):
        assert_raw_description(data,is_jpeg,prompt_description)
        path=t/filename; path.write_bytes(data); fixtures.append(path)
    path=t/"unicode-prompt.png"; path.write_bytes(png([chunk(b"iTXt",b"Description\x00\x00\x00\x00\x00"+"東京\u2028光\u2028–ぼけ\u2028—変形".encode())])); fixtures.append(path)
    steps_desc=b"Garden\nDaylight\n-blur, noise\nSteps: 28, Sampler: Euler, CFG scale: 7, Seed: 42\x00"
    for filename,data,is_jpeg in (("steps.jpg",exif_jpeg(steps_desc),True),("steps.tiff",standalone_tiff(steps_desc),False)):
        assert_raw_description(data,is_jpeg,steps_desc); path=t/filename; path.write_bytes(data); fixtures.append(path)
    path=t/"steps.png";path.write_bytes(png([chunk(b"tEXt",b"Description\x00"+steps_desc[:-1])]));fixtures.append(path)
    print("PASS binary oracle: both independent JPEG EXIF and TIFF tag270 carry exact multiline ASCII + NUL", flush=True)
    if fixtures_only:
        # Optional independent local decoder; not a CI dependency.
        try:
            from PIL import Image
        except ImportError:
            print("Independent Pillow oracle not available");sys.exit(0)
        for path in fixtures[5:7]:
            with Image.open(path) as image:
                image.load()
                assert image.size==(2,2)
                assert image.getexif()[270] == description[:-1].decode("ascii")
        print("PASS Pillow decodes both 2x2 images and exact multiline tag270")
        sys.exit(0)
    if not swift:
        print("NOT RUN: swiftc/ImageIO/Compression macOS runtime unavailable");sys.exit(77)
    before=[hashlib.sha256(p.read_bytes()).hexdigest() for p in fixtures]
    unit=t/'MetadataRegression.swift'
    unit.write_text('import Foundation\nimport ImageIO\nimport Compression\n'+src[start:end]+harness)
    executable=t/'metadata-test'
    subprocess.run([swift,'-parse-as-library',str(unit),'-o',str(executable)],check=True)
    subprocess.run([str(executable),*map(str,fixtures)],check=True)
    assert before==[hashlib.sha256(p.read_bytes()).hexdigest() for p in fixtures], "synthetic input mutated"
    print("PASS all eight synthetic image inputs byte-identical")
