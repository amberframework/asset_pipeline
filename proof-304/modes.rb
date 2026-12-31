# Adds the ways to measure that TraceTests compares.
path = ARGV.fetch(0)
text = File.read(path)
swap = lambda do |old, new|
  abort "no single anchor: #{old}" unless text.scan(old).size == 1
  text.sub!(old) { new }
end
swap.call("void ap_stack_place_child(void *stack_pointer,", "static int proof_mode = 0;\nvoid ap_proof_set_mode(int mode) { proof_mode = mode; }\nvoid ap_stack_place_child(void *stack_pointer,")
swap.call("    [child setContentCompressionResistancePriority:resistance forAxis:UILayoutConstraintAxisHorizontal];\n    UIStackView *stack = (__bridge UIStackView *)stack_pointer;\n", <<'C')
    UIStackView *stack = (__bridge UIStackView *)stack_pointer;
    if (proof_mode == 3) resistance -= (float)[stack.arrangedSubviews indexOfObjectIdenticalTo:child];
    [child setContentCompressionResistancePriority:resistance forAxis:UILayoutConstraintAxisHorizontal];
C
swap.call("    ap_show_changes(stack);\n    ap_measure_at_full_width(stack);\n    [stack setNeedsLayout];\n", <<'C')
    if (proof_mode == 4) ap_measure_at_full_width(stack);
    if (proof_mode != 5) ap_show_changes(stack);
    ap_measure_at_full_width(stack);
    [stack setNeedsLayout];
    if (proof_mode == 2) {
        [stack layoutIfNeeded];
        ap_measure_at_full_width(stack);
        [stack setNeedsLayout];
    }
    if (proof_mode == 1) dispatch_async(dispatch_get_main_queue(), ^{
        ap_measure_at_full_width(stack);
        [stack setNeedsLayout];
    });
C
File.write(path, text)
