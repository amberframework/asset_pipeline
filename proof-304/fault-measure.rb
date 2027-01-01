# Planted fault: a changed row shows its changes and is not measured at full width.
path = "src/ui/native/objc_bridge.m"
text = File.read(path)
step = "    ap_measure_at_full_width(stack);\n"
abort "no single measuring step" unless text.scan(step).size == 1
File.write(path, text.sub(step, ""))
