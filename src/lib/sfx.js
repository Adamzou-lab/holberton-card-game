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
	if (ctx.state === 'suspended') ctx.resume();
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

export const sfx = {
	charge: () => tone(110, 0.9, { type: 'sawtooth', to: 330, peak: 0.04 }),
	tear: () => noise(0.4),
	flip: () => tone(420, 0.14, { type: 'triangle', to: 880, peak: 0.07 }),
	/** Accord plus riche pour les raretés hautes. @param {number} level */
	reveal: (level) => {
		const notes = [523.25, 659.25, 783.99, 1046.5, 1318.5];
		const count = Math.min(level, notes.length - 1) + 1;
		for (let i = 0; i < count; i++) tone(notes[i], 0.5, { delay: i * 0.07, peak: 0.08 });
	}
};
