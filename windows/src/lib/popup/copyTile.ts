/** Puts the copy tile right after Translate, or first when Translate is not in the menu. */
export function withCopyTile<T extends { id: string }>(tiles: T[], copy: T | null): T[] {
  if (!copy) return tiles;
  const at = tiles.findIndex((tile) => tile.id === "translate") + 1;
  return [...tiles.slice(0, at), copy, ...tiles.slice(at)];
}
