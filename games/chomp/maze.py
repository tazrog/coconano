"""maze.py -- the maze: 28 x 31 tiles, as the arcade game's.

  #  wall        .  dot         o  energizer      (space)  path, no dot
  X  outside the maze (drawn as nothing, a wall to everything that moves)
  -  the ghost house door      T  tunnel path (ghosts slow down on it)
"""
MAZE = [
    "############################",
    "#............##............#",
    "#.####.#####.##.#####.####.#",
    "#o####.#####.##.#####.####o#",
    "#.####.#####.##.#####.####.#",
    "#..........................#",
    "#.####.##.########.##.####.#",
    "#.####.##.########.##.####.#",
    "#......##....##....##......#",
    "######.##### ## #####.######",
    "XXXXX#.##### ## #####.#XXXXX",
    "XXXXX#.##          ##.#XXXXX",
    "XXXXX#.## ###--### ##.#XXXXX",
    "######.## #      # ##.######",
    "TTTTTT.   #      #   .TTTTTT",
    "######.## #      # ##.######",
    "XXXXX#.## ######## ##.#XXXXX",
    "XXXXX#.##          ##.#XXXXX",
    "XXXXX#.## ######## ##.#XXXXX",
    "######.## ######## ##.######",
    "#............##............#",
    "#.####.#####.##.#####.####.#",
    "#.####.#####.##.#####.####.#",
    "#o..##.......  .......##..o#",
    "###.##.##.########.##.##.###",
    "###.##.##.########.##.##.###",
    "#......##....##....##......#",
    "#.##########.##.##########.#",
    "#.##########.##.##########.#",
    "#..........................#",
    "############################",
]
W, H = 28, 31
assert len(MAZE) == H and all(len(r) == W for r in MAZE), [len(r) for r in MAZE]

def at(x, y):
    if 0 <= y < H:
        if 0 <= x < W:
            return MAZE[y][x]
        if MAZE[y][0] == 'T':               # the tunnel runs on past the edge
            return 'T'
    return 'X'

def is_wall(c):
    return c in '#X-'

# The ghost house: the tiles inside it, and the door above it.
HOUSE = [(x, y) for y in (13, 14, 15) for x in range(11, 17)]
DOOR = [(13, 12), (14, 12)]
# Tiles where ghosts may not turn upward in scatter and chase (the arcade's
# two pairs either side of the house and of Pac-Man's start).
NO_UP = [(12, 11), (15, 11), (12, 23), (15, 23)]

if __name__ == "__main__":
    dots = sum(r.count('.') for r in MAZE)
    pills = sum(r.count('o') for r in MAZE)
    print("dots", dots, "energizers", pills)
    assert dots == 240 and pills == 4
