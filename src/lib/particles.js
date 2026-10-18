// Moteur de particules sur un <canvas> posé par-dessus la scène.
// Formes : point, étoile, traînée, éclat. Couleurs additives pour un rendu lumineux.

/** @typedef {'dot' | 'star' | 'streak' | 'shard'} Shape */
/**
 * @typedef {{
 *   x: number, y: number, vx: number, vy: number, life: number, max: number, size: number,
 *   color: string, shape: Shape, rot: number, vr: number, gravity: number, drag: number, ambient: boolean
 * }} Particle
 */
/**
 * @typedef {{
 *   count: number, colors: string[], shape?: Shape,
 *   speed?: [number, number], size?: [number, number], life?: [number, number],
 *   angle?: [number, number], gravity?: number, drag?: number
 * }} BurstOptions
 */

const rand = (/** @type {number} */ a, /** @type {number} */ b) => a + Math.random() * (b - a);
const pick = (/** @type {string[]} */ list) => list[Math.floor(Math.random() * list.length)];

export class Particles {
	/** @param {HTMLCanvasElement} canvas */
	constructor(canvas) {
		this.canvas = canvas;
		this.ctx = /** @type {CanvasRenderingContext2D} */ (canvas.getContext('2d'));
		/** @type {Particle[]} */
		this.items = [];
		this.ambientColor = '#ffffff';
		this.last = 0;
		this.raf = 0;
		this.w = 0;
		this.h = 0;
		this.dpr = 1;
		this.resize = this.resize.bind(this);
		this.frame = this.frame.bind(this);
		this.resize();
		addEventListener('resize', this.resize);
		this.raf = requestAnimationFrame(this.frame);
	}

	resize() {
		this.dpr = Math.min(devicePixelRatio || 1, 2);
		this.w = this.canvas.clientWidth;
		this.h = this.canvas.clientHeight;
		this.canvas.width = Math.round(this.w * this.dpr);
		this.canvas.height = Math.round(this.h * this.dpr);
	}

	/**
	 * Poussières qui montent lentement dans toute la scène.
	 * @param {string} color
	 * @param {number} count
	 */
	ambient(color, count) {
		this.ambientColor = color;
		this.items = this.items.filter((p) => !p.ambient);
		for (let i = 0; i < count; i++) this.items.push(this.dust(true));
	}

	/** @param {boolean} anywhere */
	dust(anywhere) {
		const max = rand(6, 14);
		return /** @type {Particle} */ ({
			x: rand(0, this.w),
			y: anywhere ? rand(0, this.h) : this.h + 10,
			vx: rand(-6, 6),
			vy: rand(-22, -8),
			life: anywhere ? rand(0, max) : 0,
			max,
			size: rand(0.6, 2.2),
			color: this.ambientColor,
			shape: 'dot',
			rot: 0,
			vr: 0,
			gravity: 0,
			drag: 0,
			ambient: true
		});
	}

	/**
	 * Gerbe de particules depuis un point de l'écran.
	 * @param {number} x
	 * @param {number} y
	 * @param {BurstOptions} o
	 */
	burst(x, y, o) {
		const [smin, smax] = o.speed ?? [120, 420];
		const [zmin, zmax] = o.size ?? [2, 5];
		const [lmin, lmax] = o.life ?? [0.6, 1.3];
		const [amin, amax] = o.angle ?? [0, Math.PI * 2];
		for (let i = 0; i < o.count; i++) {
			const angle = rand(amin, amax);
			const speed = rand(smin, smax);
			this.items.push({
				x,
				y,
				vx: Math.cos(angle) * speed,
				vy: Math.sin(angle) * speed,
				life: 0,
				max: rand(lmin, lmax),
				size: rand(zmin, zmax),
				color: pick(o.colors),
				shape: o.shape ?? 'dot',
				rot: rand(0, Math.PI * 2),
				vr: rand(-8, 8),
				gravity: o.gravity ?? 0,
				drag: o.drag ?? 1.6,
				ambient: false
			});
		}
	}

	clear() {
		this.items = this.items.filter((p) => p.ambient);
	}

	destroy() {
		cancelAnimationFrame(this.raf);
		removeEventListener('resize', this.resize);
	}

	/** @param {number} now */
	frame(now) {
		const dt = Math.min(0.05, this.last ? (now - this.last) / 1000 : 0.016);
		this.last = now;
		const ctx = this.ctx;
		ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
		ctx.clearRect(0, 0, this.w, this.h);
		ctx.globalCompositeOperation = 'lighter';

		/** @type {Particle[]} */
		const keep = [];
		for (const p of this.items) {
			p.life += dt;
			if (p.life >= p.max) {
				if (p.ambient) keep.push(this.dust(false));
				continue;
			}
			const slow = Math.exp(-p.drag * dt);
			p.vx *= slow;
			p.vy = p.vy * slow + p.gravity * dt;
			p.x += p.vx * dt;
			p.y += p.vy * dt;
			p.rot += p.vr * dt;
			const t = p.life / p.max;
			// Apparition rapide, puis fondu.
			const alpha = p.ambient ? Math.sin(t * Math.PI) * 0.5 : Math.min(1, t * 8) * (1 - t);
			this.draw(p, alpha, p.ambient ? p.size : p.size * (1 - t * 0.5));
			keep.push(p);
		}
		this.items = keep;
		this.raf = requestAnimationFrame(this.frame);
	}

	/**
	 * @param {Particle} p
	 * @param {number} alpha
	 * @param {number} size
	 */
	draw(p, alpha, size) {
		const ctx = this.ctx;
		ctx.globalAlpha = Math.max(0, alpha);
		ctx.fillStyle = p.color;
		ctx.strokeStyle = p.color;
		ctx.save();
		ctx.translate(p.x, p.y);
		switch (p.shape) {
			case 'streak': {
				// Traînée orientée dans le sens du mouvement.
				const len = Math.min(60, Math.hypot(p.vx, p.vy) * 0.05);
				ctx.rotate(Math.atan2(p.vy, p.vx));
				ctx.lineWidth = size;
				ctx.lineCap = 'round';
				ctx.beginPath();
				ctx.moveTo(-len, 0);
				ctx.lineTo(0, 0);
				ctx.stroke();
				break;
			}
			case 'star': {
				ctx.rotate(p.rot);
				ctx.beginPath();
				for (let i = 0; i < 8; i++) {
					const r = i % 2 ? size * 0.35 : size * 1.4;
					const a = (i * Math.PI) / 4;
					ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r);
				}
				ctx.closePath();
				ctx.fill();
				break;
			}
			case 'shard': {
				ctx.rotate(p.rot);
				ctx.beginPath();
				ctx.moveTo(0, -size * 1.6);
				ctx.lineTo(size, size);
				ctx.lineTo(-size * 0.8, size * 0.6);
				ctx.closePath();
				ctx.fill();
				break;
			}
			default:
				ctx.beginPath();
				ctx.arc(0, 0, size, 0, Math.PI * 2);
				ctx.fill();
		}
		ctx.restore();
	}
}
