# Planted fault: the row is measured before its views show their changes.
path = "src/ui/native/objc_bridge.m"
text = File.read(path)
step = "    ap_show_changes(stack);\n"
abort "no single showing step" unless text.scan(step).size == 1
File.write(path, text.sub(step, ""))
