# Planted fault: every child gets the same resistance.
path = "src/ui/layout/natural_width_row.cr"
text = File.read(path)
own_resistance = "        HIGHEST_RESISTANCE - steps_down\n"
abort "no single line that gives a child its own resistance" unless text.scan(own_resistance).size == 1
File.write(path, text.sub(own_resistance, "        HIGHEST_RESISTANCE\n"))
