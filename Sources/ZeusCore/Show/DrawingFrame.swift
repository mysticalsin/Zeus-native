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
        var rest = reply[...]
        func piece(_ start: String, _ end: String, named name: String, before next: String? = nil) throws(DrawingPage.Rejection) -> Substring {
            let limit = next.flatMap { rest.range(of: $0)?.lowerBound } ?? rest.endIndex
            guard let from = rest.range(of: start, range: rest.startIndex..<limit),
                  let to = rest.range(of: end, range: from.upperBound..<rest.endIndex) else {
                throw refused(.shape, "The reply has no complete \(name). Send the <title>, the beats <script>, the <svg> "
                    + "and the pose <script>, in that order.")
            }
            let piece = rest[from.upperBound..<to.lowerBound]
            rest = rest[to.upperBound...]
            return piece
        }
        let title = try piece("<title>", "</title>", named: "<title>")
        let beats = try piece("<script>", "</script>", named: "beats <script>", before: "<svg")
        let art = try piece("<svg", "</svg>", named: "<svg>")
        let pose = try piece("<script>", "</script>", named: "pose <script>")
        guard let artStart = art.firstIndex(of: ">") else { throw refused(.shape, "The <svg> tag is never closed.") }
        let parts = art[art.index(after: artStart)...]
        if parts.range(of: #"\bid\s*=\s*["']?z-"#, options: [.regularExpression, .caseInsensitive]) != nil {
            throw refused(.attribute, "Ids that start with z- belong to Zeus. Rename those parts.")
        }
        return try DrawingPage(modelHTML: [
            head, String(parts), afterParts, escaped(title), afterTitle, String(beats), "\n", String(pose), afterScript,
        ].joined())
    }

    private static func refused(_ rule: DrawingPage.Rule, _ detail: String) -> DrawingPage.Rejection {
        DrawingPage.Rejection(refusals: [.init(rule: rule, detail: detail)])
    }

    private static func escaped(_ text: Substring) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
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
    <g id="z-art">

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
    const $=id=>document.getElementById(id);
    const set=(id,a)=>{const e=$(id);for(const k in a)e.setAttribute(k,a[k])};
    const move=(id,x,y,r,cx,cy)=>set(id,{transform:"translate("+x+" "+y+")"+(r?" rotate("+r+" "+(cx||0)+" "+(cy||0)+")":"")});
    const mix=(a,b,t)=>a+(b-a)*t;

    """#

    private static let afterScript = #"""

    (function(){
    const parts=Array.from($("z-art").children).filter(e=>e.id&&e.tagName!=="defs");
    let total=0,k=1,dx=0,dy=0;const at=beats.map(b=>{const s=total;total+=b.seconds;return s});
    window.beats=beats.map(b=>({say:b.say,seconds:b.seconds,from:b.from,to:b.to,focus:b.focus}));window.duration=total;
    const show=(id,on)=>set(id,{visibility:on?"visible":"hidden"});
    window.seek=function(t){
     t=Math.max(0,Math.min(total,t));let n=0;at.forEach((s,i)=>{if(t>=s)n=i});const b=beats[n];
     const u=Math.max(0,Math.min(1,((t-at[n])/b.seconds-0.12)/0.76)),s=u*u*(3-2*u),q={};
     for(const k in b.from)q[k]=mix(b.from[k],b.to[k],s);
     pose(q);
     const f=$(b.focus);
     parts.forEach(e=>{if(!f||e.contains(f))e.removeAttribute("filter");else e.setAttribute("filter","url(#z-dim)")});
     const w=b.say.split(" ");let one=b.say,two="";if(b.say.length>84){let h=1;while(h<w.length&&w.slice(0,h).join(" ").length<b.say.length/2)h++;one=w.slice(0,h).join(" ");two=w.slice(h).join(" ")}
     $("z-cap1").textContent=one;$("z-cap2").textContent=two;set("z-cap1",{y:two?842:861});
     const has=!!b.label&&!!f&&Array.isArray(b.labelAt);show("z-lead",has);show("z-dot",has);show("z-label",has);
     if(has){const m=document.querySelector("svg").getScreenCTM(),lx=k*b.labelAt[0]+dx,ly=k*b.labelAt[1]+dy-9;let best=1e9,px=lx,py=ly;
      const shapes=f.getTotalLength?[f]:Array.from(f.querySelectorAll("path,rect,circle,ellipse,line,polyline,polygon"));
      shapes.forEach(e=>{const L=e.getTotalLength(),c=e.getScreenCTM();for(let i=0;i<=40;i++){const p=e.getPointAtLength(L*i/40),
       sx=c.a*p.x+c.c*p.y+c.e,sy=c.b*p.x+c.d*p.y+c.f,x=(sx-m.e)/m.a,y=(sy-m.f)/m.d,d=Math.hypot(x-lx,y-ly);if(d<best){best=d;px=x;py=y}}});
      const right=lx>=px,e=$("z-label");e.textContent=b.label;const wide=e.getComputedTextLength(),x=right?Math.min(lx,1560-wide):Math.max(lx,40+wide),y=Math.max(110,Math.min(784,ly+9));
      set("z-label",{x:x,y:y,"text-anchor":right?"start":"end"});
      set("z-lead",{x1:x+(right?-8:8),y1:y-9,x2:px,y2:py});set("z-dot",{cx:px,cy:py});}
    };
    let L=1e9,T=1e9,R=-1e9,B=-1e9;
    beats.forEach(b=>[b.from,b.to].forEach(q=>{pose(q);const r=$("z-art").getBBox();L=Math.min(L,r.x);T=Math.min(T,r.y);R=Math.max(R,r.x+r.width);B=Math.max(B,r.y+r.height)}));
    k=Math.max(0.6,Math.min(1.35,1440/(R-L),676/(B-T)));dx=800-k*(L+R)/2;dy=442-k*(T+B)/2;
    set("z-art",{transform:"translate("+dx+" "+dy+") scale("+k+")"});
    window.seek(0);
    })();
    </script></body></html>
    """#
}
