package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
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

// Count how many times each line appears. Keys are views into `input`
// (no copies), so the map must not outlive `input`. Caller deletes the map.
count_lines :: proc(input: string, allocator := context.allocator) -> map[string]int {
	counts := make(map[string]int, allocator)
	s := input // the iterator consumes s, so iterate over a copy
	for line in strings.split_lines_iterator(&s) {
		key := strings.trim_space(line) // drops stray "\r" and spaces
		if key == "" {
			continue // skip blank lines, e.g. after the final newline
		}
		counts[key] += 1 // missing key reads as 0, so this covers "add with 1" too
	}
	return counts
}

// A key together with how often it appeared, so we can sort by count
// and still know which key it belonged to.
Entry :: struct {
	key:   string,
	count: int,
}

// Sort all keys by count (most common first, or least common first),
// then multiply the first three keys together as numbers.
product_of_three_keys :: proc(input: string, most_common: bool) -> int {
	counts := count_lines(input)
	defer delete(counts)

	entries := make([dynamic]Entry, 0, len(counts), context.temp_allocator)
	for key, n in counts {
		append(&entries, Entry{key, n})
	}

	if most_common {
		slice.sort_by(entries[:], proc(a, b: Entry) -> bool { return a.count > b.count })
	} else {
		slice.sort_by(entries[:], proc(a, b: Entry) -> bool { return a.count < b.count })
	}

	if len(entries) < 3 {
		fmt.eprintfln("need at least 3 different lines, got %d", len(entries))
		return 0
	}

	product := 1
	for e in entries[:3] {
		k, ok := strconv.parse_int(e.key)
		if !ok {
			fmt.eprintfln("key %q is not a number", e.key)
			return 0
		}
		product *= k
	}
	return product
}

part1 :: proc(input: string) -> int {
	return product_of_three_keys(input, most_common = true)
}

part2 :: proc(input: string) -> int {
	return product_of_three_keys(input, most_common = false)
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
