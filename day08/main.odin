package main

import "core:fmt"
import "core:os"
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

Puzzle :: struct {
	seed:   string, // slice into the input text, not a copy
	start:  int,    // 1-based
	length: int,
}

// Reads "Key: value" lines, skipping blank ones. Order doesn't matter.
parse :: proc(input: string) -> (p: Puzzle) {
	rest := input
	for line in strings.split_lines_iterator(&rest) {
		line := strings.trim_space(line)
		if line == "" do continue

		key, _, value := strings.partition(line, ":")
		value = strings.trim_space(value)

		switch key {
		case "Seed":
			p.seed = value
		case "Password start":
			p.start, _ = strconv.parse_int(value)
		case "Password length":
			p.length, _ = strconv.parse_int(value)
		case:
			fmt.eprintfln("unknown line: %q", line)
		}
	}
	return
}

part1 :: proc(input: string) -> string {
	p := parse(input)
	target := p.start + p.length - 1 // last position needed, 1-based

	// Reserve room for `target` bytes up front so the builder never reallocates
	// while we're reading from it. (The last step can overshoot target, so it may
	// still grow once, but we read sb.buf fresh each byte, so that's safe.)
	sb := strings.builder_make(0, target)
	defer strings.builder_destroy(&sb)
	strings.write_string(&sb, p.seed)

	for n := 1; strings.builder_len(sb) < target; n += 1 {
		// 1-based positions n .. 2n-1  ->  0-based indexes n-1 .. 2n-2.
		// Walk them backwards to append the chunk reversed.
		for i := 2 * n - 2; i >= n - 1; i -= 1 {
			strings.write_byte(&sb, sb.buf[i])
		}
	}

	// 1-based start..target  ->  0-based slice [start-1 : target]
	password := strings.to_string(sb)[p.start - 1:target]
	// The builder is freed on return, so copy out. Temp allocator = no one has to
	// remember to delete() it (the test runner frees temp memory after each test).
	return strings.clone(password, context.temp_allocator)
}

PART2_OFFSET :: 100_000_000_000_000

// Letter at 1-based position p of the grown string, without building it.
// Follows copies backwards until p lands inside the seed.
char_at :: proc(seed: string, p: int) -> u8 {
	p := p
	for p > len(seed) {
		// Walk the table: end of step n = end of step n-1 + n.
		// Stop at the first step whose end reaches p: that step wrote p.
		n, end := 0, len(seed)
		for end < p {
			n += 1
			end += n
		}
		p = n + (end - p) // where step n copied it from
	}
	return seed[p - 1] // 1-based -> 0-based
}

part2 :: proc(input: string) -> string {
	p := parse(input)
	start := p.start + PART2_OFFSET

	sb := strings.builder_make(0, p.length, context.temp_allocator)
	for i in 0 ..< p.length {
		strings.write_byte(&sb, char_at(p.seed, start + i))
	}
	return strings.to_string(sb)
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
EXAMPLE_PART1 :: "dceacbed"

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

// No example answer for part 2, so check char_at against part 1's brute force:
// grow "abcde" for real and compare every position.
@(test)
test_char_at :: proc(t: ^testing.T) {
	seed :: "abcde"
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, seed)
	for n := 1; strings.builder_len(sb) < 1000; n += 1 {
		for i := 2 * n - 2; i >= n - 1; i -= 1 {
			strings.write_byte(&sb, sb.buf[i])
		}
	}
	for pos in 1 ..= 1000 {
		got, want := char_at(seed, pos), sb.buf[pos - 1]
		if !testing.expectf(t, got == want, "position %d: got %c, want %c", pos, got, want) {
			return
		}
	}
}
