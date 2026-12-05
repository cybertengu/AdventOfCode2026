package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"

// Folder this source file lives in (with trailing "/"), fixed at compile time.
// Lets `example` / `input` resolve no matter where you run odin from.
DAY_DIR :: #directory

usage :: proc() {
	fmt.println(`Usage: odin run <dayNN> -- [example|input|<path>] [--help]

  example   read <dayNN>/example.txt (default)
  input     read <dayNN>/input.txt
  <path>    read any other file (relative to where you run the command)
  --help    show this message

Examples (run from the repo root):
  odin run day01                      # example.txt
  odin run day01 -- input             # input.txt
  odin run day01 -- day01/other.txt   # some other file
  odin test day01                     # run the @(test) procs

Note: arguments for your program go after "--", otherwise odin itself
reads them (e.g. "odin run day01 --help" shows odin's help, not this).`)
}

// Colors in order around the circle; a color's position is its index here.
COLORS :: "roygbv"

// Steps forward around the circle from one position to another.
// Landing on the same color counts as a full lap.
distance :: proc(from, to: int) -> int {
	d := (to - from) %% len(COLORS) // %% never goes negative: -2 %% 6 = 4
	if d == 0 {
		d = len(COLORS) // same color = a full lap
	}
	return d
}

part1 :: proc(input: string) -> int {
	// The input is a single line: just drop the trailing newline (and any
	// stray "\r" or spaces) instead of looping over lines.
	line := strings.trim_space(input)

	current := 0 // the robot always starts on r
	total := 0
	for i in 0 ..< len(line) {
		ch := line[i]
		next := strings.index_byte(COLORS, ch)
		if next == -1 {
			fmt.eprintfln("part1: unexpected character %q at index %d", rune(ch), i)
			return 0
		}

		total += distance(current, next)
		current = next // the robot is now on the color it just read
	}

	return total
}

part2 :: proc(input: string) -> int {
	line := strings.trim_space(input)
	N :: len(COLORS)

	// Only how many of each color matters, not where it sits in the string.
	counts: [N]int
	for i in 0 ..< len(line) {
		c := strings.index_byte(COLORS, line[i])
		if c == -1 {
			fmt.eprintfln("part2: unexpected character %q at index %d", rune(line[i]), i)
			return 0
		}
		counts[c] += 1
	}

	current := 0 // the robot always starts on r
	total := 0
	for _ in 0 ..< len(line) {
		// Farthest first: same color (full lap) = 6, then 5, 4, ... 1.
		for d := N; d >= 1; d -= 1 {
			candidate := (current + d) %% N
			if counts[candidate] > 0 {
				counts[candidate] -= 1
				total += d
				current = candidate
				break
			}
		}
	}

	return total
}

main :: proc() {
	which := "example"
	if len(os.args) > 1 {
		which = os.args[1]
	}

	path: string
	switch which {
	case "-h", "--help", "help":
		usage()
		return
	case "example":
		path = DAY_DIR + "example.txt"
	case "input":
		path = DAY_DIR + "input.txt"
	case:
		path = which
	}

	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintfln("could not read %q: %v", path, os.error_string(err))
		fmt.eprintln("run with -- --help for usage")
		os.exit(1)
	}
	defer delete(data)
	input := string(data)

	fmt.println("file:  ", path)
	fmt.println("part 1:", part1(input))
	fmt.println("part 2:", part2(input))
}

// Fill these in from the puzzle text, then run `odin test dayNN`.
EXAMPLE_PART1 :: 0
EXAMPLE_PART2 :: 0

read_example :: proc(t: ^testing.T) -> string {
	path := DAY_DIR + "example.txt"
	data, err := os.read_entire_file(path, context.temp_allocator)
	testing.expectf(t, err == nil, "could not read %q: %v", path, os.error_string(err))
	return string(data)
}

@(test)
test_part1 :: proc(t: ^testing.T) {
	testing.expect_value(t, part1(read_example(t)), EXAMPLE_PART1)
}

@(test)
test_part2 :: proc(t: ^testing.T) {
	testing.expect_value(t, part2(read_example(t)), EXAMPLE_PART2)
}
