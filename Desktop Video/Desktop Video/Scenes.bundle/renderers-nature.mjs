// 自然与治愈系 Canvas2D 场景：aurora（极光）、rain（雨夜玻璃）、clouds（云海）、ink（水墨）

function seededRandom(seed) {
    let s = seed >>> 0;
    return () => {
        s = (s * 1664525 + 1013904223) >>> 0;
        return s / 4294967296;
    };
}

export function createAuroraRenderer() {
    const rand = seededRandom(104729);
    const stars = Array.from({ length: 160 }, () => ({
        x: rand(), y: rand() * 0.62, r: 0.5 + rand() * 1.3, p: rand() * Math.PI * 2, s: 0.6 + rand() * 1.4
    }));
    const ridge1 = Array.from({ length: 24 }, (_, i) => i === 0 || i === 23 ? 0.72 : 0.66 + (rand() - 0.5) * 0.14);
    const ridge2 = Array.from({ length: 30 }, (_, i) => i === 0 || i === 29 ? 0.78 : 0.73 + (rand() - 0.5) * 0.09);

    function drawRidge(ctx, w, h, pts, color) {
        ctx.fillStyle = color;
        ctx.beginPath();
        ctx.moveTo(0, h);
        const step = w / (pts.length - 1);
        for (let i = 0; i < pts.length; i++) {
            ctx.lineTo(i * step, pts[i] * h);
        }
        ctx.lineTo(w, h);
        ctx.closePath();
        ctx.fill();
    }

    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const sky = ctx.createLinearGradient(0, 0, 0, h);
        sky.addColorStop(0, `hsl(${(hue + 52) % 360}, 52%, 6%)`);
        sky.addColorStop(0.55, `hsl(${(hue + 34) % 360}, 45%, 10%)`);
        sky.addColorStop(0.76, `hsl(${(hue + 14) % 360}, 42%, 14%)`);
        sky.addColorStop(1, `hsl(${(hue + 50) % 360}, 48%, 5%)`);
        ctx.fillStyle = sky;
        ctx.fillRect(0, 0, w, h);

        // 闪烁星点
        for (const s of stars) {
            const alpha = 0.25 + 0.65 * (0.5 + 0.5 * Math.sin(time * s.s + s.p));
            ctx.fillStyle = `rgba(235, 245, 255, ${alpha.toFixed(3)})`;
            ctx.beginPath();
            ctx.arc(s.x * w, s.y * h, s.r, 0, Math.PI * 2);
            ctx.fill();
        }

        // 多层极光光幕
        ctx.save();
        ctx.globalCompositeOperation = 'screen';
        const layers = 3;
        for (let l = 0; l < layers; l++) {
            const baseHue = (hue + l * 28 - 20 + 360) % 360;
            const columns = 72;
            const bandY = h * (0.28 + l * 0.08);
            for (let i = 0; i <= columns; i++) {
                const u = i / columns;
                const x = u * w;
                const wave = Math.sin(u * 5.2 + time * (0.55 + l * 0.12) + l * 1.9) * 0.5
                    + Math.sin(u * 11.4 - time * 0.35 + l) * 0.3;
                const top = bandY - h * (0.16 + 0.09 * Math.sin(u * 3.1 + time * 0.22 + l));
                const bottom = bandY + h * (0.11 + 0.08 * wave);
                const colW = w / columns + 2;
                const shimmer = 0.45 + 0.55 * Math.sin(u * 19 + time * 1.1 + l * 2.3);
                const alpha = (0.04 + 0.09 * shimmer) * (1 - Math.abs(u - 0.5) * 0.9);
                const grad = ctx.createLinearGradient(x, top, x, bottom);
                grad.addColorStop(0, `hsla(${baseHue}, 92%, 62%, 0)`);
                grad.addColorStop(0.5, `hsla(${baseHue}, 92%, 60%, ${alpha.toFixed(3)})`);
                grad.addColorStop(0.84, `hsla(${(baseHue + 35) % 360}, 90%, 56%, ${(alpha * 1.15).toFixed(3)})`);
                grad.addColorStop(1, `hsla(${(baseHue + 60) % 360}, 85%, 45%, 0)`);
                ctx.fillStyle = grad;
                ctx.fillRect(x - colW * 0.5, top, colW, bottom - top);
            }
        }
        ctx.restore();

        // 远近山脊剪影
        drawRidge(ctx, w, h, ridge1, `hsl(${(hue + 48) % 360}, 36%, 9%)`);
        drawRidge(ctx, w, h, ridge2, `hsl(${(hue + 52) % 360}, 42%, 5%)`);

        // 湖面倒影
        const waterTop = h * 0.80;
        const water = ctx.createLinearGradient(0, waterTop, 0, h);
        water.addColorStop(0, `hsla(${hue}, 60%, 16%, 0.92)`);
        water.addColorStop(1, `hsla(${(hue + 48) % 360}, 50%, 4%, 0.98)`);
        ctx.fillStyle = water;
        ctx.fillRect(0, waterTop, w, h - waterTop);

        ctx.save();
        ctx.globalCompositeOperation = 'screen';
        for (let i = 0; i < 20; i++) {
            const ry = waterTop + (h - waterTop) * (i / 20);
            const rx = w * (0.5 + 0.25 * Math.sin(time * 0.4 + i * 0.7));
            const rw = w * (0.12 + 0.16 * (0.5 + 0.5 * Math.sin(time * 0.7 + i)));
            ctx.fillStyle = `hsla(${(hue + i * 2) % 360}, 85%, 58%, ${(0.06 * (1 - i / 22)).toFixed(3)})`;
            ctx.fillRect(rx - rw * 0.5, ry, rw, 2);
        }
        ctx.restore();
    };
}

export function createRainRenderer() {
    const rand = seededRandom(33921);
    const bokeh = Array.from({ length: 24 }, () => ({
        x: rand(), y: 0.28 + rand() * 0.65, r: 0.04 + rand() * 0.1,
        hueOffset: (rand() - 0.5) * 90, alpha: 0.09 + rand() * 0.14, phase: rand() * Math.PI * 2
    }));
    const drops = Array.from({ length: 90 }, () => ({
        x: rand(), y: rand(), r: 1.4 + rand() * 2.8, speed: 0.05 + rand() * 0.18,
        streak: 14 + rand() * 34, sliding: rand() < 0.28
    }));
    const staticBeads = Array.from({ length: 140 }, () => ({
        x: rand(), y: rand(), r: 0.8 + rand() * 2.0
    }));

    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const bg = ctx.createLinearGradient(0, 0, 0, h);
        bg.addColorStop(0, `hsl(${(hue + 20) % 360}, 34%, 7%)`);
        bg.addColorStop(0.6, `hsl(${(hue + 8) % 360}, 28%, 11%)`);
        bg.addColorStop(1, `hsl(${(hue + 350) % 360}, 30%, 6%)`);
        ctx.fillStyle = bg;
        ctx.fillRect(0, 0, w, h);

        // 虚化城市霓虹散景
        ctx.save();
        ctx.globalCompositeOperation = 'screen';
        for (const b of bokeh) {
            const pulse = 0.85 + 0.15 * Math.sin(time * 0.6 + b.phase);
            const r = Math.max(w, h) * b.r;
            const x = b.x * w;
            const y = b.y * h;
            const bh = (hue + b.hueOffset + 360) % 360;
            const g = ctx.createRadialGradient(x, y, 0, x, y, r);
            g.addColorStop(0, `hsla(${bh}, 88%, 62%, ${(b.alpha * pulse).toFixed(3)})`);
            g.addColorStop(0.55, `hsla(${bh}, 80%, 50%, ${(b.alpha * 0.35 * pulse).toFixed(3)})`);
            g.addColorStop(1, 'transparent');
            ctx.fillStyle = g;
            ctx.fillRect(x - r, y - r, r * 2, r * 2);
        }
        ctx.restore();

        // 玻璃雾气微层
        ctx.fillStyle = `hsla(${hue}, 18%, 22%, 0.12)`;
        ctx.fillRect(0, 0, w, h);

        // 静止小水珠
        for (const p of staticBeads) {
            const px = p.x * w, py = p.y * h;
            ctx.fillStyle = 'rgba(220, 235, 255, 0.22)';
            ctx.beginPath();
            ctx.arc(px, py, p.r, 0, Math.PI * 2);
            ctx.fill();
            ctx.fillStyle = 'rgba(255, 255, 255, 0.42)';
            ctx.beginPath();
            ctx.arc(px - p.r * 0.3, py - p.r * 0.3, p.r * 0.32, 0, Math.PI * 2);
            ctx.fill();
        }

        // 下落雨丝与滑落水滴
        for (const d of drops) {
            const y = ((d.y + time * d.speed) % 1.15 - 0.08) * h;
            const wobble = d.sliding ? Math.sin(y * 0.05 + d.x * 20) * 3.5 : 0;
            const x = d.x * w + wobble;
            if (d.sliding) {
                const trail = ctx.createLinearGradient(x, y - d.streak * 1.6, x, y);
                trail.addColorStop(0, 'rgba(200, 225, 255, 0)');
                trail.addColorStop(1, 'rgba(215, 235, 255, 0.32)');
                ctx.strokeStyle = trail;
                ctx.lineWidth = Math.max(1, d.r * 0.65);
                ctx.beginPath();
                ctx.moveTo(x - wobble * 0.3, y - d.streak * 1.6);
                ctx.lineTo(x, y);
                ctx.stroke();

                ctx.fillStyle = 'rgba(210, 232, 255, 0.48)';
                ctx.beginPath();
                ctx.ellipse(x, y, d.r * 0.9, d.r * 1.25, 0, 0, Math.PI * 2);
                ctx.fill();
                ctx.fillStyle = 'rgba(255, 255, 255, 0.72)';
                ctx.beginPath();
                ctx.arc(x - d.r * 0.28, y - d.r * 0.35, d.r * 0.32, 0, Math.PI * 2);
                ctx.fill();
            } else {
                ctx.strokeStyle = 'rgba(210, 230, 255, 0.18)';
                ctx.lineWidth = 1;
                ctx.beginPath();
                ctx.moveTo(x - 2, y - d.streak);
                ctx.lineTo(x, y);
                ctx.stroke();
            }
        }
    };
}

export function createCloudsRenderer() {
    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const sky = ctx.createLinearGradient(0, 0, 0, h);
        sky.addColorStop(0, `hsl(${(hue + 22) % 360}, 58%, 14%)`);
        sky.addColorStop(0.42, `hsl(${(hue + 6) % 360}, 62%, 34%)`);
        sky.addColorStop(0.68, `hsl(${(hue + 345) % 360}, 78%, 62%)`);
        sky.addColorStop(1, `hsl(${(hue + 335) % 360}, 56%, 24%)`);
        ctx.fillStyle = sky;
        ctx.fillRect(0, 0, w, h);

        // 柔和地平线日光
        const sunX = w * 0.56;
        const sunY = h * 0.48;
        const sunR = Math.max(w, h) * 0.32;
        const sun = ctx.createRadialGradient(sunX, sunY, 0, sunX, sunY, sunR);
        sun.addColorStop(0, `hsla(${(hue + 35) % 360}, 100%, 92%, 0.75)`);
        sun.addColorStop(0.32, `hsla(${(hue + 18) % 360}, 95%, 74%, 0.32)`);
        sun.addColorStop(1, 'transparent');
        ctx.fillStyle = sun;
        ctx.fillRect(0, 0, w, h);

        // 多层流动云海
        const layers = 6;
        for (let l = 0; l < layers; l++) {
            const t = l / (layers - 1);
            const baseY = h * (0.48 + t * 0.44);
            const speed = (0.14 + t * 0.24) * (l % 2 === 0 ? 1 : -0.7);
            const light = 76 - t * 38;
            const sat = 30 + t * 18;
            const amp = h * (0.045 + t * 0.03);
            ctx.beginPath();
            ctx.moveTo(0, h);
            const steps = 40;
            for (let i = 0; i <= steps; i++) {
                const u = i / steps;
                const x = u * w;
                const y = baseY
                    + Math.sin(u * 6.0 + time * speed + l * 1.4) * amp
                    + Math.sin(u * 13.0 - time * speed * 0.6 + l * 2.7) * (amp * 0.45);
                ctx.lineTo(x, y);
            }
            ctx.lineTo(w, h);
            ctx.closePath();
            const g = ctx.createLinearGradient(0, baseY - amp, 0, h);
            g.addColorStop(0, `hsla(${(hue + 350 + l * 6) % 360}, ${sat}%, ${Math.min(92, light + 14)}%, 0.88)`);
            g.addColorStop(0.45, `hsla(${(hue + l * 8) % 360}, ${sat}%, ${light}%, 0.94)`);
            g.addColorStop(1, `hsla(${(hue + 14) % 360}, ${sat + 10}%, ${Math.max(12, light - 18)}%, 0.98)`);
            ctx.fillStyle = g;
            ctx.fill();
        }
    };
}

export function createInkRenderer() {
    const rand = seededRandom(88412);
    const blooms = Array.from({ length: 10 }, () => ({
        x: 0.12 + rand() * 0.76,
        y: 0.16 + rand() * 0.68,
        size: 0.16 + rand() * 0.24,
        phase: rand() * Math.PI * 2,
        speed: 0.18 + rand() * 0.22,
        hueShift: (rand() - 0.5) * 40
    }));
    const motes = Array.from({ length: 48 }, () => ({
        x: rand(), y: rand(), r: 0.8 + rand() * 2.4, p: rand() * Math.PI * 2, v: 0.02 + rand() * 0.05
    }));

    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        // 宣纸暖色底纹
        const paper = ctx.createRadialGradient(w * 0.5, h * 0.5, 0, w * 0.5, h * 0.5, Math.max(w, h) * 0.72);
        paper.addColorStop(0, '#f4efe4');
        paper.addColorStop(1, '#dfd6c5');
        ctx.fillStyle = paper;
        ctx.fillRect(0, 0, w, h);

        // 缓慢扩散的水墨晕染
        ctx.save();
        ctx.globalCompositeOperation = 'multiply';
        for (const b of blooms) {
            const breathe = 0.82 + 0.22 * Math.sin(time * b.speed + b.phase);
            const driftX = Math.sin(time * 0.15 + b.phase) * w * 0.04;
            const driftY = Math.cos(time * 0.12 + b.phase * 1.3) * h * 0.035;
            const x = b.x * w + driftX;
            const y = b.y * h + driftY;
            const r = Math.min(w, h) * b.size * breathe;
            const bh = (hue + b.hueShift + 360) % 360;
            const g = ctx.createRadialGradient(x, y, 0, x, y, r);
            g.addColorStop(0, `hsla(${bh}, 26%, 16%, 0.42)`);
            g.addColorStop(0.55, `hsla(${bh}, 22%, 28%, 0.20)`);
            g.addColorStop(0.84, `hsla(${bh}, 18%, 42%, 0.08)`);
            g.addColorStop(1, 'transparent');
            ctx.fillStyle = g;
            ctx.beginPath();
            ctx.arc(x, y, r, 0, Math.PI * 2);
            ctx.fill();
        }
        ctx.restore();

        // 细微墨尘飘动
        ctx.fillStyle = `hsla(${hue}, 24%, 18%, 0.26)`;
        for (const m of motes) {
            const mx = ((m.x + time * m.v * 0.25) % 1) * w;
            const my = ((m.y + Math.sin(time * 0.35 + m.p) * 0.025 + 1) % 1) * h;
            ctx.beginPath();
            ctx.arc(mx, my, m.r, 0, Math.PI * 2);
            ctx.fill();
        }
    };
}
