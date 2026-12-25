#!/usr/bin/env python3
"""Run the actual extracted product metadata parser with synthetic files on macOS.
No Photos, no internet, no real assets. Use same exact PhotosMedia.swift for CI.
"""
from pathlib import Path
import shutil, subprocess, struct, tempfile, zlib, sys, hashlib
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
src=(root/'SwipeGallery/PhotosMedia.swift').read_text()
start=src.index('struct MediaMetadataField:')
end=src.index('struct CropPreparation',start)
swift=shutil.which("swiftc")
if not swift:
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
        // Actual ImageIO JPEG TIFF path, no Photos editing or external source.
        let jpeg=paths[0].deletingLastPathComponent().appendingPathComponent("synthetic-exif.jpg")
        let context=CGContext(data:nil,width:2,height:2,bitsPerComponent:8,bytesPerRow:8,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        let image=context.makeImage()!
        let writer=CGImageDestinationCreateWithURL(jpeg as CFURL,"public.jpeg" as CFString,1,nil)!
        CGImageDestinationAddImage(writer,image,[kCGImagePropertyTIFFDictionary as String:[kCGImagePropertyTIFFImageDescription as String:"Synthetic TIFF description\nSecond line"]] as CFDictionary)
        check(CGImageDestinationFinalize(writer),"synthetic TIFF metadata fixture written")
        let report=LocalMediaMetadata.image(at:jpeg)
        check(report.fields.contains{ $0.title.contains("ImageDescription") && $0.value == "Synthetic TIFF description\nSecond line" },"actual TIFF ImageDescription read untruncated")
        print("PASS \(count) actual LocalMediaMetadata parser cases")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='swipe-metadata-qa-') as td:
    t=Path(td)
    fixtures=[]
    for i, chunks in enumerate((valid,bad,bomb,many,[])):
        p=t/f'{i}.png';p.write_bytes(png(chunks));fixtures.append(p)
    before=[hashlib.sha256(p.read_bytes()).hexdigest() for p in fixtures]
    unit=t/'MetadataRegression.swift'
    unit.write_text('import Foundation\nimport ImageIO\nimport Compression\n'+src[start:end]+harness)
    executable=t/'metadata-test'
    subprocess.run([swift,'-parse-as-library',str(unit),'-o',str(executable)],check=True)
    subprocess.run([str(executable),*map(str,fixtures)],check=True)
    assert before==[hashlib.sha256(p.read_bytes()).hexdigest() for p in fixtures], "synthetic input mutated"
    print("PASS all five synthetic PNG inputs byte-identical")
