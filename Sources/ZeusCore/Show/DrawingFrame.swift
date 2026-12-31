import Foundation

/// The part of a drawing Zeus supplies itself: the title, captions, labels, highlighting, easing, timing and fit.
///
/// A model that writes a whole page spends minutes deciding those. Asked only for the words, the parts and how they
/// move, it answers in well under a minute, and the text can no longer run into the drawing. The finished page goes
/// through `DrawingPage` like any other, so nothing in a reply is trusted because of where it stands.
public enum DrawingFrame {
    static let maxSubject = 400

    /// What to ask the model. The subject stays on its own line, however it was typed.
    public static func request(subject: String) -> String {
        let line = subject.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return prompt.replacingOccurrences(of: "{{SUBJECT}}", with: String(line.prefix(maxSubject)))
    }

    /// Puts the four pieces of a reply into the frame. Anything around them, such as a code fence, is ignored.
    public static func page(reply: String) throws(DrawingPage.Rejection) -> DrawingPage {
        guard reply.utf8.count <= DrawingPage.maxBytes else {
            throw refused(.size, "The reply is over \(DrawingPage.maxBytes / 1024) KB. Draw it with less markup.")
        }
        guard let titleEnd = reply.range(of: "</title>", options: .caseInsensitive),
              let titleStart = reply.range(of: "<title>", options: [.caseInsensitive, .backwards], range: reply.startIndex..<titleEnd.lowerBound)
        else { throw missing("<title>") }
        let title = reply[titleStart.upperBound..<titleEnd.lowerBound]

        let drawing = reply.range(of: "<svg", options: .caseInsensitive, range: titleEnd.upperBound..<reply.endIndex)
        let beats = script(in: reply[titleEnd.upperBound..<(drawing?.lowerBound ?? reply.endIndex)])
        guard let beats else { throw missing("beats <script>") }
        guard let drawing else { throw missing("<svg>") }
        // Up to the pose, so that a note holding the words "</svg>" does not end the drawing early.
        let poseStart = reply.range(of: "<script", options: .caseInsensitive, range: drawing.upperBound..<reply.endIndex)?.lowerBound ?? reply.endIndex
        guard let tagEnd = reply.range(of: ">", range: drawing.upperBound..<poseStart),
              let artEnd = reply.range(of: "</svg>", options: [.caseInsensitive, .backwards], range: tagEnd.upperBound..<poseStart)
        else { throw missing("<svg>") }
        guard let pose = script(in: reply[poseStart...]) else { throw missing("pose <script>") }

        if reply.range(of: "<style", options: .caseInsensitive, range: titleEnd.upperBound..<drawing.lowerBound) != nil {
            throw refused(.style, "A <style> outside the <svg> is lost. Put the colours on the shapes.")
        }
        let parts = reply[tagEnd.upperBound..<artEnd.lowerBound]
        if parts.range(of: "<svg", options: .caseInsensitive) != nil {
            throw refused(.shape, "The reply must hold exactly one <svg>. Use a <g> inside it.")
        }
        if parts.range(of: #"\bid\s*=\s*["']?z-"#, options: [.regularExpression, .caseInsensitive]) != nil {
            throw refused(.attribute, "Ids that start with z- belong to Zeus. Rename those parts.")
        }
        return try DrawingPage(modelHTML: [
            head, "<g id=\"z-art\"", looks(of: reply[drawing.upperBound..<tagEnd.lowerBound]), ">\n", String(parts), afterParts, escaped(title), afterTitle,
            "<script>", String(beats), "</script>\n<script>", String(pose), "</script>\n", afterScript,
        ].joined())
    }

    /// The inside of the first script, whatever attributes its tag has.
    private static func script(in text: Substring) -> Substring? {
        guard let start = text.range(of: #"<script\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]),
              let end = text.range(of: "</script>", options: .caseInsensitive, range: start.upperBound..<text.endIndex) else { return nil }
        return text[start.upperBound..<end.lowerBound]
    }

    /// Colours and lines set on the whole drawing. They move to the group that holds the parts.
    private static func looks(of tag: Substring) -> String {
        let pattern = #"\s(?:fill|fill-rule|stroke|stroke-width|stroke-linecap|stroke-linejoin|stroke-miterlimit)\s*=\s*(?:"[^"]*"|'[^']*')"#
        var rest = tag, found = ""
        while let match = rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
            found += " " + rest[match].trimmingCharacters(in: .whitespacesAndNewlines)
            rest = rest[match.upperBound...]
        }
        return found
    }

    private static func missing(_ piece: String) -> DrawingPage.Rejection {
        refused(.shape, "The reply has no complete \(piece). Send the <title>, the beats <script>, the <svg> and the pose <script>, in that order.")
    }

    private static func refused(_ rule: DrawingPage.Rule, _ detail: String) -> DrawingPage.Rejection {
        DrawingPage.Rejection(refusals: [.init(rule: rule, detail: detail)])
    }

    private static func escaped(_ text: Substring) -> String {
        var plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The ampersand comes last, so that a code is read once and never twice.
        for (code, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] {
            plain = plain.replacingOccurrences(of: code, with: character)
        }
        return plain.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: The request

    static let prompt = #"""
    You draw one animated picture that explains how something works. Zeus already supplies the title, captions, labels, highlighting, easing and timing. You supply only the words, the parts and the motion.

    Subject: {{SUBJECT}}

    Someone watching with the sound off should recognise the subject at first glance, see how it works, and be able to explain it to a friend.

    Reply with exactly these four pieces, in this order, and nothing else:

    <title>...</title>

    <script>
    const beats = [ {say:"...", seconds:5, from:{a:0}, to:{a:0}, focus:"part-id", label:"Part name", labelAt:[x,y]}, ... ];
    </script>

    <svg>
    <g id="part-id"> ...shapes... </g>
    ...
    </svg>

    <script>
    function pose(q) { ... }
    </script>

    Title: at most eight words. Write the title, every say and every label in the language of the subject.

    Beats: five to seven. say is one spoken sentence of at most 22 words. from and to give every driving value at the start and end of the beat, and each beat starts where the last one ended. focus is the id of one <g>. labelAt is an empty spot near that part; leave label out when it adds nothing.

    Parts: one top-level <g id> per real part, back to front. Clean flat technical drawing, confident dark outlines, a small palette with one strong colour for each part that matters, solid fills, real proportions. The subject itself, not empty space, fills x 80 to 1520 and y 110 to 780; nothing outside it. Make the place where the action happens big, and draw enough real detail (teeth, rims, spokes, bolts, housings) that it could only be this thing. Draw static shapes directly as SVG markup. No text in the drawing.

    Motion: pose(q) places every moving part from the driving values, using the real geometry, so joined parts stay joined, nothing passes through anything else, and directions are physically right. Helpers: set(id, {attribute: value}), move(id, x, y, degrees, pivotX, pivotY), mix(a, b, t). Give an id to any shape pose changes. Same q, same picture.

    Allowed: g, path, rect, circle, ellipse, line, polyline, polygon, defs, gradients, clipPath, mask, and plain Math. No images, links, CSS motion, timers, Date, Math.random, createElement or innerHTML.

    Work fast. Pick the most familiar view and round numbers, then write. Settle positions as you write the shapes instead of planning them first. Do not draft, compare layouts or check the answer over.
    """#

    // MARK: The frame

    private static let head = #"""
    <!doctype html>
    <html><head><meta charset="utf-8"><title>Drawing</title>
    <style>html,body{margin:0;height:100%;background:#f4f1ea}svg{display:block;width:100vw;height:100vh;font-family:Helvetica,Arial,sans-serif}</style></head><body>
    <svg viewBox="0 0 1600 900" preserveAspectRatio="xMidYMid meet">
    <defs><filter id="z-dim" filterUnits="userSpaceOnUse" x="-1600" y="-900" width="4800" height="2700" color-interpolation-filters="sRGB"><feColorMatrix type="matrix" values="0.45 0 0 0 0.526  0 0.45 0 0 0.52  0 0 0.45 0 0.505  0 0 0 1 0"></feColorMatrix></filter></defs>

    """#

    private static let afterParts = #"""

    </g>
    <text id="z-title" x="60" y="66" font-size="40" font-weight="700" fill="#22262b">\#
    """#

    private static let afterTitle = #"""
    </text>
    <line id="z-lead" stroke="#22262b" stroke-width="2"></line><circle id="z-dot" r="4" fill="#22262b"></circle>
    <text id="z-label" font-size="28" font-weight="700" fill="#22262b" stroke="#f4f1ea" stroke-width="8" stroke-linejoin="round" paint-order="stroke"></text>
    <rect x="0" y="800" width="1600" height="100" fill="#22262b"></rect>
    <text id="z-cap1" x="800" y="842" font-size="28" text-anchor="middle" fill="#ffffff"></text>
    <text id="z-cap2" x="800" y="880" font-size="28" text-anchor="middle" fill="#ffffff"></text>
    </svg>
    <script>
    // Plain properties of the window: a model that declares its own helper of the same name simply gets its own.
    Object.assign(window,{
     $:id=>document.getElementById(id),
     set:(id,a)=>{const e=document.getElementById(id);for(const k in a)e.setAttribute(k,a[k])},
     move:(id,x,y,r,cx,cy)=>document.getElementById(id).setAttribute("transform","translate("+x+" "+y+")"+(r?" rotate("+r+" "+(cx||0)+" "+(cy||0)+")":"")),
     mix:(a,b,t)=>a+(b-a)*t
    });
    </script>

    """#

    private static let afterScript = #"""

    <script>
    (function(){
    const $=id=>document.getElementById(id),set=(id,a)=>{const e=$(id);for(const k in a)e.setAttribute(k,a[k])},mix=(a,b,t)=>a+(b-a)*t;
    const lesson=beats,svg=document.querySelector("svg"),art=$("z-art"),shapeNames="path,rect,circle,ellipse,line,polyline,polygon";
    const parts=Array.from(art.children).filter(e=>e.id&&e.tagName!=="defs"),own=parts.map(e=>e.getAttribute("filter"));
    let total=0,k=1,dx=0,dy=0;const at=lesson.map(b=>{const s=total;total+=b.seconds;return s});
    window.beats=lesson.map(b=>({say:b.say,seconds:b.seconds,from:b.from,to:b.to,focus:b.focus}));window.duration=total;
    const show=(id,on)=>set(id,{visibility:on?"visible":"hidden"});
    const values=(b,s)=>{const q={};for(const k in b.from)q[k]=mix(b.from[k],b.to[k],s);return q};

    // The shapes of a part that can be seen now. Clips and definitions are not drawn themselves.
    const shapesOf=g=>(g.getTotalLength?[g]:Array.from(g.querySelectorAll(shapeNames))).filter(e=>{
     if(e.closest("defs,clipPath,mask,marker,pattern,symbol"))return false;
     for(let p=e;p&&p!==art;p=p.parentNode)if(p.getAttribute("display")==="none"||p.getAttribute("visibility")==="hidden"||p.getAttribute("opacity")==="0")return false;
     return true});
    // From an element's own coordinates to the 1600 by 900 picture.
    const placing=e=>{const c=e.getScreenCTM(),m=svg.getScreenCTM();return c&&m?m.inverse().multiply(c):null};
    const put=(c,x,y)=>[c.a*x+c.c*y+c.e,c.b*x+c.d*y+c.f];
    const corners=(c,r)=>[put(c,r.x,r.y),put(c,r.x+r.width,r.y),put(c,r.x,r.y+r.height),put(c,r.x+r.width,r.y+r.height)];
    const around=ps=>{const xs=ps.map(p=>p[0]),ys=ps.map(p=>p[1]);return[Math.min(...xs),Math.min(...ys),Math.max(...xs),Math.max(...ys)]};
    // The window a shape is seen through, or nothing when it has none or a kind this does not measure.
    const windowOf=e=>{let w=null;for(let p=e;p&&p!==art;p=p.parentNode){
     const id=/#([^"')]+)/.exec(p.getAttribute("clip-path")||""),clip=id&&$(id[1]),c=clip&&placing(p);
     if(!c||clip.getAttribute("clipPathUnits")==="objectBoundingBox")continue;
     const inside=Array.from(clip.children);if(!inside.length||inside.some(x=>x.getAttribute("transform")||!x.getBBox))continue;
     const b=around(inside.flatMap(x=>corners(c,x.getBBox())));
     w=w?[Math.max(w[0],b[0]),Math.max(w[1],b[1]),Math.min(w[2],b[2]),Math.min(w[3],b[3])]:b}
     return w};
    // Points of a shape as it is seen: along its outline, or only its corners when that is enough.
    const pointsOf=(e,n,outline)=>{let ps=[];try{const c=placing(e);if(!c)return[];
     if(!outline&&(n<8||(!c.b&&!c.c)))ps=corners(c,e.getBBox());
     else{const L=e.getTotalLength();if(!L)return[];for(let i=0;i<=n;i++){const p=e.getPointAtLength(L*i/n);ps.push(put(c,p.x,p.y))}}
     const w=windowOf(e);if(w)ps=ps.map(p=>[Math.max(w[0],Math.min(w[2],p[0])),Math.max(w[1],Math.min(w[3],p[1]))]);
     return ps.filter(p=>isFinite(p[0])&&isFinite(p[1]))}catch(e){return[]}};

    const captions=b=>{const say=String(b.say);if(say.length<=84)return[say,""];
     const half=say.indexOf(" ",Math.floor(say.length/2)-1);return half<0?[say,""]:[say.slice(0,half),say.slice(half+1)]};
    const lines=lesson.map(captions);

    window.seek=function(t){
     t=Math.max(0,Math.min(total,t));let n=0;at.forEach((s,i)=>{if(t>=s)n=i});const b=lesson[n];
     const u=Math.max(0,Math.min(1,((t-at[n])/b.seconds-0.12)/0.76));
     pose(values(b,u*u*(3-2*u)));
     const f=$(b.focus);
     parts.forEach((e,i)=>{if(f&&!e.contains(f))e.setAttribute("filter","url(#z-dim)");else if(own[i])e.setAttribute("filter",own[i]);else e.removeAttribute("filter")});
     $("z-cap1").textContent=lines[n][0];$("z-cap2").textContent=lines[n][1];set("z-cap1",{y:lines[n][1]?842:861});
     const has=!!b.label&&!!f&&Array.isArray(b.labelAt);show("z-lead",has);show("z-dot",has);show("z-label",has);
     if(!has)return;
     const lx=k*b.labelAt[0]+dx,ly=k*b.labelAt[1]+dy-9;let best=1e9,px=lx,py=ly;
     let shapes=shapesOf(f);const step=Math.ceil(shapes.length/40);shapes=shapes.filter((e,i)=>i%step===0);
     const each=Math.max(8,Math.min(40,Math.floor(400/shapes.length)));
     shapes.forEach(e=>pointsOf(e,each,true).forEach(p=>{const d=Math.hypot(p[0]-lx,p[1]-ly);if(d<best){best=d;px=p[0];py=p[1]}}));
     if(best===1e9){show("z-lead",false);show("z-dot",false)}
     const right=lx>=px,e=$("z-label");e.textContent=b.label;const wide=e.getComputedTextLength(),x=right?Math.min(lx,1560-wide):Math.max(lx,40+wide),y=Math.max(110,Math.min(784,ly+9));
     set("z-label",{x:x,y:y,"text-anchor":right?"start":"end"});
     set("z-lead",{x1:x+(right?-8:8),y1:y-9,x2:px,y2:py});set("z-dot",{cx:px,cy:py});
    };

    // Fit everything seen during the whole lesson between the title and the caption.
    let L=1e9,T=1e9,R=-1e9,B=-1e9;
    lesson.forEach(b=>{for(let i=0;i<=8;i++){pose(values(b,i/8));const shapes=shapesOf(art),n=shapes.length>150?4:24;
     shapes.forEach(e=>pointsOf(e,n,false).forEach(p=>{L=Math.min(L,p[0]);T=Math.min(T,p[1]);R=Math.max(R,p[0]);B=Math.max(B,p[1])}))}});
    if(R>L||B>T){k=Math.max(0.3,Math.min(1.35,1440/Math.max(1,R-L),676/Math.max(1,B-T)));dx=800-k*(L+R)/2;dy=442-k*(T+B)/2}
    set("z-art",{transform:"translate("+dx+" "+dy+") scale("+k+")"});
    window.seek(0);
    })();
    </script></body></html>
    """#
}
