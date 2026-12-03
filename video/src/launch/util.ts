import { ease } from "../hero/timeline";

/** 0 to 1, eased, from `at` over `d` seconds. */
export const fin = (t: number, at: number, d = 0.3) => ease((t - at) / d);
export const shown = (t: number, at: number) => t >= at;
export const clamp01 = (x: number) => Math.min(1, Math.max(0, x));
