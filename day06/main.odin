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

// Step 1: BUILD the two-way neighbor table.
// "50-38" means 50 gets 38 AND 38 gets 50.
parse :: proc(input: string) -> map[int][dynamic]int {
	neighbors := make(map[int][dynamic]int)

	text := input
	for line in strings.split_lines_iterator(&text) {
		line := strings.trim_space(line)
		if line == "" do continue

		parts := strings.split(line, "-", context.temp_allocator) // "72", "89,20,85,80"
		a, _ := strconv.parse_int(parts[0])

		for s in strings.split(parts[1], ",", context.temp_allocator) {
			b, _ := strconv.parse_int(s)
			add_neighbor(&neighbors, a, b) // a -> b
			add_neighbor(&neighbors, b, a) // b -> a
		}
	}
	return neighbors
}

add_neighbor :: proc(neighbors: ^map[int][dynamic]int, light, other: int) {
	list := neighbors[light] // empty list if light isn't in the map yet
	append(&list, other)
	neighbors[light] = list // store it back (append may have moved it)
}

part1 :: proc(input: string) -> int {
	neighbors := parse(input)
	defer {
		for _, list in neighbors do delete(list)
		delete(neighbors)
	}

	removed := make(map[int]bool) // lights we've crossed out
	defer delete(removed)
	remaining := len(neighbors)

	// Steps 2 + 3: COUNT live neighbors, PEEL the ring. Repeat until one is left.
	for round := 1; remaining > 1; round += 1 {
		ring: [dynamic]int
		defer delete(ring)

		// Find the WHOLE ring first...
		for light, list in neighbors {
			if removed[light] do continue
			alive := 0
			for n in list {
				if !removed[n] do alive += 1
			}
			if alive < 4 do append(&ring, light)
		}

		if len(ring) == 0 do break // safety: nothing to peel, avoid looping forever

		// ...then cross them all out at once.
		for light in ring do removed[light] = true
		remaining -= len(ring)
		fmt.printfln("round %d: peeled %d, %d left", round, len(ring), remaining)
	}

	// The one light that was never removed is the center.
	for light in neighbors {
		if !removed[light] do return light
	}
	return 0
}

// A light whose real coordinate the puzzle gives us.
Anchor :: struct {
	id:    int,
	coord: [2]int, // x, y
}

// ---- Step A: build a grid of ids, in our own (row, col) ----
//
// Returns grid[row][col] = id, and pos[id] = {row, col}.
// Both are allocated with the temp allocator, so no cleanup is needed.
build_grid :: proc(neighbors: map[int][dynamic]int) -> (grid: [][]int, pos: map[int][2]int, ok: bool) {
	// The grid is n x n, so n = square root of the number of lights.
	n := 0
	for n * n < len(neighbors) do n += 1
	if n * n != len(neighbors) {
		fmt.eprintln("not a square grid:", len(neighbors), "lights")
		return
	}

	grid = make([][]int, n, context.temp_allocator)
	for &row in grid do row = make([]int, n, context.temp_allocator)
	pos = make(map[int][2]int, context.temp_allocator)

	place :: proc(grid: [][]int, pos: ^map[int][2]int, id, r, c: int) {
		grid[r][c] = id
		pos[id] = {r, c}
	}

	// Row 0: start at any corner (2 neighbors)...
	corner := -1
	for light, list in neighbors {
		if len(list) == 2 {
			corner = light
			break
		}
	}
	if corner == -1 do return
	place(grid, &pos, corner, 0, 0)

	// ...then walk along the border: the next cell is an unplaced neighbor with < 4 neighbors.
	for c in 1 ..< n {
		next := -1
		for nb in neighbors[grid[0][c - 1]] {
			if nb not_in pos && len(neighbors[nb]) < 4 {
				next = nb
				break // at the corner both neighbors qualify; either one is fine
			}
		}
		if next == -1 do return
		place(grid, &pos, next, 0, c)
	}

	// Every row after that: the cell below grid[r-1][c] is its ONLY unplaced neighbor
	// (above, left and right of it are already placed).
	for r in 1 ..< n {
		for c in 0 ..< n {
			below := -1
			for nb in neighbors[grid[r - 1][c]] {
				if nb not_in pos {
					below = nb
					break
				}
			}
			if below == -1 do return
			place(grid, &pos, below, r, c)
		}
	}

	return grid, pos, true
}

// ---- Step B: match our grid to the real coordinates ----
//
// real = offset + row * down + col * right
// where `down` and `right` are unit steps (along x or y, + or -) at right angles.
// That's 4 choices for `down` x 2 for `right` = 8 orientations. Try them all.
Orientation :: struct {
	down, right, offset: [2]int,
}

find_orientation :: proc(pos: map[int][2]int, anchors: [3]Anchor) -> (o: Orientation, ok: bool) {
	dirs := [4][2]int{{1, 0}, {-1, 0}, {0, 1}, {0, -1}}

	for down in dirs {
		for right in dirs {
			// Must be at right angles: dot product is 0.
			if down.x * right.x + down.y * right.y != 0 do continue

			// Use anchor 1 to work out the offset...
			p0 := pos[anchors[0].id]
			offset := anchors[0].coord - (p0[0] * down + p0[1] * right)

			// ...then check ALL anchors land where the puzzle says.
			matches := true
			for a in anchors {
				p := pos[a.id]
				if offset + p[0] * down + p[1] * right != a.coord {
					matches = false
					break
				}
			}
			if matches do return {down, right, offset}, true
		}
	}
	return {}, false
}

part2 :: proc(input: string, anchors: [3]Anchor, target: int) -> [2]int {
	neighbors := parse(input)
	defer {
		for _, list in neighbors do delete(list)
		delete(neighbors)
	}

	_, pos, ok := build_grid(neighbors)
	if !ok {
		fmt.eprintln("could not build the grid")
		return {}
	}

	o, found := find_orientation(pos, anchors)
	if !found {
		fmt.eprintln("no orientation matches all three anchors")
		return {}
	}

	p := pos[target]
	return o.offset + p[0] * o.down + p[1] * o.right
}

// Known coordinates and the id we're looking for, per file.
EXAMPLE_ANCHORS :: [3]Anchor{{1, {11, 20}}, {2, {10, 22}}, {3, {12, 20}}}
EXAMPLE_TARGET :: 7
INPUT_ANCHORS :: [3]Anchor{{1, {47, 30}}, {2, {29, 59}}, {3, {56, 35}}}
INPUT_TARGET :: 2026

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

	// Part 2 needs the known coordinates, which differ per file.
	switch which {
	case "example":
		xy := part2(input, EXAMPLE_ANCHORS, EXAMPLE_TARGET)
		fmt.printfln("part 2: id %d is at %d,%d", EXAMPLE_TARGET, xy.x, xy.y)
	case "input":
		xy := part2(input, INPUT_ANCHORS, INPUT_TARGET)
		fmt.printfln("part 2: id %d is at %d,%d", INPUT_TARGET, xy.x, xy.y)
	case:
		fmt.println("part 2: skipped (no known coordinates for this file)")
	}
}

// Fill these in from the puzzle text, then run `odin test dayNN`.
EXAMPLE_PART1 :: 6
EXAMPLE_PART2 :: [2]int{12, 22}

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
	testing.expect_value(t, part2(read_example(t), EXAMPLE_ANCHORS, EXAMPLE_TARGET), EXAMPLE_PART2)
}
