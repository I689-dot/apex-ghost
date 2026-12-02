const env = import.meta.env as { VITE_SERVER_URL?: string; VITE_ASSET_BASE?: string; DEV: boolean };

/** Realtime server base URL (http/https; ws/wss is derived). */
export const SERVER_URL: string = (env.VITE_SERVER_URL ?? `http://${location.hostname || 'localhost'}:8787`).replace(/\/$/, '');

export const IS_DEV = env.DEV;

/**
 * The website's circuits are the cartoon ones, built in the page from each layout (game/cartoonPlan.ts): the
 * realistic maps were 19-32 MB a circuit and kept a race loading for over a minute when several players downloaded
 * at once. `?realmaps` brings the realistic maps back on a dev server (they are not on the website any more).
 */
export const CARTOON_TRACKS: boolean = !(env.DEV && typeof location !== 'undefined' && new URLSearchParams(location.search).has('realmaps'));

/**
 * Where the game data (cars, maps, engine sounds) comes from: next to the page on the website; in the mobile
 * app, the website's copy (VITE_ASSET_BASE), so the APK stays small (see DECISIONS.md, "Mobile app").
 */
export const ASSET_BASE: string = env.VITE_ASSET_BASE ? env.VITE_ASSET_BASE.replace(/\/?$/, '/') : import.meta.env.BASE_URL;
