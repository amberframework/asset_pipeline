# Planted fault: the empty view of a row inside another row is as weak as the outer row's.
path = "src/ui/native/objc_bridge.m"
text = File.read(path)
stronger = "        if (objc_getAssociatedObject(view, &kAPTrailingSpaceKey)) strength += 1;\n"
abort "no single line that makes an inner row's space stronger" unless text.scan(stronger).size == 1
File.write(path, text.sub(stronger, ""))
