import Foundation
@main struct ActionReleaseTests {
 static func main() {
  let g = GalleryNavigationMotion(size: CGSize(width: 200,height: 50), count: 4)
  let a = GalleryActionReleaseContext(identity:"recordA",geometry:g,enabled:[true,false,true,true],identifiers:["delete","return","rate","keep"])
  func p(_ x: CGFloat,_ y: CGFloat = 25) -> CGPoint { CGPoint(x:x,y:y) }
  func expect(_ result: Int?, _ expected: Int?,_ label: String) { precondition(result == expected,label) }
  expect(a.release(origin:a,start:p(25),location:p(25)),0,"deliberate tap")
  expect(a.release(origin:a,start:p(25),location:p(175)),3,"valid drag release")
  expect(a.release(origin:a,start:p(25),location:p(75)),nil,"disabled target")
  expect(a.release(origin:a,start:p(75),location:p(175)),nil,"disabled start")
  expect(a.release(origin:a,start:p(25),location:p(175,70)),nil,"outside vertical")
  expect(a.release(origin:a,start:p(25),location:p(205)),nil,"outside horizontal")
  expect(a.release(origin:a,start:p(-5),location:p(175)),nil,"outside start")
  expect(a.release(origin:nil,start:p(25),location:p(175)),nil,"canceled or no snapshot")
  let b = GalleryActionReleaseContext(identity:"recordB",geometry:g,enabled:a.enabled,identifiers:a.identifiers)
  expect(b.release(origin:a,start:p(25),location:p(175)),nil,"asset changed")
  let c = GalleryActionReleaseContext(identity:a.identity,geometry:g,enabled:[true,true,true,true],identifiers:a.identifiers)
  expect(c.release(origin:a,start:p(25),location:p(175)),nil,"availability changed")
  let d = GalleryActionReleaseContext(identity:a.identity,geometry:.init(size:CGSize(width:210,height:50),count:4),enabled:a.enabled,identifiers:a.identifiers)
  expect(d.release(origin:a,start:p(25),location:p(175)),nil,"layout changed")
  let e = GalleryActionReleaseContext(identity:a.identity,geometry:g,enabled:a.enabled,identifiers:["keep","return","rate","delete"])
  expect(e.release(origin:a,start:p(25),location:p(175)),nil,"actions reordered")
  print("PASS 12 actual momentary release geometry and safety cases")
 }
}
