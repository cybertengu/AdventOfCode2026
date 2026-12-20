package main

import "core:fmt"
import "core:os"
import "core:slice"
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

// The four directions a trace can connect to.
Dir :: enum {
	N,
	S,
	E,
	W,
}
Dirs :: bit_set[Dir]

// The six traces. A tile's candidates are a bit_set of these.
Trace :: enum {
	Vert, // |
	Horiz, // -
	F,
	Seven, // 7
	L,
	J,
}
Traces :: bit_set[Trace]

// Which directions each trace connects to.
CONNECTS := [Trace]Dirs {
	.Vert  = {.N, .S},
	.Horiz = {.E, .W},
	.F     = {.S, .E},
	.Seven = {.S, .W},
	.L     = {.N, .E},
	.J     = {.N, .W},
}

// Base print time of each trace, in microseconds.
BASE := [Trace]int {
	.Vert  = 2,
	.Horiz = 3,
	.F     = 5,
	.Seven = 7,
	.L     = 11,
	.J     = 13,
}

// Row/column step for each direction, and the direction pointing back.
DR := [Dir]int {
	.N = -1,
	.S = 1,
	.E = 0,
	.W = 0,
}
DC := [Dir]int {
	.N = 0,
	.S = 0,
	.E = 1,
	.W = -1,
}
OPPOSITE := [Dir]Dir {
	.N = .S,
	.S = .N,
	.E = .W,
	.W = .E,
}

// Maps a grid character to its trace; ok is false for '.' and '#'.
char_to_trace :: proc(ch: u8) -> (t: Trace, ok: bool) {
	switch ch {
	case '|':
		return .Vert, true
	case '-':
		return .Horiz, true
	case 'F':
		return .F, true
	case '7':
		return .Seven, true
	case 'L':
		return .L, true
	case 'J':
		return .J, true
	}
	return {}, false
}

// The grid, plus its size. Tiles are numbered i = r * cols + c, so a
// whole set of candidates fits in one flat slice that is cheap to copy.
Board :: struct {
	lines:      []string,
	rows, cols: int,
	open_count: int, // tiles that aren't '#'
}

parse :: proc(input: string) -> Board {
	b: Board
	b.lines = strings.split_lines(strings.trim_space(input), context.temp_allocator)
	b.rows = len(b.lines)
	b.cols = len(b.lines[0])
	for line in b.lines {
		for ch in transmute([]u8)line {
			if ch != '#' do b.open_count += 1
		}
	}
	return b
}

// Is (r, c) on the board and not an obstruction?
is_open :: proc(b: Board, r, c: int) -> bool {
	if r < 0 || r >= b.rows || c < 0 || c >= b.cols do return false
	return b.lines[r][c] != '#'
}

// Start: damaged tiles get all 6 traces, printed tiles only their own.
// Obstructions keep an empty set and are never looked at.
start_candidates :: proc(b: Board) -> []Traces {
	cand := make([]Traces, b.rows * b.cols, context.temp_allocator)
	for r in 0 ..< b.rows {
		for c in 0 ..< b.cols {
			ch := b.lines[r][c]
			if ch == '#' do continue
			if t, ok := char_to_trace(ch); ok {
				cand[r * b.cols + c] = {t}
			} else {
				cand[r * b.cols + c] = ~Traces{} // all 6
			}
		}
	}
	return cand
}

// Does trace t at (r, c) agree with all 4 neighbours?
fits :: proc(b: Board, cand: []Traces, r, c: int, t: Trace) -> bool {
	for d in Dir {
		want := d in CONNECTS[t] // does t point this way?
		nr, nc := r + DR[d], c + DC[d]

		if !is_open(b, nr, nc) {
			// Edge or '#': only OK if we don't point into it.
			if want do return false
			continue
		}

		// Need at least one neighbour candidate that points back at us
		// exactly when we point at it.
		back := OPPOSITE[d]
		matched := false
		for u in cand[nr * b.cols + nc] {
			if (back in CONNECTS[u]) == want {
				matched = true
				break
			}
		}
		if !matched do return false
	}
	return true
}

// Push the open neighbours of tile i: they need re-checking when i changes.
push_neighbours :: proc(b: Board, queue: ^[dynamic]int, i: int) {
	r, c := i / b.cols, i % b.cols
	for d in Dir {
		nr, nc := r + DR[d], c + DC[d]
		if is_open(b, nr, nc) do append(queue, nr * b.cols + nc)
	}
}

// Part 1's crossing-off loop. Instead of re-scanning the whole grid every
// pass, it keeps a queue of tiles to re-check: when a tile loses a
// candidate, only its neighbours can be affected. Same result, much
// faster, which matters because part 2 runs this thousands of times.
// Returns false if some tile ends up with zero candidates.
propagate :: proc(b: Board, cand: []Traces, queue: ^[dynamic]int) -> bool {
	for len(queue) > 0 {
		i := pop(queue)
		r, c := i / b.cols, i % b.cols
		before := cand[i]
		for t in before {
			if !fits(b, cand, r, c, t) do cand[i] -= {t}
		}
		if cand[i] == before do continue
		if cand[i] == {} {
			clear(queue)
			return false
		}
		push_neighbours(b, queue, i)
	}
	return true
}

// Walk along decided tiles. Returns true if some walk gets back to its
// start in fewer moves than there are open tiles: a loop that's too small.
// A walk that reaches an undecided tile is an open chain, which is fine.
// visited is scratch space passed in so we don't allocate on every trial.
has_small_loop :: proc(b: Board, cand: []Traces, visited: []bool) -> bool {
	slice.zero(visited)
	for start in 0 ..< len(cand) {
		if visited[start] || card(cand[start]) != 1 do continue
		prev, cur, moves := -1, start, 0
		for {
			visited[cur] = true
			r, c := cur / b.cols, cur % b.cols

			// Take whichever connection of this tile we didn't come in by.
			next := -1
			for t in cand[cur] {
				for d in CONNECTS[t] {
					n := (r + DR[d]) * b.cols + (c + DC[d])
					if n != prev {
						next = n
						break
					}
				}
			}
			moves += 1

			if next == start {
				if moves < b.open_count do return true
				break
			}
			if card(cand[next]) != 1 || visited[next] do break // open chain
			prev, cur = cur, next
		}
	}
	return false
}

// Total: tiles with exactly one candidate left, base time x factor.
total_time :: proc(b: Board, cand: []Traces) -> int {
	total := 0
	for i in 0 ..< len(cand) {
		if card(cand[i]) != 1 do continue
		r, c := i / b.cols, i % b.cols
		for t in cand[i] { 	// runs once: the only candidate
			total += BASE[t] * (1 + r + 1000 * c)
		}
	}
	return total
}

// Queue up every open tile, so propagate checks the whole grid once.
queue_all :: proc(b: Board, cand: []Traces, queue: ^[dynamic]int) {
	for i in 0 ..< len(cand) {
		if cand[i] != {} do append(queue, i)
	}
}

part1 :: proc(input: string) -> int {
	b := parse(input)
	cand := start_candidates(b)
	queue := make([dynamic]int, context.temp_allocator)
	queue_all(b, cand, &queue)
	propagate(b, cand, &queue)
	return total_time(b, cand)
}

part2 :: proc(input: string) -> int {
	b := parse(input)
	cand := start_candidates(b)
	queue := make([dynamic]int, context.temp_allocator)
	queue_all(b, cand, &queue)
	propagate(b, cand, &queue)

	// Scratch space, reused for every trial.
	trial := make([]Traces, len(cand), context.temp_allocator)
	visited := make([]bool, len(cand), context.temp_allocator)

	// Repeat until a whole round crosses nothing off.
	changed := true
	for changed {
		changed = false
		for i in 0 ..< len(cand) {
			// Pretend: only undecided tiles, only candidates they still have.
			if card(cand[i]) < 2 do continue
			for t in cand[i] {
				if t not_in cand[i] do continue // crossed off earlier this round

				copy(trial, cand)
				trial[i] = {t}
				clear(&queue)
				push_neighbours(b, &queue, i)

				// Check: a tile with zero candidates, or a loop that's too small.
				if propagate(b, trial, &queue) && !has_small_loop(b, trial, visited) {
					continue // t is still possible
				}

				// t is impossible: cross it off for real and let it spread.
				cand[i] -= {t}
				clear(&queue)
				push_neighbours(b, &queue, i)
				propagate(b, cand, &queue)
				changed = true
			}
		}
	}

	return total_time(b, cand)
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
EXAMPLE_PART1 :: 290521
EXAMPLE_PART2 :: 662985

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
