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

TREE :: '#'

// Split the input into rows. Each row is a view into `input` (no copies),
// so grid[y][x] is the character at column x, row y.
// Uses the temp allocator, so there is nothing to delete.
read_grid :: proc(input: string) -> []string {
	grid := make([dynamic]string, context.temp_allocator)
	s := input
	for raw in strings.split_lines_iterator(&s) {
		line := strings.trim_space(raw)
		if line == "" {
			continue
		}
		append(&grid, line)
	}
	return grid[:]
}

part1 :: proc(input: string) -> int {
	grid := read_grid(input)
	height := len(grid)

	count := 0
	for y in 0 ..< height {
		row := grid[y]
		for x in 0 ..< len(row) {
			if row[x] != TREE {
				continue // only trees can be a top-left corner
			}

			// Every other tree to the right on this row could be the
			// top-right corner. Keep going along the whole row.
			for x2 in x + 1 ..< len(row) {
				if row[x2] != TREE {
					continue
				}
				size := x2 - x

				// Bottom corners are `size` rows down; stop at the bottom edge.
				if y + size >= height {
					break // a wider square would be even further down
				}
				below := grid[y + size]
				if below[x] == TREE && below[x2] == TREE {
					count += 1
				}
			}
		}
	}
	return count
}

Point :: struct {
	x, y: int,
}

part2 :: proc(input: string) -> int {
	grid := read_grid(input)
	height := len(grid)
	if height == 0 {
		return 0
	}
	width := len(grid[0])

	// True if (x, y) is on the grid and holds a tree.
	is_tree :: proc(grid: []string, width, height, x, y: int) -> bool {
		if x < 0 || x >= width || y < 0 || y >= height {
			return false // off the grid: that square doesn't fit
		}
		return grid[y][x] == TREE
	}

	// Collect every tree once so we can try every pair of them.
	trees := make([dynamic]Point, context.temp_allocator)
	for y in 0 ..< height {
		for x in 0 ..< width {
			if grid[y][x] == TREE {
				append(&trees, Point{x, y})
			}
		}
	}

	found := 0
	// Every ordered pair: A -> B and B -> A are both tried, so both
	// possible squares on either side of the line A-B get checked.
	for a in trees {
		for b in trees {
			if a == b {
				continue
			}
			// The side from A to B: end minus start.
			dx := b.x - a.x
			dy := b.y - a.y

			// Turn the side 90 degrees: (dx, dy) -> (-dy, dx).
			tx, ty := -dy, dx

			// C = B + turned side, D = A + turned side.
			if is_tree(grid, width, height, b.x + tx, b.y + ty) &&
			   is_tree(grid, width, height, a.x + tx, a.y + ty) {
				found += 1
			}
		}
	}

	// Each square is found once from each of its 4 sides (walking around it
	// in the direction where the turn points inward), so divide by 4.
	return found / 4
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
