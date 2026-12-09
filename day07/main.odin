package main

import "core:fmt"
import "core:math"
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

Kind :: enum {
	At,      // "A is at 10606,13707"         -> x, y
	From,    // "B is +17,-161 from A"        -> dx, dy, a
	Between, // "SHOVEL is between F and C"   -> a, b
}

Line :: struct {
	name: string,
	kind: Kind,
	a, b: string, // names this line depends on (From uses a, Between uses a and b)
	x, y: int,    // At: the position.  From: the offset (dx, dy).
}

// Splits "17,-161" (or "+17,-161") into two ints.
parse_pair :: proc(s: string) -> (x, y: int) {
	comma := strings.index_byte(s, ',')
	x, _ = strconv.parse_int(s[:comma])
	y, _ = strconv.parse_int(s[comma + 1:])
	return
}

// Turns every non-empty line into a Line. Strings point into `input`,
// so keep `input` alive while you use the result. Caller deletes the array.
parse :: proc(input: string) -> [dynamic]Line {
	lines: [dynamic]Line

	text := input
	for raw in strings.split_lines_iterator(&text) {
		raw := strings.trim_space(raw)
		if raw == "" do continue

		f := strings.fields(raw, context.temp_allocator)
		// f[0] = name, f[1] = "is", the rest depends on the kind
		line := Line{name = f[0]}
		switch {
		case f[2] == "at": // NAME is at X,Y
			line.kind = .At
			line.x, line.y = parse_pair(f[3])
		case f[2] == "between": // NAME is between A and B
			line.kind = .Between
			line.a, line.b = f[3], f[5]
		case: // NAME is DX,DY from A
			line.kind = .From
			line.x, line.y = parse_pair(f[2])
			line.a = f[4]
		}
		append(&lines, line)
	}
	return lines
}

// Finds the position of `target` (e.g. "SHOVEL" or "X").
// ok is false if it can never be worked out.
find :: proc(input: string, target: string) -> (pos: [2]int, ok: bool) {
	lines := parse(input)
	defer delete(lines)

	positions := make(map[string][2]int) // name -> {x, y} once known
	defer delete(positions)

	// Step 1: every "at" line is known straight away. Everything else is pending.
	pending: [dynamic]Line
	for line in lines {
		if line.kind == .At {
			positions[line.name] = {line.x, line.y}
		} else {
			append(&pending, line)
		}
	}

	// Step 2: rounds. Each line fills in any one name it can (forwards or
	// backwards). A line stays pending until every name in it is known.
	for (target not_in positions) {
		next: [dynamic]Line
		learned := false
		for line in pending {
			if name, p, solved := solve(line, positions); solved {
				positions[name] = p
				learned = true
			}
			if !done(line, positions) {
				append(&next, line)
			}
		}

		delete(pending)
		pending = next

		if !learned { // a whole round learned nothing new
			fmt.eprintfln("stuck: %s can't be found, %d lines unsolvable", target, len(pending))
			break
		}
	}
	delete(pending)

	pos, ok = positions[target]
	return
}

part1 :: proc(input: string) -> (pos: [2]int, ok: bool) {
	return find(input, "SHOVEL")
}

// Works out ONE missing name on this line, if enough of the others are known.
// Returns which name it learned and where it is; ok is false if it can't yet.
//
//   B is dx,dy from A:      B = A + (dx,dy)     A = B - (dx,dy)
//   Z is between X and Y:   Z = (X + Y) / 2     Y = 2*Z - X     X = 2*Z - Y
solve :: proc(line: Line, positions: map[string][2]int) -> (name: string, pos: [2]int, ok: bool) {
	switch line.kind {
	case .At:
		if line.name not_in positions {
			return line.name, {line.x, line.y}, true
		}
	case .From:
		offset := [2]int{line.x, line.y}
		b, b_known := positions[line.name]
		a, a_known := positions[line.a]
		if a_known && !b_known do return line.name, a + offset, true // forwards
		if b_known && !a_known do return line.a, b - offset, true // backwards
	case .Between:
		z, z_known := positions[line.name]
		x, x_known := positions[line.a]
		y, y_known := positions[line.b]
		if x_known && y_known && !z_known {
			sum := x + y
			assert(sum.x % 2 == 0 && sum.y % 2 == 0, "halfway point isn't exact")
			return line.name, sum / 2, true
		}
		if z_known && x_known && !y_known do return line.b, 2 * z - x, true
		if z_known && y_known && !x_known do return line.a, 2 * z - y, true
	}
	return
}

// A line is done when every name in it is known: it has nothing left to teach.
done :: proc(line: Line, positions: map[string][2]int) -> bool {
	switch line.kind {
	case .At:
		return line.name in positions
	case .From:
		return line.name in positions && line.a in positions
	case .Between:
		return line.name in positions && line.a in positions && line.b in positions
	}
	return false
}

part2 :: proc(input: string) -> (pos: [2]int, ok: bool) {
	return solve_equations(input, "X")
}

// Finds `target` by turning every line into an equation and solving them all
// together with Gaussian elimination.
//
// Each row is one equation: one column per name (how many of that name), then
// two right-side columns, one for x and one for y:
//
//   A is at 5,7             A = 5        row: A=1                 | 5, 7
//   B is dx,dy from A       B - A = dx   row: B=1, A=-1           | dx, dy
//   Z is between X and Y    2Z - X - Y = 0   row: Z=2, X=-1, Y=-1 | 0, 0
solve_equations :: proc(input: string, target: string) -> (pos: [2]int, ok: bool) {
	lines := parse(input)
	defer delete(lines)

	// Give every name its own column number.
	column := make(map[string]int)
	defer delete(column)
	add_name :: proc(column: ^map[string]int, name: string) {
		if name != "" && name not_in column^ do column[name] = len(column^)
	}
	for line in lines {
		add_name(&column, line.name)
		add_name(&column, line.a)
		add_name(&column, line.b)
	}
	if target not_in column do return

	names := len(column)
	RX := names     // column of the x right side
	RY := names + 1 // column of the y right side

	// Build the table: one row per line.
	rows := make([][]f64, len(lines))
	defer {
		for row in rows do delete(row)
		delete(rows)
	}
	for line, i in lines {
		row := make([]f64, names + 2)
		switch line.kind {
		case .At:
			row[column[line.name]] = 1
			row[RX], row[RY] = f64(line.x), f64(line.y)
		case .From:
			row[column[line.name]] += 1
			row[column[line.a]] -= 1 // += / -= so "A is +0,+0 from A" still adds up right
			row[RX], row[RY] = f64(line.x), f64(line.y)
		case .Between:
			row[column[line.name]] += 2
			row[column[line.a]] -= 1
			row[column[line.b]] -= 1
		}
		rows[i] = row
	}

	// Eliminate, one column at a time. picked[c] = the row picked for column c.
	picked := make([]int, names)
	defer delete(picked)
	used := make([]bool, len(rows))
	defer delete(used)

	EPS :: 1e-9 // anything this close to 0 counts as 0

	for c in 0 ..< names {
		picked[c] = -1

		// 1. pick an unused row with a non-zero number in this column
		//    (the biggest one, which keeps float rounding errors small)
		best := -1
		for r in 0 ..< len(rows) {
			if used[r] || abs(rows[r][c]) < EPS do continue
			if best == -1 || abs(rows[r][c]) > abs(rows[best][c]) do best = r
		}
		if best == -1 do continue // no row can give us this name
		used[best] = true
		picked[c] = best
		p := rows[best]

		// 2. divide that row so this column becomes 1
		scale := p[c]
		for &v in p do v /= scale

		// 3. subtract it from every other row that has this column
		for r in 0 ..< len(rows) {
			if r == best do continue
			factor := rows[r][c]
			if abs(factor) < EPS do continue
			for v, k in p do rows[r][k] -= factor * v
		}
	}

	// The target's row must have a 1 under the target and 0 under every other
	// name. Otherwise it depends on something we can't know.
	t := column[target]
	if picked[t] == -1 do return
	row := rows[picked[t]]
	for c in 0 ..< names {
		if c != t && abs(row[c]) > 1e-6 do return
	}

	// Round to whole numbers, but complain if we're not close to one.
	x, y := math.round(row[RX]), math.round(row[RY])
	if abs(x - row[RX]) > 1e-6 || abs(y - row[RY]) > 1e-6 {
		fmt.eprintfln("%s isn't at whole numbers: %v,%v", target, row[RX], row[RY])
		return
	}
	return {int(x), int(y)}, true
}

// Prints "part N: x,y", or "not found" if it couldn't be worked out.
print_answer :: proc(label: string, pos: [2]int, ok: bool) {
	if ok {
		fmt.printfln("%s: %d,%d", label, pos.x, pos.y)
	} else {
		fmt.printfln("%s: not found", label)
	}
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
	print_answer("part 1", part1(input))
	print_answer("part 2", part2(input))
}

// Fill these in from the puzzle text, then run `odin test dayNN`.
EXAMPLE_PART1 :: [2]int{10185, 13797} // SHOVEL's position in the example

read_example :: proc(t: ^testing.T) -> string {
	path := DAY_DIR + "example.txt"
	data, err := os.read_entire_file(path, context.temp_allocator)
	testing.expectf(t, err == nil, "could not read %q: %v", path, os.error_string(err))
	return string(data)
}

@(test)
test_parse :: proc(t: ^testing.T) {
	lines := parse(read_example(t))
	defer delete(lines)

	testing.expect_value(t, len(lines), 8)
	testing.expect_value(t, lines[0], Line{name = "A", kind = .At, x = 10606, y = 13707})
	testing.expect_value(t, lines[1], Line{name = "B", kind = .From, a = "A", x = 17, y = -161})
	testing.expect_value(t, lines[5], Line{name = "SHOVEL", kind = .Between, a = "F", b = "C"})
}

@(test)
test_part1 :: proc(t: ^testing.T) {
	pos, ok := part1(read_example(t))
	testing.expect(t, ok, "SHOVEL not found")
	testing.expect_value(t, pos, EXAMPLE_PART1)
}

@(test)
test_part2 :: proc(t: ^testing.T) {
	// The example has no X, so part 2 should report "not found" rather than crash.
	_, ok := part2(read_example(t))
	testing.expect(t, !ok, "X shouldn't be findable in the example")
}

@(test)
test_equations_find_shovel :: proc(t: ^testing.T) {
	// The equation solver should agree with part 1 on the example.
	pos, ok := solve_equations(read_example(t), "SHOVEL")
	testing.expect(t, ok, "SHOVEL not found")
	testing.expect_value(t, pos, EXAMPLE_PART1)
}

@(test)
test_equations_hand_puzzle :: proc(t: ^testing.T) {
	// The puzzle you solved by hand: P = 2, Q = -2, R = -6 (x only; y is 0).
	input := "P is at 2,0\nQ is between P and R\nQ is +4,+0 from R\n"
	q, q_ok := solve_equations(input, "Q")
	r, r_ok := solve_equations(input, "R")
	testing.expect(t, q_ok && r_ok, "Q or R not found")
	testing.expect_value(t, q, [2]int{-2, 0})
	testing.expect_value(t, r, [2]int{-6, 0})
}
