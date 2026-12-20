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

// ---------------------------------------------------------------------------
// Rooms
// ---------------------------------------------------------------------------

// The four door cells of a mundane picture.
Door :: enum { L, R, U, D }

UNREACHABLE :: -1

Room :: struct {
	name:    u8,
	letters: []string,         // recursive-mode grid (room names)
	picture: []string,         // mundane-mode grid ('#' and '.')
	doors:   [Door][2]int,     // (row, col) of each door in the picture
	dist:    [Door][Door]int,  // steps door -> door inside the picture, or UNREACHABLE
}

// Splits the input into blocks of non-empty lines. The file is a repeating
// pattern of three blocks: `Room "X":`, the letters grid, the picture grid.
// The returned strings point into `input`, so keep `input` alive.
parse_rooms :: proc(input: string, allocator := context.allocator) -> map[u8]Room {
	rooms := make(map[u8]Room, allocator)

	blocks := make([dynamic][]string, context.temp_allocator)
	current := make([dynamic]string, context.temp_allocator)
	lines := strings.split_lines(input, context.temp_allocator)
	for raw in lines {
		line := strings.trim_space(raw) // also drops a trailing '\r'
		if line == "" {
			if len(current) > 0 {
				append(&blocks, current[:])
				current = make([dynamic]string, context.temp_allocator)
			}
			continue
		}
		append(&current, line)
	}
	if len(current) > 0 {
		append(&blocks, current[:])
	}

	for i := 0; i + 2 < len(blocks); i += 3 {
		header := blocks[i][0] // Room "T":
		assert(strings.has_prefix(header, "Room \""), "expected a Room header")

		room: Room
		room.name = header[6]
		room.letters = clone_lines(blocks[i + 1], allocator)
		room.picture = clone_lines(blocks[i + 2], allocator)
		room.doors = find_doors(room.picture)
		room.dist = door_distances(room.picture, room.doors)
		rooms[room.name] = room
	}
	return rooms
}

// Frees everything parse_rooms allocated.
destroy_rooms :: proc(rooms: ^map[u8]Room) {
	for _, room in rooms {
		delete(room.letters)
		delete(room.picture)
	}
	delete(rooms^)
}

@(private = "file")
clone_lines :: proc(lines: []string, allocator := context.allocator) -> []string {
	out := make([]string, len(lines), allocator)
	copy(out, lines)
	return out
}

// Finds the single '.' on each outer edge of a square picture.
find_doors :: proc(picture: []string) -> (doors: [Door][2]int) {
	n := len(picture)
	for i in 0 ..< n {
		if picture[i][0] == '.'     { doors[.L] = {i, 0} }
		if picture[i][n - 1] == '.' { doors[.R] = {i, n - 1} }
		if picture[0][i] == '.'     { doors[.U] = {0, i} }
		if picture[n - 1][i] == '.' { doors[.D] = {n - 1, i} }
	}
	return
}

// BFS from each door, staying inside this one picture.
door_distances :: proc(picture: []string, doors: [Door][2]int) -> (dist: [Door][Door]int) {
	for from in Door {
		steps := bfs(picture, doors[from])
		defer delete(steps)
		for to in Door {
			r, c := doors[to][0], doors[to][1]
			dist[from][to] = steps[r * len(picture) + c]
		}
	}
	return
}

// Steps from `start` to every cell (row-major, UNREACHABLE for walls / cut-off cells).
bfs :: proc(picture: []string, start: [2]int, allocator := context.allocator) -> []int {
	n := len(picture)
	steps := make([]int, n * n, allocator)
	for &s in steps { s = UNREACHABLE }

	queue := make([dynamic][2]int, context.temp_allocator)
	append(&queue, start)
	steps[start[0] * n + start[1]] = 0

	DIRS :: [4][2]int{{-1, 0}, {1, 0}, {0, -1}, {0, 1}}
	for head := 0; head < len(queue); head += 1 {
		cur := queue[head]
		for d in DIRS {
			r, c := cur[0] + d[0], cur[1] + d[1]
			if r < 0 || r >= n || c < 0 || c >= n { continue }
			if picture[r][c] != '.' { continue }
			if steps[r * n + c] != UNREACHABLE { continue }
			steps[r * n + c] = steps[cur[0] * n + cur[1]] + 1
			append(&queue, [2]int{r, c})
		}
	}
	return steps
}

print_room :: proc(room: Room) {
	fmt.printfln("Room %q  doors: %v", rune(room.name), room.doors)
	for from in Door {
		fmt.printf("  %v:", from)
		for to in Door {
			d := room.dist[from][to]
			if d == UNREACHABLE { fmt.printf("  %v=-", to) } else { fmt.printf("  %v=%d", to, d) }
		}
		fmt.println()
	}
}

// ---------------------------------------------------------------------------
// Building small versions of the map
// ---------------------------------------------------------------------------

// A square map stored row by row: cell (r, c) is cells[r * width + c].
Grid :: struct {
	cells: []u8,
	width: int,
}

// Fast lookup from a room's letter to the room (nil if no such room).
Room_Table :: [256]^Room

make_room_table :: proc(rooms: ^map[u8]Room) -> (table: Room_Table) {
	for name, &room in rooms {
		table[name] = &room
	}
	return
}

// The starting map: the start room's letters grid, before any expansion.
start_grid :: proc(table: Room_Table, start: u8, allocator := context.allocator) -> Grid {
	room := table[start]
	assert(room != nil, "unknown start room")
	n := len(room.letters)
	cells := make([]u8, n * n, allocator)
	for i in 0 ..< n {
		copy(cells[i * n:], room.letters[i])
	}
	return Grid{cells = cells, width = n}
}

// Replace every letter with that room's letters grid.
expand :: proc(g: Grid, table: Room_Table, allocator := context.allocator) -> Grid {
	return replace_cells(g, table, .Letters, allocator)
}

// Replace every letter with that room's picture ('#' / '.').
deploy :: proc(g: Grid, table: Room_Table, allocator := context.allocator) -> Grid {
	return replace_cells(g, table, .Picture, allocator)
}

@(private = "file")
Which :: enum { Letters, Picture }

// Shared by expand / deploy: each cell becomes an n x n block.
@(private = "file")
replace_cells :: proc(g: Grid, table: Room_Table, which: Which, allocator := context.allocator) -> Grid {
	old_cells := g.cells
	first := table[old_cells[0]]
	n := len(first.letters) // every room grid is n x n
	w := g.width
	W := w * n

	out := make([]u8, W * W, allocator)
	for r in 0 ..< w {
		for c in 0 ..< w {
			room := table[old_cells[r * w + c]]
			assert(room != nil, "map refers to an unknown room")
			grid := room.letters if which == .Letters else room.picture
			for i in 0 ..< n {
				row := grid[i]
				base := (r * n + i) * W + c * n
				for j in 0 ..< n {
					out[base + j] = row[j]
				}
			}
		}
	}
	return Grid{cells = out, width = W}
}

// Fewest steps from any '.' in the left column to any '.' in the right column,
// or UNREACHABLE. Uses the grid itself to mark visited cells, so the grid is
// scribbled on: pass a map you don't need afterwards.
shortest_left_to_right :: proc(g: Grid) -> int {
	w := g.width
	cells := g.cells

	frontier := make([dynamic]int)
	next := make([dynamic]int)
	defer delete(frontier)
	defer delete(next)

	for r in 0 ..< w {
		i := r * w
		if cells[i] == '.' {
			cells[i] = 'o'
			append(&frontier, i)
		}
	}

	for steps := 0; len(frontier) > 0; steps += 1 {
		for i in frontier {
			r, c := i / w, i % w
			if c == w - 1 { return steps }
			if r > 0     && cells[i - w] == '.' { cells[i - w] = 'o'; append(&next, i - w) }
			if r < w - 1 && cells[i + w] == '.' { cells[i + w] = 'o'; append(&next, i + w) }
			if c > 0     && cells[i - 1] == '.' { cells[i - 1] = 'o'; append(&next, i - 1) }
			if c < w - 1 && cells[i + 1] == '.' { cells[i + 1] = 'o'; append(&next, i + 1) }
		}
		frontier, next = next, frontier
		clear(&next)
	}
	return UNREACHABLE
}

// Same search as shortest_left_to_right, but it never builds the '#'/'.' map.
// `letters` is the map *before* deploying; wall-or-floor is worked out per cell:
//   room          = letters[R / n][C / n]
//   cell in room  = picture[R % n][C % n]
// Visited cells are 1 bit each instead of 1 byte.
shortest_left_to_right_lookup :: proc(letters: Grid, table: Room_Table) -> int {
	n := len(table[letters.cells[0]].picture)
	w := letters.width // width in rooms
	W := w * n         // width in cells

	is_open :: #force_inline proc(letters: Grid, table: Room_Table, n, R, C: int) -> bool {
		room := table[letters.cells[(R / n) * letters.width + C / n]]
		return room.picture[R % n][C % n] == '.'
	}

	visited := make([]u64, (W * W + 63) / 64)
	defer delete(visited)
	// Returns true the first time a cell is seen, and marks it.
	visit :: #force_inline proc(visited: []u64, i: int) -> bool {
		word, bit := i / 64, u64(1) << uint(i % 64)
		if visited[word] & bit != 0 { return false }
		visited[word] |= bit
		return true
	}

	frontier := make([dynamic]int)
	next := make([dynamic]int)
	defer delete(frontier)
	defer delete(next)

	for R in 0 ..< W {
		if is_open(letters, table, n, R, 0) && visit(visited, R * W) {
			append(&frontier, R * W)
		}
	}

	DIRS :: [4][2]int{{-1, 0}, {1, 0}, {0, -1}, {0, 1}}
	for steps := 0; len(frontier) > 0; steps += 1 {
		for i in frontier {
			R, C := i / W, i % W
			if C == W - 1 { return steps }
			for d in DIRS {
				r, c := R + d[0], C + d[1]
				if r < 0 || r >= W || c < 0 || c >= W { continue }
				if !is_open(letters, table, n, r, c) { continue }
				if visit(visited, r * W + c) { append(&next, r * W + c) }
			}
		}
		frontier, next = next, frontier
		clear(&next)
	}
	return UNREACHABLE
}

// ---------------------------------------------------------------------------
// Door graph: rooms as pipe tiles
// ---------------------------------------------------------------------------

// A node is one door of one room on the letters map: node = cell * 4 + door.
Door_Entry :: struct {
	node: int,
	dist: int,
}

door_entry_less :: proc(a, b: Door_Entry) -> bool { return a.dist < b.dist }

// Fewest steps from any left-column '.' to any right-column '.' of the map you
// would get by deploying `letters`, without deploying it.
//   inside a room:  door -> door, cost from the room's table
//   between rooms:  R -> neighbour's L, D -> neighbour's U (and back), cost 1
shortest_door_graph :: proc(letters: Grid, table: Room_Table) -> int {
	w := letters.width
	room_at :: #force_inline proc(letters: Grid, table: Room_Table, cell: int) -> ^Room {
		return table[letters.cells[cell]]
	}

	best := make([]int, w * w * len(Door))
	defer delete(best)
	for &b in best { b = max(int) }

	queue: pq.Priority_Queue(Door_Entry)
	pq.init(&queue, door_entry_less, pq.default_swap_proc(Door_Entry))
	defer pq.destroy(&queue)

	// Start: the L door of every room in the left column (it sits in column 0).
	for r in 0 ..< w {
		cell := r * w
		room := room_at(letters, table, cell)
		if room.dist[.L][.L] == UNREACHABLE { continue } // no L door at all
		node := cell * 4 + int(Door.L)
		best[node] = 0
		pq.push(&queue, Door_Entry{node, 0})
	}

	for pq.len(queue) > 0 {
		cur := pq.pop(&queue)
		if cur.dist > best[cur.node] { continue } // stale entry

		cell, door := cur.node / 4, Door(cur.node % 4)
		r, c := cell / w, cell % w

		// Finish: an R door in the right column.
		if door == .R && c == w - 1 { return cur.dist }

		relax :: #force_inline proc(queue: ^pq.Priority_Queue(Door_Entry), best: []int, node, dist: int) {
			if dist < best[node] {
				best[node] = dist
				pq.push(queue, Door_Entry{node, dist})
			}
		}

		// Inside this room: to its other connected doors.
		room := room_at(letters, table, cell)
		for to in Door {
			d := room.dist[door][to]
			if to == door || d == UNREACHABLE { continue }
			relax(&queue, best, cell * 4 + int(to), cur.dist + d)
		}

		// Through this door into the neighbour, which we enter by the opposite door.
		nr, nc := r, c
		opposite: Door
		switch door {
		case .L: nc -= 1; opposite = .R
		case .R: nc += 1; opposite = .L
		case .U: nr -= 1; opposite = .D
		case .D: nr += 1; opposite = .U
		}
		if nr < 0 || nr >= w || nc < 0 || nc >= w { continue } // edge of the map
		next_cell := nr * w + nc
		if room_at(letters, table, next_cell).dist[opposite][opposite] == UNREACHABLE { continue }
		relax(&queue, best, next_cell * 4 + int(opposite), cur.dist + 1)
	}
	return UNREACHABLE
}

// Shortest path after `expansions` expansions using the door graph.
door_graph :: proc(table: Room_Table, start: u8, expansions: int) -> int {
	g := start_grid(table, start)
	for _ in 0 ..< expansions {
		bigger := expand(g, table)
		delete(g.cells)
		g = bigger
	}
	defer delete(g.cells)
	return shortest_door_graph(g, table)
}

// Shortest path after `expansions` recursive expansions.
// Builds the letters map, then searches it with lookups (no deployed map in memory).
// Memory at k expansions: letters map (n^(k+1))^2 bytes + visited bits (n^(k+2))^2 / 8 bytes.
brute_force :: proc(table: Room_Table, start: u8, expansions: int) -> int {
	g := start_grid(table, start)
	for _ in 0 ..< expansions {
		bigger := expand(g, table)
		delete(g.cells)
		g = bigger
	}
	defer delete(g.cells)
	return shortest_left_to_right_lookup(g, table)
}

// The original version: deploys the whole map and searches that. Uses ~8x more
// memory; kept as a cross-check for the lookup version.
brute_force_deployed :: proc(table: Room_Table, start: u8, expansions: int) -> int {
	g := start_grid(table, start)
	for _ in 0 ..< expansions {
		bigger := expand(g, table)
		delete(g.cells)
		g = bigger
	}
	walls := deploy(g, table)
	delete(g.cells)
	defer delete(walls.cells)
	return shortest_left_to_right(walls)
}

// ---------------------------------------------------------------------------
// Level tables: a whole block treated as one big room
// ---------------------------------------------------------------------------
//
// A level-0 room is one picture. A level-(k+1) room X is X's letters grid with
// every letter replaced by a level-k room. In both the example and the input,
// only the middle opening on each side of a block connects to anything, so a
// block of any level behaves like a room with 4 doors and a door-to-door table.
//
// "Start with T, do E expansions, deploy" is a level-(E+1) T block.

EXPANSIONS :: 8

// tables[room letter][from][to] = steps between that block's doors, or UNREACHABLE.
Level_Tables :: [256][Door][Door]int

// Level 0: straight from each room's picture.
level0_tables :: proc(table: Room_Table) -> (out: Level_Tables) {
	for &t in out { t = unreachable_table() }
	for room, name in table {
		if room != nil { out[name] = room.dist }
	}
	return
}

// Level k -> level k+1: for every room, run the door graph on its letters
// grid, treating each letter as a level-k room.
next_level_tables :: proc(table: Room_Table, prev: ^Level_Tables) -> (out: Level_Tables) {
	for &t in out { t = unreachable_table() }
	for room, name in table {
		if room == nil { continue }
		for from in Door {
			out[name][from] = block_distances(room.letters, prev, from)
		}
	}
	return
}

@(private = "file")
unreachable_table :: proc() -> (t: [Door][Door]int) {
	for &row in t { for &d in row { d = UNREACHABLE } }
	return
}

// The block's door on each side is the matching door of the middle room on that side.
@(private = "file")
block_door :: proc(n: int, door: Door) -> (r, c: int) {
	m := n / 2
	switch door {
	case .L: return m, 0
	case .R: return m, n - 1
	case .U: return 0, m
	case .D: return n - 1, m
	}
	return
}

// Dijkstra over the doors of the rooms in `letters` (an n x n grid of room
// letters, each a room with table `tables[letter]`), from the block's `from`
// door to each of the block's 4 doors.
block_distances :: proc(letters: []string, tables: ^Level_Tables, from: Door) -> (out: [Door]int) {
	n := len(letters)
	for &d in out { d = UNREACHABLE }

	best := make([]int, n * n * len(Door), context.temp_allocator)
	for &b in best { b = max(int) }

	queue: pq.Priority_Queue(Door_Entry)
	pq.init(&queue, door_entry_less, pq.default_swap_proc(Door_Entry), allocator = context.temp_allocator)

	sr, sc := block_door(n, from)
	start := (sr * n + sc) * 4 + int(from)
	best[start] = 0
	pq.push(&queue, Door_Entry{start, 0})

	for pq.len(queue) > 0 {
		cur := pq.pop(&queue)
		if cur.dist > best[cur.node] { continue }

		cell, door := cur.node / 4, Door(cur.node % 4)
		r, c := cell / n, cell % n
		t := &tables[letters[r][c]]

		relax :: #force_inline proc(queue: ^pq.Priority_Queue(Door_Entry), best: []int, node, dist: int) {
			if dist < best[node] {
				best[node] = dist
				pq.push(queue, Door_Entry{node, dist})
			}
		}

		// Inside this room.
		for to in Door {
			d := t[door][to]
			if to == door || d == UNREACHABLE { continue }
			relax(&queue, best, cell * 4 + int(to), cur.dist + d)
		}

		// Through the door into the neighbour (1 step), entering by the opposite door.
		nr, nc := r, c
		opposite: Door
		switch door {
		case .L: nc -= 1; opposite = .R
		case .R: nc += 1; opposite = .L
		case .U: nr -= 1; opposite = .D
		case .D: nr += 1; opposite = .U
		}
		if nr < 0 || nr >= n || nc < 0 || nc >= n { continue } // leaves the block
		relax(&queue, best, (nr * n + nc) * 4 + int(opposite), cur.dist + 1)
	}

	for to in Door {
		r, c := block_door(n, to)
		d := best[(r * n + c) * 4 + int(to)]
		if d != max(int) { out[to] = d }
	}
	return
}

// The [L][R] distance of a level-`level` block of room `start`.
crossing_at_level :: proc(table: Room_Table, start: u8, level: int) -> int {
	tables := level0_tables(table)
	for _ in 0 ..< level {
		tables = next_level_tables(table, &tables)
	}
	return tables[start][.L][.R]
}

part1 :: proc(input: string) -> int {
	rooms := parse_rooms(input)
	defer destroy_rooms(&rooms)
	table := make_room_table(&rooms)

	tables := level0_tables(table)
	for level in 1 ..= EXPANSIONS + 1 {
		tables = next_level_tables(table, &tables)
		fmt.printfln("level %d T (%d expansions): L->R = %d", level, level - 1, tables['T'][.L][.R])
	}
	return tables['T'][.L][.R]
}

power :: proc(base, exp: int) -> int {
	x := 1
	for _ in 0 ..< exp { x *= base }
	return x
}

// Groups rooms by which door pairs connect inside them, e.g. "L-D U-R".
print_room_summary :: proc(rooms: map[u8]Room) {
	groups := make(map[string][dynamic]u8, context.temp_allocator)
	for name, room in rooms {
		sig := door_signature(room, context.temp_allocator)
		if sig not_in groups { groups[sig] = make([dynamic]u8, context.temp_allocator) }
		append(&groups[sig], name)
	}
	fmt.printfln("%d rooms, %dx%d each. Connected door pairs:", len(rooms), len(rooms['T'].picture), len(rooms['T'].picture))
	for sig, names in groups {
		fmt.printfln("  %-24s %s", sig if sig != "" else "(none: dead end)", string(names[:]))
	}
}

door_signature :: proc(room: Room, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	for a in Door {
		for c in Door {
			if c <= a || room.dist[a][c] == UNREACHABLE { continue }
			if strings.builder_len(b) > 0 { strings.write_byte(&b, ' ') }
			fmt.sbprintf(&b, "%v-%v=%d", a, c, room.dist[a][c])
		}
	}
	return strings.to_string(b)
}

part2 :: proc(input: string) -> int {
	// TODO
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
EXAMPLE_PART1 :: 19472200 // 8 expansions, from the puzzle text
EXAMPLE_PART2 :: 0

read_example :: proc(t: ^testing.T) -> string {
	path := DAY_DIR + "example.txt"
	data, err := os.read_entire_file(path, context.temp_allocator)
	testing.expectf(t, err == nil, "could not read %q: %v", path, os.error_string(err))
	return string(data)
}

@(test)
test_room_t_doors :: proc(t: ^testing.T) {
	rooms := parse_rooms(read_example(t), context.temp_allocator)
	room, ok := rooms['t']
	testing.expect(t, ok, "room 't' not parsed")
	testing.expect_value(t, len(rooms), 4)
	testing.expect_value(t, room.dist[.L][.D], 4)
	testing.expect_value(t, room.dist[.U][.R], 4)
	testing.expect_value(t, room.dist[.L][.R], UNREACHABLE)
}

@(test)
test_brute_force_zero_expansions :: proc(t: ^testing.T) {
	rooms := parse_rooms(read_example(t), context.temp_allocator)
	table := make_room_table(&rooms)
	testing.expect_value(t, brute_force(table, 'T', 0), 40)
}

@(test)
test_lookup_matches_deployed :: proc(t: ^testing.T) {
	rooms := parse_rooms(read_example(t), context.temp_allocator)
	table := make_room_table(&rooms)
	for k in 0 ..= 2 {
		testing.expect_value(t, brute_force(table, 'T', k), brute_force_deployed(table, 'T', k))
	}
}

@(test)
test_door_graph_matches_brute_force :: proc(t: ^testing.T) {
	rooms := parse_rooms(read_example(t), context.temp_allocator)
	table := make_room_table(&rooms)
	for k in 0 ..= 3 {
		testing.expect_value(t, door_graph(table, 'T', k), brute_force(table, 'T', k))
	}
}

@(test)
test_levels_match_brute_force :: proc(t: ^testing.T) {
	rooms := parse_rooms(read_example(t), context.temp_allocator)
	table := make_room_table(&rooms)
	testing.expect_value(t, crossing_at_level(table, 'T', 1), 40)
	for k in 0 ..= 3 {
		testing.expect_value(t, crossing_at_level(table, 'T', k + 1), brute_force(table, 'T', k))
	}
}

@(test)
test_part1 :: proc(t: ^testing.T) {
	testing.expect_value(t, part1(read_example(t)), EXAMPLE_PART1)
}

@(test)
test_part2 :: proc(t: ^testing.T) {
	testing.expect_value(t, part2(read_example(t)), EXAMPLE_PART2)
}
