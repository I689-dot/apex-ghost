/**
 * Pressing a driving action's key on the player's behalf: the game controller (gamepad.ts) and the phone's touch
 * controls (mobile/touchControls.ts) drive the game through the same key bindings as the keyboard, so every action
 * has one path, whatever presses it.
 */
import { settings, type ControlAction } from '../settings';

/** The `key` value a synthetic event carries for the codes that are not letters. */
const KEY_NAMES: Record<string, string> = { Escape: 'Escape', Tab: 'Tab', Space: ' ', Enter: 'Enter' };

export function dispatchKey(code: string, key: string, down: boolean): void {
  window.dispatchEvent(new KeyboardEvent(down ? 'keydown' : 'keyup', { code, key, bubbles: true, cancelable: true }));
}

/** Presses or releases the first key bound to an action. */
export function pressAction(action: ControlAction, down: boolean): void {
  const code = settings.bindings[action][0];
  if (!code) return;
  dispatchKey(code, KEY_NAMES[code] ?? code.replace(/^Key/, '').toLowerCase(), down);
}
