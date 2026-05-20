# midi2arduino

Play MIDI files on Arduino. The Arduino `.ino` script is in `src/c/c.ino`. You can compile and flash it using the Arduino IDE. `zig build run` will show you a CLI tool with a list of commands that you can run. What you're most likely looking for is `zig build run -- genino <INFILE>` which takes in a MIDI file and outputs a C header file. Replace the file at `src/c/data.h` with the output of `genino` to play your own MIDIs.

I used Zig version `0.15.0-dev.847+850655f06` to make this. Sorry! It's non-standard and you might struggle to find a download for it. Alternatively, `0.14.1` is close enough and seems to compile the project just fine.

You can find some example MIDI files in the `midi` directory. One is a simple MIDI that just plays three tones, the other is a simple MIDI that just plays one tone, and the last one is Losing My Religion by R.E.M.

This is a fun project and not a practial project. I wrote a blog post about it [here](https://ogghostjelly.github.io/slog/arduino-synth/index.html)!