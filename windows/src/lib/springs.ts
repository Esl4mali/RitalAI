/** The bouncy curve shared with Android (`Springs.kt`): a CSS `linear()` list with about 12% overshoot. */
const POINTS = [
  0, 0.04, 0.142, 0.281, 0.435, 0.589, 0.731, 0.853, 0.953, 1.028, 1.079, 1.111, 1.125, 1.125, 1.116, 1.101,
  1.082, 1.062, 1.043, 1.027, 1.012, 1.001, 0.993, 0.988, 0.985, 0.984, 0.985, 0.986, 0.988, 0.991, 1,
];

export function bounce(t: number): number {
  const x = Math.min(1, Math.max(0, t)) * (POINTS.length - 1);
  const i = Math.min(Math.floor(x), POINTS.length - 2);
  return POINTS[i] + (POINTS[i + 1] - POINTS[i]) * (x - i);
}

export const BOUNCE_EASING = `linear(${POINTS.join(",")})`;
