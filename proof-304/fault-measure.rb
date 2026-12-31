# Planted fault: a changed row is not measured at full width.
path = "src/ui/renderers/uikit_renderer.cr"
text = File.read(path)
call = "        LibObjCBridge.ap_stack_measure_children(container.handle.ptr!)\n"
abort "no single call that measures a changed row" unless text.scan(call).size == 1
File.write(path, text.sub(call, ""))
