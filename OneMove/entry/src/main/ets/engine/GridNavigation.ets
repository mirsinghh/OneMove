/**
 * Pure helpers for moving the focus around the patient's message grid (kept free of UI code so they can be tested).
 *
 * The grid is read left to right, top to bottom: index = row * columns + column.
 */

/**
 * Focus after moving one row up (dir = -1) or down (dir = +1). The movement wraps around: up from the top row goes to
 * the bottom row of the same column. If the last row is incomplete and has no tile in that column, the focus lands on
 * the last tile of that row.
 */
export function focusAfterRowMove(focus: number, itemCount: number, columns: number, dir: number): number {
  if (itemCount <= 0 || columns <= 0) {
    return focus;
  }
  const rows = Math.ceil(itemCount / columns);
  const row = Math.floor(focus / columns);
  const col = focus % columns;
  const target = (((row + dir) % rows + rows) % rows) * columns + col;
  return Math.min(target, itemCount - 1);
}
