#include <stdio.h>
#include <stdlib.h>
#include <stdbool.h>
#include <time.h>

// Dimensions MUST be odd numbers so walls surround every cell cleanly
#define ROWS 15
#define COLS 25

// Grid symbols
#define WALL '#'
#define PATH ' '
#define SOLUTION '.'
#define START 'S'
#define END 'E'

typedef struct {
    int r, c;
} Point;

char maze[ROWS][COLS];
bool visited[ROWS][COLS];
Point parent[ROWS][COLS]; // Used by BFS to reconstruct the shortest path

// 4-directional movement vectors (Up, Right, Down, Left)
int dr[] = {-1, 0, 1, 0};
int dc[] = {0, 1, 0, -1};

// Initialize the grid completely with walls
void initMaze() {
    for (int r = 0; r < ROWS; r++) {
        for (int c = 0; c < COLS; c++) {
            maze[r][c] = WALL;
            visited[r][c] = false;
        }
    }
}

// Check if coordinates are inside the outer boundary walls
bool isValid(int r, int c) {
    return r > 0 && r < ROWS - 1 && c > 0 && c < COLS - 1;
}

// 1. GRAPH GENERATION: Randomized DFS (Recursive Backtracker)
// Steps by 2 units to leave a 1-cell wall between carved passages
void generateMazeDFS(int r, int c) {
    visited[r][c] = true;
    maze[r][c] = PATH;

    // Create a random permutation of the 4 directions
    int dirs[] = {0, 1, 2, 3};
    for (int i = 0; i < 4; i++) {
        int j = rand() % 4;
        int temp = dirs[i];
        dirs[i] = dirs[j];
        dirs[j] = temp;
    }

    for (int i = 0; i < 4; i++) {
        int d = dirs[i];
        int nr = r + dr[d] * 2;
        int nc = c + dc[d] * 2;

        if (isValid(nr, nc) && !visited[nr][nc]) {
            // Knock down the wall between (r, c) and (nr, nc)
            maze[r + dr[d]][c + dc[d]] = PATH;
            generateMazeDFS(nr, nc);
        }
    }
}

// 2. GRAPH PATHFINDING: Breadth-First Search (BFS)
// Guarantees the shortest path in an unweighted grid graph
bool solveMazeBFS(Point start, Point end) {
    // Reset visited array for traversal
    for (int r = 0; r < ROWS; r++) {
        for (int c = 0; c < COLS; c++) {
            visited[r][c] = false;
        }
    }

    // Simple array-based FIFO queue for BFS
    Point queue[ROWS * COLS];
    int front = 0, rear = 0;

    queue[rear++] = start;
    visited[start.r][start.c] = true;
    parent[start.r][start.c] = (Point){-1, -1};

    while (front < rear) {
        Point curr = queue[front++];

        // Target reached
        if (curr.r == end.r && curr.c == end.c) {
            return true;
        }

        // Explore all 4 adjacent vertices
        for (int i = 0; i < 4; i++) {
            int nr = curr.r + dr[i];
            int nc = curr.c + dc[i];

            if (isValid(nr, nc) && !visited[nr][nc] && maze[nr][nc] != WALL) {
                visited[nr][nc] = true;
                parent[nr][nc] = curr;
                queue[rear++] = (Point){nr, nc};
            }
        }
    }
    return false; // No path exists
}

// Backtrack from End to Start using the parent matrix
void markShortestPath(Point start, Point end) {
    Point curr = parent[end.r][end.c];
    while (curr.r != start.r || curr.c != start.c) {
        maze[curr.r][curr.c] = SOLUTION;
        curr = parent[curr.r][curr.c];
    }
    maze[start.r][start.c] = START;
    maze[end.r][end.c] = END;
}

void printMaze() {
    for (int r = 0; r < ROWS; r++) {
        for (int c = 0; c < COLS; c++) {
            putchar(maze[r][c]);
        }
        putchar('\n');
    }
}

int main() {
    srand((unsigned int)time(NULL));

    Point start = {1, 1};
    Point end = {ROWS - 2, COLS - 2};

    initMaze();
    generateMazeDFS(start.r, start.c);

    printf("Generated Labyrinth (DFS Spanning Tree):\n");
    maze[start.r][start.c] = START;
    maze[end.r][end.c] = END;
    printMaze();

    if (solveMazeBFS(start, end)) {
        markShortestPath(start, end);
        printf("\nSolved Labyrinth (BFS Shortest Path):\n");
        printMaze();
    } else {
        printf("\nNo solution found.\n");
    }

    return 0;
}

