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

// Smallest period p such that every slot (positions with the same i % p)
// holds at most one distinct letter. '?' matches anything.
shortest_period :: proc(line: string) -> int {
	// slot[k] == 0 means "no letter seen yet" for slot k.
	slot := make([]u8, len(line), context.temp_allocator)

	try_p: for p in 1 ..< len(line) {
		for k in 0 ..< p do slot[k] = 0
		for i in 0 ..< len(line) {
			c := line[i]
			if c == '?' do continue
			k := i % p
			if slot[k] == 0 {
				slot[k] = c
			} else if slot[k] != c {
				continue try_p // clash: this p can't work
			}
		}
		return p
	}
	// p == len(line) always works. An all-'?' line returns 1 above (p=1 never clashes).
	return len(line)
}

part1 :: proc(input: string) -> int {
	total := 0
	it := input
	for line in strings.split_lines_iterator(&it) {
		l := strings.trim_right(line, "\r")
		if len(l) == 0 do continue
		total += shortest_period(l)
	}
	return total
}

part2 :: proc(input: string) -> int {
	// Join every line into one long string, then reuse the part 1 check on it.
	sb := strings.builder_make(context.temp_allocator)
	it := input
	for line in strings.split_lines_iterator(&it) {
		strings.write_string(&sb, strings.trim_right(line, "\r"))
	}
	return shortest_period(strings.to_string(sb))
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
EXAMPLE_PART1 :: 16
EXAMPLE_PART2 :: 29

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
test_shortest_period :: proc(t: ^testing.T) {
	testing.expect_value(t, shortest_period("rbr"), 2)
	testing.expect_value(t, shortest_period("rgbrgbrgbr"), 3)
	testing.expect_value(t, shortest_period("?rv"), 2)
	testing.expect_value(t, shortest_period("o??v???y"), 5)
	testing.expect_value(t, shortest_period("??bg?v??"), 4)
	testing.expect_value(t, shortest_period("??b?????"), 1)
	testing.expect_value(t, shortest_period("???"), 1)
	testing.expect_value(t, shortest_period("r"), 1)
}

@(test)
test_part2 :: proc(t: ^testing.T) {
	testing.expect_value(t, part2(read_example(t)), EXAMPLE_PART2)
}
