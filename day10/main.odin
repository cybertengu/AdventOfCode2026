package main

import pq "core:container/priority_queue"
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

// A spot in a region's grid.
Pos :: struct {
	r, c: int,
}

// Up, down, left, right.
STEPS := [4]Pos{{-1, 0}, {1, 0}, {0, -1}, {0, 1}}

// Splits the input into regions (separated by an empty line), each a list of rows.
parse :: proc(input: string) -> [][]string {
	regions := make([dynamic][]string, context.temp_allocator)
	rows := make([dynamic]string, context.temp_allocator)

	for line in strings.split_lines(strings.trim_space(input), context.temp_allocator) {
		if line == "" {
			if len(rows) > 0 do append(&regions, rows[:])
			rows = make([dynamic]string, context.temp_allocator)
		} else {
			append(&rows, line)
		}
	}
	if len(rows) > 0 do append(&regions, rows[:])
	return regions[:]
}

// Breadth-first search from `start` to the nearest shelter.
// BFS visits every spot 1 step away, then every spot 2 steps away, and so on,
// so the first shelter it reaches is the closest one.
// The path returned leaves out `start`, so len(path) is the instruction count.
shortest_path :: proc(grid: []string, start: Pos) -> (path: []Pos, ok: bool) {
	// came_from[spot] = the spot we stepped from. Also marks spots as visited.
	came_from := make(map[Pos]Pos, context.temp_allocator)
	queue := make([dynamic]Pos, context.temp_allocator)
	came_from[start] = start
	append(&queue, start)

	// The queue grows while we walk it, so use an index instead of popping.
	for i := 0; i < len(queue); i += 1 {
		cur := queue[i]

		if grid[cur.r][cur.c] == 'S' {
			// Follow came_from back to the start to recover the path.
			steps := make([dynamic]Pos, context.temp_allocator)
			for p := cur; p != start; p = came_from[p] {
				append(&steps, p)
			}
			return steps[:], true
		}

		for step in STEPS {
			next := Pos{cur.r + step.r, cur.c + step.c}
			// Crystals surround every region, so we can't step off the grid.
			if grid[next.r][next.c] == '#' do continue
			if next in came_from do continue
			came_from[next] = cur
			append(&queue, next)
		}
	}
	return nil, false
}

// Total instructions to get every robot in one region to its nearest shelter.
// Robots go one at a time. Overlaps are only printed, not avoided.
region_instructions :: proc(grid: []string, region: int) -> int {
	robots := make([dynamic]Pos, context.temp_allocator) // current positions
	for row, r in grid {
		for c in 0 ..< len(row) {
			if row[c] == '@' do append(&robots, Pos{r, c})
		}
	}

	total := 0
	for i in 0 ..< len(robots) {
		path, ok := shortest_path(grid, robots[i])
		if !ok {
			fmt.printfln("region %d: robot %d can't reach a shelter", region, i + 1)
			continue
		}

		// Does this path touch a spot where another robot is right now?
		for other, j in robots {
			if j == i do continue
			for p in path {
				if p == other {
					fmt.printfln("region %d: robot %d runs into robot %d at %v", region, i + 1, j + 1, p)
				}
			}
		}

		total += len(path)
		if len(path) > 0 do robots[i] = path[0] // path is backwards: [0] is the shelter
	}
	return total
}

part1 :: proc(input: string) -> int {
	product := 1
	for grid, i in parse(input) {
		product *= region_instructions(grid, i + 1)
	}
	return product
}

MAX_ROBOTS :: 12

// Stop searching a region after this many states, so it can't eat all the memory.
MAX_STATES :: 5_000_000

// Where every robot is, at one moment. Each spot is stored as a single number,
// r * cols + c, which keeps a state small. Unused robot slots stay 0.
State :: [MAX_ROBOTS]u16

// One entry in the priority queue.
Entry :: struct {
	state: State,
	used:  int, // instructions used to get here
	total: int, // used + farthest robot's distance: the lowest this could finish with
}

// Lowest total comes out of the queue first.
entry_less :: proc(a, b: Entry) -> bool {
	return a.total < b.total
}

// Steps from every spot to its nearest shelter, indexed by r * cols + c.
// One BFS that starts at all the shelters and spreads outward.
// Spots that can't reach a shelter stay -1.
shelter_distances :: proc(grid: []string) -> []int {
	cols := len(grid[0])
	dist := make([]int, len(grid) * cols, context.temp_allocator)
	queue := make([dynamic]Pos, context.temp_allocator)

	for row, r in grid {
		for c in 0 ..< len(row) {
			dist[r * cols + c] = -1
			if row[c] == 'S' {
				dist[r * cols + c] = 0
				append(&queue, Pos{r, c})
			}
		}
	}

	for i := 0; i < len(queue); i += 1 {
		cur := queue[i]
		for step in STEPS {
			next := Pos{cur.r + step.r, cur.c + step.c}
			if grid[next.r][next.c] == '#' do continue
			if dist[next.r * cols + next.c] != -1 do continue
			dist[next.r * cols + next.c] = dist[cur.r * cols + cur.c] + 1
			append(&queue, next)
		}
	}
	return dist
}

// The farthest robot's distance. Every instruction moves a robot at most one
// step, so this state needs at least this many more instructions.
farthest :: proc(dist: []int, state: State, robots: int) -> int {
	most := 0
	for i in 0 ..< robots {
		most = max(most, dist[state[i]])
	}
	return most
}

// Fewest instructions until every robot is in a shelter at the same time.
// This is A*: like BFS over whole states, but it always explores the state
// with the lowest possible total next.
// ok is false if it ran out of states or hit MAX_STATES.
together_instructions :: proc(grid: []string) -> (count: int, ok: bool) {
	cols := len(grid[0])
	dist := shelter_distances(grid)

	start: State
	robots := 0
	for row, r in grid {
		for c in 0 ..< len(row) {
			if row[c] == '@' {
				assert(robots < MAX_ROBOTS, "raise MAX_ROBOTS")
				start[robots] = u16(r * cols + c)
				if dist[start[robots]] == -1 do return 0, false // no shelter to reach
				robots += 1
			}
		}
	}

	// visited[state] = fewest instructions we've used to reach it so far.
	visited := make(map[State]int)
	defer delete(visited)
	queue: pq.Priority_Queue(Entry)
	pq.init(&queue, entry_less, pq.default_swap_proc(Entry))
	defer pq.destroy(&queue)

	visited[start] = 0
	pq.push(&queue, Entry{start, 0, farthest(dist, start, robots)})

	for pq.len(queue) > 0 {
		cur := pq.pop(&queue)

		// We found a shorter way here after this entry was added, so skip it.
		if cur.used > visited[cur.state] do continue

		// Everything left in the queue has a total at least this big,
		// so nothing can beat this finish.
		if all_sheltered(grid, cur.state, robots) do return cur.used, true

		for step in STEPS {
			next := move_all(grid, cur.state, robots, step)
			used := cur.used + 1
			if best, seen := visited[next]; seen && best <= used do continue
			if len(visited) >= MAX_STATES do return 0, false
			visited[next] = used
			pq.push(&queue, Entry{next, used, used + farthest(dist, next, robots)})
		}
	}
	return 0, false
}

// Gives every robot the same instruction. A robot facing a crystal stays put.
// Each robot is sealed in its own room, so robots can never overlap.
move_all :: proc(grid: []string, state: State, robots: int, step: Pos) -> State {
	cols := len(grid[0])
	next := state
	for i in 0 ..< robots {
		r := int(state[i]) / cols + step.r
		c := int(state[i]) % cols + step.c
		if grid[r][c] != '#' do next[i] = u16(r * cols + c)
	}
	return next
}

all_sheltered :: proc(grid: []string, state: State, robots: int) -> bool {
	cols := len(grid[0])
	for i in 0 ..< robots {
		spot := int(state[i])
		if grid[spot / cols][spot % cols] != 'S' do return false
	}
	return true
}

// Returns 0 if any region couldn't be solved.
part2 :: proc(input: string) -> int {
	product := 1
	for grid, i in parse(input) {
		count, ok := together_instructions(grid)
		if !ok {
			fmt.printfln("region %d: no solution found", i + 1)
			product = 0
			continue
		}
		product *= count
	}
	return product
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
EXAMPLE_PART1 :: 48384
EXAMPLE_PART2 :: 21 * 16 * 34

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
