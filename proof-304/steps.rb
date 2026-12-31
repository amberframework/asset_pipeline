# Lets TraceStepsTests leave out steps of the measuring, one build for all.
path = "src/ui/native/objc_bridge.m"
text = File.read(path)
swap = lambda do |old, new|
  abort "no single anchor: #{old}" unless text.scan(old).size == 1
  text.sub!(old) { new }
end
swap.call("void ap_stack_place_child(void *stack_pointer,", "static int proof_mode = 0;\nvoid ap_proof_set_mode(int mode) { proof_mode = mode; }\nvoid ap_stack_place_child(void *stack_pointer,")
swap.call("    [child setContentCompressionResistancePriority:resistance forAxis:UILayoutConstraintAxisHorizontal];\n    UIStackView *stack", "    if (proof_mode == 1) resistance = 999;\n    [child setContentCompressionResistancePriority:resistance forAxis:UILayoutConstraintAxisHorizontal];\n    UIStackView *stack")
swap.call("    ap_show_changes(stack);\n    ap_measure_at_full_width(stack);\n", "    if (proof_mode < 2 || proof_mode == 3) ap_show_changes(stack);\n    if (proof_mode < 3) ap_measure_at_full_width(stack);\n")
File.write(path, text)
