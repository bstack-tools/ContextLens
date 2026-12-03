import AppKit
import ApplicationServices
import CoreText

_ = NSApplication.shared
let args=CommandLine.arguments
let command=args.count>1 ? args[1] : "tree"
let options=args.count>2 ? (try JSONSerialization.jsonObject(with:Data(args[2].utf8)) as? [String:Any] ?? [:]) : [:]
func finish(_ value:[String:Any],_ status:Int32=0)->Never {print(String(data:try! JSONSerialization.data(withJSONObject:value,options:[.sortedKeys]),encoding:.utf8)!);exit(status)}
func drain(_ seconds:Double=0.2){RunLoop.current.run(until:Date().addingTimeInterval(seconds))}
if command=="display" {
    let display=CGMainDisplayID()
    let modes=CGDisplayCopyAllDisplayModes(display,nil) as? [CGDisplayMode] ?? []
    let requestedWidth=options["width"] as? Int
    let candidates=modes.filter{(requestedWidth == nil || $0.width == requestedWidth) && $0.width>=1440 && $0.height>=900 && $0.width<=1920 && $0.height<=1200}.sorted{$0.width*$0.height > $1.width*$1.height}
    var status:CGError?
    if let mode=candidates.first {
        var configuration:CGDisplayConfigRef?
        status=CGBeginDisplayConfiguration(&configuration)
        if status == .success,let configuration {
            status=CGConfigureDisplayWithDisplayMode(configuration,display,mode,nil)
            if status == .success {status=CGCompleteDisplayConfiguration(configuration,.forSession)}
            else{CGCancelDisplayConfiguration(configuration)}
        }
    }
    finish(["modes":modes.map{["width":$0.width,"height":$0.height,"pixelWidth":$0.pixelWidth,"pixelHeight":$0.pixelHeight]},"setStatus":status?.rawValue ?? -1,"screens":NSScreen.screens.map{["width":$0.frame.width,"height":$0.frame.height,"scale":$0.backingScaleFactor]}])
}
guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else{finish(["blocked":"Existing Accessibility/input access unavailable; no permission requested"],2)}
guard let running=NSWorkspace.shared.runningApplications.first(where:{$0.bundleIdentifier=="dev.contextlens.app"}) else{finish(["error":"Candidate not running"],3)}
guard running.bundleURL?.path.contains("/unpacked/ContextLens.app")==true else{finish(["error":"Refusing an unexpected application copy"],4)}
let app=AXUIElementCreateApplication(running.processIdentifier)
AXUIElementSetMessagingTimeout(app,3)
func get(_ e:AXUIElement,_ key:String)->CFTypeRef?{var v:CFTypeRef?;AXUIElementCopyAttributeValue(e,key as CFString,&v);return v}
let windows=get(app,kAXWindowsAttribute) as? [AXUIElement] ?? []
var nodes:[AXUIElement]=[];var rows:[[String:Any]]=[]
func walk(_ e:AXUIElement,_ depth:Int,_ parent:Int){
    guard depth<18 && nodes.count<2200 else{return}
    let id=nodes.count;nodes.append(e)
    var row:[String:Any]=["index":id,"depth":depth,"parent":parent]
    for key in [kAXRoleAttribute,kAXTitleAttribute,kAXDescriptionAttribute,kAXValueAttribute,kAXPlaceholderValueAttribute,kAXIdentifierAttribute,kAXHelpAttribute] {
        if let s=get(e,key) as? String {row[key]=s}
    }
    for key in [kAXEnabledAttribute,kAXSelectedAttribute,kAXFocusedAttribute] {if let b=get(e,key) as? NSNumber{row[key]=b}}
    if let p=get(e,kAXPositionAttribute),CFGetTypeID(p)==AXValueGetTypeID(){var v=CGPoint.zero;if AXValueGetValue(p as! AXValue,.cgPoint,&v){row["x"]=v.x;row["y"]=v.y}}
    if let p=get(e,kAXSizeAttribute),CFGetTypeID(p)==AXValueGetTypeID(){var v=CGSize.zero;if AXValueGetValue(p as! AXValue,.cgSize,&v){row["width"]=v.width;row["height"]=v.height}}
    var actions:CFArray?;if AXUIElementCopyActionNames(e,&actions) == .success{row["actions"]=actions as? [String] ?? []}
    rows.append(row)
    for child in get(e,kAXChildrenAttribute) as? [AXUIElement] ?? []{walk(child,depth+1,id)}
}
for window in windows{walk(window,0,-1)}
if command=="tree"{finish(["pid":running.processIdentifier,"nodes":rows])}
func area(_ window:AXUIElement)->Double {guard let raw=get(window,kAXSizeAttribute),CFGetTypeID(raw)==AXValueGetTypeID() else{return 0};var size=CGSize.zero;AXValueGetValue(raw as! AXValue,.cgSize,&size);return size.width*size.height}
let mainWindow=windows.max(by:{area($0)<area($1)})
func activate(_ window:AXUIElement?=nil){running.activate(options:[]);if let window{AXUIElementPerformAction(window,kAXRaiseAction as CFString)};drain(0.3)}
func chosen()->Int? {
    if let i=options["index"] as? Int, nodes.indices.contains(i){return i}
    let text=options["text"] as? String ?? ""
    let role=options["role"] as? String
    let exact=options["exact"] as? Bool ?? true
    let hits=rows.indices.filter{i in
        if (rows[i][kAXEnabledAttribute] as? Bool)==false{return false}
        if let role,rows[i][kAXRoleAttribute] as? String != role{return false}
        if options["actionable"] as? Bool ?? true, !(rows[i]["actions"] as? [String] ?? []).contains(kAXPressAction){return false}
        return [kAXTitleAttribute,kAXDescriptionAttribute,kAXValueAttribute,kAXPlaceholderValueAttribute].contains{key in
            guard let value=rows[i][key] as? String else{return false};return exact ? value==text : value.localizedCaseInsensitiveContains(text)
        }
    }
    let n=options["nth"] as? Int ?? 0
    return hits.indices.contains(n) ? hits[n] : nil
}

func recordingStopGeometry(in window: CGRect) -> [String: Any]? {
    let hits = rows.filter { row in
        row[kAXRoleAttribute] as? String == kAXButtonRole
            && (row["actions"] as? [String] ?? []).contains(kAXPressAction)
            && [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].contains { row[$0] as? String == "Stop" }
    }
    guard hits.count == 1, let button = hits.first,
          let x = button["x"] as? CGFloat, let y = button["y"] as? CGFloat,
          let width = button["width"] as? CGFloat, let height = button["height"] as? CGFloat else { return nil }
    let frame = CGRect(x: x, y: y, width: width, height: height)
    guard !frame.isEmpty, window.contains(frame),
          let display = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { return nil }

    // Match the signed candidate's LensButtonStyle label.
    let systemFont = NSFont.systemFont(ofSize: 13.5, weight: .bold)
    guard let descriptor = systemFont.fontDescriptor.withDesign(.rounded),
          let font = NSFont(descriptor: descriptor, size: 13.5) else { return nil }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Stop", attributes: [.font: font]))
    let ink = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
    return [
        "windowSize": ["width": window.width, "height": window.height],
        "stopBounds": ["x": frame.minX - window.minX, "y": frame.minY - window.minY,
                       "width": frame.width, "height": frame.height],
        "labelInk": ["width": ink.width, "height": ink.height],
        "displayWidth": display.width,
    ]
}
func key(_ code:CGKeyCode,_ flags:CGEventFlags=[]){for down in [true,false]{let e=CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:down)!;e.flags=flags;e.post(tap:.cghidEventTap)};drain()}
if command=="resize" {
    guard let main=mainWindow else{finish(["error":"No window"],5)}
    var point=CGPoint(x:options["x"] as? Double ?? 40,y:options["y"] as? Double ?? 40)
    var size=CGSize(width:options["width"] as? Double ?? 1320,height:options["height"] as? Double ?? 860)
    let a=AXUIElementSetAttributeValue(main,kAXPositionAttribute as CFString,AXValueCreate(.cgPoint,&point)!)
    let b=AXUIElementSetAttributeValue(main,kAXSizeAttribute as CFString,AXValueCreate(.cgSize,&size)!)
    finish(["positionStatus":a.rawValue,"sizeStatus":b.rawValue])
}
if command=="press" {
    guard let i=chosen() else{finish(["error":"Control not found","query":options],6)}
    let label=options["text"] as? String ?? ""
    guard !["Allow","Open Anyway","Open Settings","Open System Settings","Check Access"].contains(label) else{finish(["blocked":"Security/privacy approval control refused"],7)}
    let status=AXUIElementPerformAction(nodes[i],kAXPressAction as CFString);drain(0.4)
    finish(["status":status.rawValue,"index":i,"label":label],status == .success ? 0:8)
}
if command=="type" {
    guard let i=chosen(),let text=options["value"] as? String else{finish(["error":"Text control unavailable"],9)}
    var root=i
    while let parent=rows[root]["parent"] as? Int,parent>=0{root=parent}
    activate(nodes[root]);AXUIElementSetAttributeValue(nodes[i],kAXFocusedAttribute as CFString,kCFBooleanTrue);drain()
    if let x=rows[i]["x"] as? Double,let y=rows[i]["y"] as? Double,let width=rows[i]["width"] as? Double,let height=rows[i]["height"] as? Double {
        let point=CGPoint(x:x+min(width/2,30),y:y+height/2)
        for type:CGEventType in [.leftMouseDown,.leftMouseUp]{CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap)};drain()
    }
    NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string)
    key(0,.maskCommand)
    key(9,.maskCommand);drain(0.3)
    var actual=get(nodes[i],kAXValueAttribute) as? String ?? ""
    if actual != text {AXUIElementSetAttributeValue(nodes[i],kAXValueAttribute as CFString,text as CFString);AXUIElementPerformAction(nodes[i],kAXConfirmAction as CFString);drain();actual=get(nodes[i],kAXValueAttribute) as? String ?? ""}
    key(48);drain(0.5)
    finish(["requested":text,"actualValue":actual,"index":i],actual==text ? 0:15)
}
if command=="keys" {
    activate();let code=options["code"] as? Int ?? 53
    var flags:CGEventFlags=[];if options["command"] as? Bool == true{flags.insert(.maskCommand)};if options["shift"] as? Bool == true{flags.insert(.maskShift)}
    key(CGKeyCode(code),flags);finish(["posted":true])
}
if command=="snapshot" {
    guard CGPreflightScreenCaptureAccess(),let file=options["file"] as? String else{finish(["blocked":"Existing Screen Recording permission or destination unavailable"],12)}
    let title=options["title"] as? String
    let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    let candidates=list.filter{($0[kCGWindowOwnerPID as String] as? Int32)==running.processIdentifier && (title == nil || ($0[kCGWindowName as String] as? String)==title)}
    func windowArea(_ item:[String:Any])->Double{guard let b=item[kCGWindowBounds as String] as? [String:Any] else{return 0};return (b["Width"] as? Double ?? 0)*(b["Height"] as? Double ?? 0)}
    guard let target=candidates.max(by:{windowArea($0)<windowArea($1)}),let id=target[kCGWindowNumber as String] as? Int else{finish(["error":"Selected candidate window not found; no substitute"],13)}
    var geometry: [String: Any]?
    if options["recordingStop"] as? Bool == true,
       let bounds = target[kCGWindowBounds as String] as? [String: Any],
       let window = CGRect(dictionaryRepresentation: bounds as CFDictionary) {
        geometry = recordingStopGeometry(in: window)
    }
    let task=Process();task.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture");task.arguments=["-x","-o","-l",String(id),file];try task.run();task.waitUntilExit()
    var result: [String: Any] = ["file":file,"id":id,"bounds":target[kCGWindowBounds as String] ?? [:],"exitCode":task.terminationStatus]
    if let geometry { result["recordingStop"] = geometry }
    finish(result,task.terminationStatus)
}
if command=="drag" {
    activate(mainWindow);guard let a=options["from"] as? [Double],let b=options["to"] as? [Double],a.count==2,b.count==2 else{finish(["error":"Invalid geometry"],10)}
    let start=CGPoint(x:a[0],y:a[1]),end=CGPoint(x:b[0],y:b[1])
    CGEvent(mouseEventSource:nil,mouseType:.leftMouseDown,mouseCursorPosition:start,mouseButton:.left)?.post(tap:.cghidEventTap);drain(0.08)
    for i in 1...14{let f=Double(i)/14;let point=CGPoint(x:start.x+(end.x-start.x)*f,y:start.y+(end.y-start.y)*f);CGEvent(mouseEventSource:nil,mouseType:.leftMouseDragged,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap);drain(0.025)}
    CGEvent(mouseEventSource:nil,mouseType:.leftMouseUp,mouseCursorPosition:end,mouseButton:.left)?.post(tap:.cghidEventTap);drain(0.5);finish(["posted":true])
}
if command=="click" {
    activate(mainWindow);guard let point=options["point"] as? [Double],point.count==2 else{finish(["error":"Invalid point"],14)}
    for type:CGEventType in [.leftMouseDown,.leftMouseUp]{CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:CGPoint(x:point[0],y:point[1]),mouseButton:.left)?.post(tap:.cghidEventTap)};drain();finish(["posted":true])
}
finish(["error":"Unknown command"],11)
