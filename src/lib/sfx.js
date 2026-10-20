// Sons générés en direct avec Web Audio : aucun fichier audio à charger.

/** @type {AudioContext | null} */
let ctx = null;
let muted = false;
try {
	muted = localStorage.getItem('hcg-muted') === '1';
} catch {
	// stockage indisponible (navigation privée) : son activé par défaut
}

export function isMuted() {
	return muted;
}

/** @param {boolean} value */
export function setMuted(value) {
	muted = value;
	try {
		localStorage.setItem('hcg-muted', value ? '1' : '0');
	} catch {
		// sans conséquence
	}
}

function audio() {
	if (muted || typeof window === 'undefined') return null;
	const AudioCtx = window.AudioContext ?? /** @type {any} */ (window).webkitAudioContext;
	if (!AudioCtx) return null;
	ctx ??= new AudioCtx();
	// iOS peut laisser le contexte « interrupted » après un appel ou un verrouillage.
	if (ctx.state !== 'running') ctx.resume();
	return ctx;
}

/**
 * @param {GainNode} gainNode
 * @param {number} start
 * @param {number} attack
 * @param {number} peak
 * @param {number} duration
 */
function envelope(gainNode, start, attack, peak, duration) {
	gainNode.gain.setValueAtTime(0.0001, start);
	gainNode.gain.exponentialRampToValueAtTime(peak, start + attack);
	gainNode.gain.exponentialRampToValueAtTime(0.0001, start + duration);
}

/**
 * @param {number} freq
 * @param {number} duration
 * @param {{ type?: OscillatorType, peak?: number, delay?: number, to?: number }} [options]
 */
function tone(freq, duration, { type = 'sine', peak = 0.15, delay = 0, to } = {}) {
	const a = audio();
	if (!a) return;
	const start = a.currentTime + delay;
	const osc = a.createOscillator();
	const gain = a.createGain();
	osc.type = type;
	osc.frequency.setValueAtTime(freq, start);
	if (to) osc.frequency.exponentialRampToValueAtTime(to, start + duration);
	envelope(gain, start, 0.01, peak, duration);
	osc.connect(gain).connect(a.destination);
	osc.start(start);
	osc.stop(start + duration + 0.05);
}

/**
 * @param {number} duration
 * @param {{ from?: number, to?: number, peak?: number }} [options]
 */
function noise(duration, { from = 6000, to = 900, peak = 0.2 } = {}) {
	const a = audio();
	if (!a) return;
	const start = a.currentTime;
	const buffer = a.createBuffer(1, Math.ceil(a.sampleRate * duration), a.sampleRate);
	const data = buffer.getChannelData(0);
	for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
	const src = a.createBufferSource();
	src.buffer = buffer;
	const filter = a.createBiquadFilter();
	filter.type = 'bandpass';
	filter.Q.value = 1.2;
	filter.frequency.setValueAtTime(from, start);
	filter.frequency.exponentialRampToValueAtTime(to, start + duration);
	const gain = a.createGain();
	envelope(gain, start, 0.02, peak, duration);
	src.connect(filter).connect(gain).connect(a.destination);
	src.start(start);
}

/**
 * Grondement grave (bruit filtré en passe-bas).
 * @param {number} duration
 * @param {number} peak
 */
function rumbleNoise(duration, peak) {
	const a = audio();
	if (!a) return;
	const start = a.currentTime;
	const buffer = a.createBuffer(1, Math.ceil(a.sampleRate * duration), a.sampleRate);
	const data = buffer.getChannelData(0);
	for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
	const src = a.createBufferSource();
	src.buffer = buffer;
	const filter = a.createBiquadFilter();
	filter.type = 'lowpass';
	filter.frequency.value = 140;
	const gain = a.createGain();
	gain.gain.setValueAtTime(0.0001, start);
	gain.gain.exponentialRampToValueAtTime(peak, start + duration * 0.7);
	gain.gain.exponentialRampToValueAtTime(0.0001, start + duration);
	src.connect(filter).connect(gain).connect(a.destination);
	src.start(start);
}

export const sfx = {
	charge: () => tone(110, 0.9, { type: 'sawtooth', to: 330, peak: 0.04 }),
	tear: () => noise(0.4),
	flip: () => tone(420, 0.14, { type: 'triangle', to: 880, peak: 0.07 }),
	/** Souffle quand une carte part. */
	whoosh: () => noise(0.22, { from: 2400, to: 500, peak: 0.07 }),
	/** Tension qui monte avant une carte très rare. @param {number} intensity 0,8 à 1,2 */
	riser: (intensity) => {
		tone(180, 0.75 * intensity, { type: 'sawtooth', to: 700 * intensity, peak: 0.035 });
		tone(360, 0.75 * intensity, { type: 'triangle', to: 1400 * intensity, peak: 0.03 });
	},
	/** Grondement sous le suspense. @param {number} intensity */
	rumble: (intensity) => rumbleNoise(0.8 * intensity, 0.25 * intensity),
	/** Accord de révélation : plus de notes et des scintillements pour les niveaux hauts. @param {number} tier 0 à 5 */
	reveal: (tier) => {
		const notes = [523.25, 659.25, 783.99, 1046.5, 1318.5, 1567.98];
		const count = Math.min(tier, notes.length - 1) + 1;
		for (let i = 0; i < count; i++) tone(notes[i], 0.6, { delay: i * 0.07, peak: 0.08 });
		if (tier >= 4) {
			tone(130.81, 1.4, { type: 'triangle', peak: 0.12 });
			for (let i = 0; i < (tier >= 5 ? 10 : 6); i++) {
				tone(2093 + Math.random() * 1500, 0.18, {
					type: 'sine',
					delay: 0.3 + i * 0.06,
					peak: 0.03
				});
			}
		}
	}
};
