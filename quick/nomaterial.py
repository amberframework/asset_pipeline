import sys
p=sys.argv[1]; s=open(p).read()
for a,b in (("AnyView(sidebar.background(material))","sidebar"),("AnyView(body.presentationBackground(material))","body"),("AnyView(content.toolbarBackground(Self.material(for: key) ?? .bar, for: .automatic))","content"),("AnyView(content.toolbarBackground(material(for: key) ?? .bar, for: .automatic))","content")):
    s=s.replace(a,b)
open(p,"w").write(s)
