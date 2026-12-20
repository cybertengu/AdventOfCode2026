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

START :: 2026

Op :: enum {
	Add, // acc = acc + x
	Sub_From, // acc = x - acc
}

Cond :: enum {
	Always, // no "if" on the line
	Less, // if acc < y
	Greater, // if acc > y
}

Instruction :: struct {
	op:   Op,
	x:    int,
	cond: Cond,
	y:    int, // unused when cond is .Always
}

parse_int :: proc(s: string) -> int {
	n, ok := strconv.parse_int(s, 10)
	fmt.assertf(ok, "not a number: %q", s)
	return n
}

// Splitting a line on spaces puts each piece at a fixed index:
//
//	acc = acc + 48   if acc < 460
//	acc = 1538 - acc if acc > 1055
//	0   1 2    3 4   5  6   7 8
parse :: proc(input: string) -> []Instruction {
	program := make([dynamic]Instruction, context.temp_allocator)

	for line in strings.split_lines(strings.trim_space(input), context.temp_allocator) {
		f := strings.fields(line, context.temp_allocator)
		if len(f) == 0 do continue
		fmt.assertf(len(f) == 5 || len(f) == 9, "unexpected line: %q", line)

		ins: Instruction
		switch f[3] {
		case "+":
			ins.op = .Add
			ins.x = parse_int(f[4])
		case "-":
			ins.op = .Sub_From
			ins.x = parse_int(f[2])
		case:
			fmt.panicf("unknown operator: %q", line)
		}

		if len(f) == 9 {
			switch f[7] {
			case "<":
				ins.cond = .Less
			case ">":
				ins.cond = .Greater
			case:
				fmt.panicf("unknown condition: %q", line)
			}
			ins.y = parse_int(f[8])
		}
		append(&program, ins)
	}
	return program[:]
}

TARGET :: 2026

// Does the line run when acc has this value?
condition_holds :: proc(ins: Instruction, acc: int) -> bool {
	switch ins.cond {
	case .Always:
		return true
	case .Less:
		return acc < ins.y
	case .Greater:
		return acc > ins.y
	}
	return false
}

// Runs the program top to bottom. The only state is `acc`.
run :: proc(program: []Instruction, start: int) -> int {
	acc := start
	for ins in program {
		if !condition_holds(ins, acc) do continue

		switch ins.op {
		case .Add:
			acc += ins.x
		case .Sub_From:
			acc = ins.x - acc
		}
	}
	return acc
}

part1 :: proc(input: string) -> int {
	return run(parse(input), START)
}

// Every start that could possibly end at TARGET is in -LIMIT..LIMIT.
// Each line moves acc by at most |its numbers|, and the input's numbers add up
// to about 3.7e14, so a start beyond 1e16 can never come back to 2026.
// Keeping the range this small also keeps every value far from int overflow.
LIMIT :: 10_000_000_000_000_000

// A run of values lo..hi (both ends included), with `count` starts sitting on
// each of those values.
Piece :: struct {
	lo, hi, count: int,
}

// Applies the line's operation to a whole piece. Only the ends need to move.
apply_to_piece :: proc(ins: Instruction, p: Piece) -> Piece {
	switch ins.op {
	case .Add:
		return {p.lo + ins.x, p.hi + ins.x, p.count}
	case .Sub_From:
		// x - acc flips the range, so the old high end becomes the new low end.
		return {ins.x - p.hi, ins.x - p.lo, p.count}
	}
	return p
}

// Splits a piece into the part where the condition holds (the line runs) and
// the part where it doesn't (the line is skipped). Either part may be empty.
split_piece :: proc(ins: Instruction, p: Piece) -> (runs: Piece, runs_ok: bool, skips: Piece, skips_ok: bool) {
	runs, skips = p, p
	switch ins.cond {
	case .Always:
		return p, true, {}, false
	case .Less: // acc < y runs, acc >= y skips
		runs.hi = min(p.hi, ins.y - 1)
		skips.lo = max(p.lo, ins.y)
	case .Greater: // acc > y runs, acc <= y skips
		runs.lo = max(p.lo, ins.y + 1)
		skips.hi = min(p.hi, ins.y)
	}
	return runs, runs.lo <= runs.hi, skips, skips.lo <= skips.hi
}

// A change in count at a value: +count where a piece starts, -count just
// past where it ends.
Event :: struct {
	at, delta: int,
}

// Turns overlapping pieces into pieces that don't overlap, adding counts where
// they did. Sweeps left to right, keeping a running total of the counts.
//
//	5..14 (x1) and 10..19 (x1)
//	events: +1 at 5, +1 at 10, -1 at 15, -1 at 20
//	result: 5..9 (x1), 10..14 (x2), 15..19 (x1)
merge :: proc(pieces: []Piece) -> [dynamic]Piece {
	events := make([dynamic]Event, context.temp_allocator)
	for p in pieces {
		append(&events, Event{p.lo, p.count})
		append(&events, Event{p.hi + 1, -p.count})
	}
	slice.sort_by(events[:], proc(a, b: Event) -> bool {return a.at < b.at})

	merged := make([dynamic]Piece, context.temp_allocator)
	total := 0
	for e, i in events {
		total += e.delta
		// Skip ahead until we've added every event at this same value.
		if i + 1 < len(events) && events[i + 1].at == e.at do continue
		if total == 0 || i + 1 == len(events) do continue

		next := events[i + 1].at
		// Join onto the previous piece if it touches and has the same count.
		if n := len(merged); n > 0 && merged[n - 1].hi == e.at - 1 && merged[n - 1].count == total {
			merged[n - 1].hi = next - 1
		} else {
			append(&merged, Piece{e.at, next - 1, total})
		}
	}
	return merged
}

// Runs every possible start through the program at once, as pieces.
// At the end, the count on the piece holding TARGET is how many starts reach it.
part2 :: proc(input: string) -> int {
	program := parse(input)

	pieces := make([dynamic]Piece, context.temp_allocator)
	append(&pieces, Piece{-LIMIT, LIMIT, 1})

	for ins in program {
		next := make([dynamic]Piece, context.temp_allocator)
		for p in pieces {
			runs, runs_ok, skips, skips_ok := split_piece(ins, p)
			if runs_ok do append(&next, apply_to_piece(ins, runs))
			if skips_ok do append(&next, skips)
		}
		pieces = merge(next[:])
	}

	for p in pieces {
		if p.lo <= TARGET && TARGET <= p.hi do return p.count
	}
	return 0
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
