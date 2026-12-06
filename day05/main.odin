package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:testing"

// Folder this source file lives in (with trailing "/"), fixed at compile time.
// Lets `example` / `input` resolve no matter where you run odin from.
DAY_DIR :: #directory

Button_Kind :: enum {
	Append,  // [9]    -> a = 9
	Mul,     // [*9]   -> a = 9
	Div,     // [/2]   -> a = 2
	Replace, // [1->9] -> a = 1, b = 9
	Oct,     // [oct]
	Bksp,    // [bksp]
}

Button :: struct {
	kind: Button_Kind,
	a, b: int,
}

// Parse one "[...]" token's inner text (no brackets) into a Button.
parse_button :: proc(tok: string) -> (btn: Button, ok: bool) {
	switch {
	case tok == "oct":
		return Button{kind = .Oct}, true
	case tok == "bksp":
		return Button{kind = .Bksp}, true
	case strings.has_prefix(tok, "*"):
		n := strconv.parse_int(tok[1:], 10) or_return
		return Button{kind = .Mul, a = n}, true
	case strings.has_prefix(tok, "/"):
		n := strconv.parse_int(tok[1:], 10) or_return
		return Button{kind = .Div, a = n}, true
	}

	// "from->to"
	if arrow := strings.index(tok, "->"); arrow >= 0 {
		from := strconv.parse_int(tok[:arrow], 10) or_return
		to := strconv.parse_int(tok[arrow + 2:], 10) or_return
		return Button{kind = .Replace, a = from, b = to}, true
	}

	// plain number
	n := strconv.parse_int(tok, 10) or_return
	return Button{kind = .Append, a = n}, true
}

// Find every "[...]" in the input and parse it. Caller owns the result.
parse_buttons :: proc(input: string, allocator := context.allocator) -> [dynamic]Button {
	buttons := make([dynamic]Button, allocator)
	rest := input
	for {
		open := strings.index_byte(rest, '[')
		if open < 0 do break
		close := strings.index_byte(rest[open:], ']')
		if close < 0 do break
		close += open

		tok := strings.trim_space(rest[open + 1:close])
		btn, ok := parse_button(tok)
		if !ok {
			fmt.panicf("could not parse button %q", tok)
		}
		append(&buttons, btn)
		rest = rest[close + 1:]
	}
	return buttons
}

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

// Press one button on value v and return the new value.
apply :: proc(b: Button, v: int) -> int {
	buf_v: [32]u8 // room for any int as text (decimal or octal)
	buf_n: [32]u8

	switch b.kind {
	case .Append:
		// starting from a lone 0, the pressed number replaces it
		if v == 0 do return b.a
		s_v := strconv.write_int(buf_v[:], i64(v), 10)
		s_n := strconv.write_int(buf_n[:], i64(b.a), 10)
		joined := strings.concatenate({s_v, s_n}, context.temp_allocator)
		n, _ := strconv.parse_int(joined, 10)
		return n

	case .Mul:
		return v * b.a

	case .Div:
		return v / b.a // values stay >= 0, so this rounds down

	case .Replace:
		// value -> string, swap every `from` for `to`, string -> int
		s_v := strconv.write_int(buf_v[:], i64(v), 10)
		from := strconv.write_int(buf_n[:], i64(b.a), 10)
		to_buf: [32]u8
		to := strconv.write_int(to_buf[:], i64(b.b), 10)
		replaced, _ := strings.replace_all(s_v, from, to, context.temp_allocator)
		n, _ := strconv.parse_int(replaced, 10)
		return n

	case .Oct:
		// write v in base 8, then read those digits back as base 10
		s_oct := strconv.write_int(buf_v[:], i64(v), 8)
		n, _ := strconv.parse_int(s_oct, 10)
		return n

	case .Bksp:
		return v / 10 // drops the last digit; single digits become 0
	}
	return v
}

MAX_PRESSES :: 3

// Sum of every distinct value reachable from 0 in 1..MAX_PRESSES presses.
part1 :: proc(input: string) -> int {
	buttons := parse_buttons(input)
	defer delete(buttons)

	seen := make(map[int]struct{})
	defer delete(seen)

	// layer = values reachable in exactly `press` presses
	layer := make([dynamic]int)
	defer delete(layer)
	append(&layer, 0)

	for press in 1 ..= MAX_PRESSES {
		next := make([dynamic]int)
		for v in layer {
			for b in buttons {
				nv := apply(b, v)
				if nv in seen do continue // already reached; no need to expand again
				seen[nv] = {}
				append(&next, nv)
			}
		}
		delete(layer)
		layer = next
		free_all(context.temp_allocator) // strings made by apply
	}

	sum := 0
	for v in seen {
		sum += v
	}
	return sum
}

MAX_VALUE :: 9999 // anything over 4 digits: the press has no effect

// Sum of every distinct value reachable from 0 with any number of presses,
// where a press that would go past MAX_VALUE leaves the value unchanged.
part2 :: proc(input: string) -> int {
	buttons := parse_buttons(input)
	defer delete(buttons)

	seen := make(map[int]struct{})
	defer delete(seen)

	layer := make([dynamic]int)
	defer delete(layer)
	append(&layer, 0)

	// keep pressing until a whole layer turns up nothing new
	for len(layer) > 0 {
		next := make([dynamic]int)
		for v in layer {
			for b in buttons {
				nv := apply(b, v)
				if nv > MAX_VALUE do continue // no effect: value stays v, already seen
				if nv in seen do continue
				seen[nv] = {}
				append(&next, nv)
			}
		}
		delete(layer)
		layer = next
		free_all(context.temp_allocator)
	}

	sum := 0
	for v in seen {
		sum += v
	}
	return sum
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
EXAMPLE_PART1 :: 4268
EXAMPLE_PART2 :: 35332647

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

@(test)
test_parse_buttons :: proc(t: ^testing.T) {
	buttons := parse_buttons("[9] [*9] [/2] [1->9] [oct] [bksp]", context.temp_allocator)
	want := []Button{
		{kind = .Append, a = 9},
		{kind = .Mul, a = 9},
		{kind = .Div, a = 2},
		{kind = .Replace, a = 1, b = 9},
		{kind = .Oct},
		{kind = .Bksp},
	}
	testing.expect_value(t, len(buttons), len(want))
	for b, i in buttons {
		if i >= len(want) do break
		testing.expectf(t, b == want[i], "button %d: got %v, want %v", i, b, want[i])
	}
}

@(test)
test_apply_trace :: proc(t: ^testing.T) {
	// 0 -[9]-> 9 -[*9]-> 81 -[1->9]-> 89 -[oct]-> 131 -[/2]-> 65 -[bksp]-> 6
	buttons := parse_buttons("[9] [*9] [1->9] [oct] [/2] [bksp]", context.temp_allocator)
	want := []int{9, 81, 89, 131, 65, 6}
	v := 0
	for b, i in buttons {
		v = apply(b, v)
		testing.expectf(t, v == want[i], "step %d (%v): got %d, want %d", i, b, v, want[i])
	}
}

@(test)
test_apply_edges :: proc(t: ^testing.T) {
	testing.expect_value(t, apply({kind = .Oct}, 9), 11)
	testing.expect_value(t, apply({kind = .Oct}, 0), 0)
	testing.expect_value(t, apply({kind = .Bksp}, 7), 0)
	testing.expect_value(t, apply({kind = .Bksp}, 0), 0)
	testing.expect_value(t, apply({kind = .Append, a = 7}, 0), 7)
	testing.expect_value(t, apply({kind = .Append, a = 7}, 12), 127)
	testing.expect_value(t, apply({kind = .Replace, a = 0, b = 8}, 100), 188)
	testing.expect_value(t, apply({kind = .Replace, a = 1, b = 9}, 0), 0)
}
