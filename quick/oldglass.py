import sys
p=sys.argv[1]; s=open(p).read()
for v in ("sidebar","body","content"):
    a="{ return %s }\n"%v; assert s.count("macOS 26.0, *) "+a)==1
    s=s.replace("macOS 26.0, *) "+a,"macOS 26.0, *) { return AnyView(%s.glassEffect()) }\n"%v)
open(p,"w").write(s)
