// macOS development tool; product assets/UI remain platform independent.
// Reuses the exact licensed Material glyphs composed by DocSafeMark.
import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let fm = FileManager.default
func target(_ path: String) -> URL { root.appendingPathComponent(path) }
func write(_ text: String, _ path: String) throws {
    let url=target(path)
    try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    try text.write(to:url,atomically:true,encoding:.utf8)
}
let data = try Data(contentsOf: target("assets/brand/brand.json"))
let spec = try JSONSerialization.jsonObject(with:data) as! [String:Any]
let colors = spec["colors"] as! [String:String]
let canvas = CGFloat((spec["launcherCanvas"] as! NSNumber).doubleValue)
let radius = CGFloat((spec["safeRadius"] as! NSNumber).doubleValue)
let fontURL = target(".toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf")
guard let provider=CGDataProvider(url:fontURL as CFURL),let font=CGFont(provider) else {fatalError("Pinned MaterialIcons font unavailable")}
func number(_ n:CGFloat)->String { String(format:"%.5f",Double(n)) }
func color(_ hex:String)->CGColor {
    let value=UInt32(hex,radix:16)!
    return CGColor(red:CGFloat((value>>16)&255)/255,green:CGFloat((value>>8)&255)/255,blue:CGFloat(value&255)/255,alpha:1)
}
struct Layer {let path:CGPath;let hex:String}
var original=[Layer]()
for entry in spec["materialGlyphs"] as! [[String:Any]] {
    let point=UInt32(entry["codepoint"] as! String,radix:16)!
    let size=CGFloat((entry["size"] as! NSNumber).doubleValue)
    let x=CGFloat((entry["x"] as! NSNumber).doubleValue),y=CGFloat((entry["y"] as! NSNumber).doubleValue)
    let face=CTFontCreateWithGraphicsFont(font,size,nil,nil)
    let attributed=NSAttributedString(string:String(UnicodeScalar(point)!),attributes:[NSAttributedString.Key(kCTFontAttributeName as String):face])
    let line=CTLineCreateWithAttributedString(attributed)
    let runs=CTLineGetGlyphRuns(line) as! [CTRun]
    guard let run=runs.first else {fatalError("Missing Material glyph")}
    var glyph=CGGlyph();CTRunGetGlyphs(run,CFRange(location:0,length:1),&glyph)
    guard glyph != 0,let path=CTFontCreatePathForGlyph(face,glyph,nil) else {fatalError("Missing glyph outline")}
    var flip=CGAffineTransform(a:1,b:0,c:0,d:-1,tx:x,ty:y+CTFontGetAscent(face))
    original.append(Layer(path:path.copy(using:&flip)!,hex:entry["color"] as! String))
}
let bounds=original.reduce(CGRect.null){$0.union($1.path.boundingBoxOfPath)}
let scale=radius/hypot(bounds.width/2,bounds.height/2)
var fit=CGAffineTransform(a:scale,b:0,c:0,d:scale,tx:canvas/2-bounds.midX*scale,ty:canvas/2-bounds.midY*scale)
let layers=original.map{Layer(path:$0.path.copy(using:&fit)!,hex:$0.hex)}
func svgPath(_ path:CGPath)->String {
    var commands=[String]()
    path.applyWithBlock { pointer in
        let e=pointer.pointee,p=e.points
        func point(_ i:Int)->String {"\(number(p[i].x)),\(number(p[i].y))"}
        switch e.type {
        case .moveToPoint:commands.append("M"+point(0))
        case .addLineToPoint:commands.append("L"+point(0))
        case .addQuadCurveToPoint:commands.append("Q"+point(0)+" "+point(1))
        case .addCurveToPoint:commands.append("C"+point(0)+" "+point(1)+" "+point(2))
        case .closeSubpath:commands.append("Z")
        @unknown default:fatalError("Unsupported vector element")
        }
    }
    return commands.joined(separator:" ")
}
let paths=layers.map{($0.hex,svgPath($0.path))}
let svg="""
<svg xmlns="http://www.w3.org/2000/svg" width="108" height="108" viewBox="0 0 108 108">
<title>DocSafe document, shield and white lock</title>
<defs><linearGradient id="gold" x2="1" y2="1"><stop stop-color="#\(colors["accentHighlight"]!)"/><stop offset=".56" stop-color="#\(colors["accent"]!)"/><stop offset="1" stop-color="#\(colors["accentDeep"]!)"/></linearGradient></defs>
<path fill="url(#gold)" d="M0,0H108V108H0Z"/>
\(paths.map{"<path fill=\"#\($0.0)\" d=\"\($0.1)\"/>"}.joined(separator:"\n"))
</svg>
"""
try write(svg+"\n","assets/brand/docsafe-icon.svg")
let vector="""
<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
\(paths.map{"  <path android:fillColor=\"#\($0.0)\" android:pathData=\"\($0.1)\"/>"}.joined(separator:"\n"))
</vector>
"""
try write(vector+"\n","apps/docorg/android/app/src/main/res/drawable/docsafe_icon_foreground.xml")
try write("""
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
  <gradient android:angle="315" android:startColor="#\(colors["accentHighlight"]!)" android:centerColor="#\(colors["accent"]!)" android:endColor="#\(colors["accentDeep"]!)" />
</shape>
"""+"\n","apps/docorg/android/app/src/main/res/drawable/docsafe_icon_background.xml")
for name in ["ic_launcher","ic_launcher_round"] {
    try write("""
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@drawable/docsafe_icon_background" />
  <foreground android:drawable="@drawable/docsafe_icon_foreground" />
</adaptive-icon>
"""+"\n","apps/docorg/android/app/src/main/res/mipmap-anydpi-v26/\(name).xml")
}
var dart="// Generated from assets/brand/brand.json by tools/render_brand_icons.swift.\nimport 'package:flutter/material.dart';\n\n"
for name in ["ink","panel","muted","accent","accentHighlight","accentDeep","brandPrimaryContainer","disabledForeground","disabledSurface"] {
    dart += "const \(name) = Color(0xFF\(colors[name]!));\n"
}
try write(dart,"apps/docorg/lib/brand/brand_colors.dart")
try write("<resources>\n  <color name=\"docsafe_accent\">#\(colors["accent"]!)</color>\n  <color name=\"docsafe_ink\">#\(colors["ink"]!)</color>\n  <color name=\"docsafe_disabled_foreground\">#\(colors["disabledForeground"]!)</color>\n  <color name=\"docsafe_disabled_surface\">#\(colors["disabledSurface"]!)</color>\n</resources>\n","apps/docorg/android/app/src/main/res/values/docsafe_brand_colors.xml")
func raster(_ pixels:Int,_ path:String,round:Bool=false) throws {
    let alpha=round ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast
    guard let context=CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:pixels*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:alpha.rawValue) else {fatalError("Icon bitmap unavailable")}
    context.translateBy(x:0,y:CGFloat(pixels));context.scaleBy(x:CGFloat(pixels)/canvas,y:-CGFloat(pixels)/canvas)
    if round {context.addEllipse(in:CGRect(x:0,y:0,width:canvas,height:canvas));context.clip()}
    let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[color(colors["accentHighlight"]!),color(colors["accent"]!),color(colors["accentDeep"]!)] as CFArray,locations:[0,0.56,1])!
    context.drawLinearGradient(gradient,start:CGPoint(x:0,y:0),end:CGPoint(x:canvas,y:canvas),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    for layer in layers {context.setFillColor(color(layer.hex));context.addPath(layer.path);context.fillPath()}
    let url=target(path);try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    guard let image=context.makeImage(),let output=CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil) else {fatalError("Icon output unavailable")}
    CGImageDestinationAddImage(output,image,nil)
    guard CGImageDestinationFinalize(output) else {fatalError("Icon encoding failed")}
}
for (density,size) in [("mdpi",48),("hdpi",72),("xhdpi",96),("xxhdpi",144),("xxxhdpi",192)] {
    try raster(size,"apps/docorg/android/app/src/main/res/mipmap-\(density)/ic_launcher.png")
    try raster(size,"apps/docorg/android/app/src/main/res/mipmap-\(density)/ic_launcher_round.png",round:true)
}
let catalog=try JSONSerialization.jsonObject(with:Data(contentsOf:target("apps/docorg/ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json"))) as! [String:Any]
for image in catalog["images"] as! [[String:String]] {
    guard let file=image["filename"],let size=image["size"],let scale=image["scale"] else {continue}
    guard !file.contains("/") else {fatalError("Invalid app icon path")}
    let pixels=Int((Double(size.components(separatedBy:"x")[0])!*Double(scale.dropLast())!).rounded())
    try raster(pixels,"apps/docorg/ios/Runner/Assets.xcassets/AppIcon.appiconset/"+file)
}
for size in [192,512] {
    try raster(size,"apps/docorg/web/icons/Icon-\(size).png")
    try raster(size,"apps/docorg/web/icons/Icon-maskable-\(size).png")
}
try raster(32,"apps/docorg/web/favicon.png")
try raster(512,"assets/brand/docsafe-icon-512.png")
let license=try String(contentsOf:target(".toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons_LICENSE.txt"),encoding:.utf8)
try write(license,"assets/brand/MATERIAL_ICONS_LICENSE.txt")
print("Generated shared brand colors, SVG, Android adaptive/legacy, iOS and web icons; native glyph radius \(radius)/108")
