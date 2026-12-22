// 像素风 Canvas2D 场景：pixelcity（像素夜城）、pixelcampfire（像素营火）

function seededRandom(seed) {
    let s = seed >>> 0;
    return () => {
        s = (s * 1664525 + 1013904223) >>> 0;
        return s / 4294967296;
    };
}

export function createPixelCityRenderer() {
    const rand = seededRandom(55109);
    const gridW = 160;
    const gridH = 90;
    const stars = Array.from({ length: 42 }, () => ({
        x: Math.floor(rand() * gridW),
        y: Math.floor(rand() * 44),
        p: rand() * Math.PI * 2
    }));
    const clouds = Array.from({ length: 5 }, () => ({
        x: rand() * gridW, y: 12 + Math.floor(rand() * 20), w: 18 + Math.floor(rand() * 18), v: 0.9 + rand() * 0.8
    }));
    const buildings = [];
    let cursor = 0;
    while (cursor < gridW) {
        const bw = 7 + Math.floor(rand() * 11);
        const bh = 18 + Math.floor(rand() * 34);
        const windows = [];
        for (let wy = 3; wy < bh - 3; wy += 3) {
            for (let wx = 2; wx < bw - 2; wx += 3) {
                if (rand() < 0.58) {
                    windows.push({ wx, wy, warm: rand() < 0.72, p: rand() * Math.PI * 2 });
                }
            }
        }
        buildings.push({ x: cursor, w: bw, h: bh, shade: 12 + Math.floor(rand() * 8), windows });
        cursor += bw + (rand() < 0.3 ? 1 : 0);
    }

    const cars = Array.from({ length: 6 }, () => ({
        x: rand() * gridW, speed: (rand() < 0.5 ? 1 : -1) * (6 + rand() * 7)
    }));

    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const px = w / gridW;
        const py = h / gridH;
        const rect = (gx, gy, gw, gh, color) => {
            ctx.fillStyle = color;
            ctx.fillRect(Math.floor(gx * px), Math.floor(gy * py), Math.ceil(gw * px), Math.ceil(gh * py));
        };

        // 阶梯式像素夜空
        const bands = 8;
        for (let i = 0; i < bands; i++) {
            const by = (gridH * i) / bands;
            const light = 7 + i * 2.6;
            rect(0, by, gridW, gridH / bands + 1, `hsl(${(hue + 20 - i * 4 + 360) % 360}, 44%, ${light}%)`);
        }

        // 像素满月
        rect(122, 12, 10, 10, '#fff7dc');
        rect(121, 14, 12, 6, '#fff7dc');
        rect(124, 11, 6, 12, '#fff7dc');

        // 闪烁像素星
        for (const s of stars) {
            if (Math.sin(time * 2.2 + s.p) > -0.25) {
                rect(s.x, s.y, 1, 1, 'rgba(255, 250, 235, 0.85)');
            }
        }

        // 缓慢飘过的像素云
        for (const c of clouds) {
            const cx = ((c.x + time * c.v) % (gridW + c.w)) - c.w;
            rect(cx, c.y, c.w, 3, `hsla(${(hue + 10) % 360}, 28%, 24%, 0.72)`);
            rect(cx + 3, c.y - 2, c.w - 6, 2, `hsla(${(hue + 10) % 360}, 28%, 26%, 0.72)`);
        }

        // 建筑与灯光
        for (const b of buildings) {
            const top = gridH - 8 - b.h;
            rect(b.x, top, b.w, b.h, `hsl(${(hue + 18) % 360}, 32%, ${b.shade}%)`);
            rect(b.x, top, 1, b.h, `hsl(${(hue + 18) % 360}, 34%, ${b.shade + 4}%)`);
            for (const win of b.windows) {
                const on = Math.sin(time * 0.45 + win.p) > -0.78;
                if (!on) continue;
                const color = win.warm
                    ? `hsl(${(hue + 215) % 360}, 92%, 74%)`
                    : `hsl(${hue}, 82%, 70%)`;
                rect(b.x + win.wx, top + win.wy, 2, 2, color);
            }
        }

        // 地面与行驶车灯
        rect(0, gridH - 8, gridW, 8, `hsl(${(hue + 20) % 360}, 30%, 7%)`);
        rect(0, gridH - 8, gridW, 1, `hsl(${hue}, 40%, 24%)`);
        for (const c of cars) {
            const cx = ((c.x + time * c.speed) % gridW + gridW) % gridW;
            const color = c.speed > 0 ? '#ffd88a' : '#ff6b7a';
            rect(cx, gridH - 5, 3, 1, color);
            rect(cx - (c.speed > 0 ? 3 : -3), gridH - 5, 3, 1, 'rgba(255,255,255,0.2)');
        }
    };
}

export function createPixelCampfireRenderer() {
    const rand = seededRandom(77315);
    const gridW = 160;
    const gridH = 90;
    const stars = Array.from({ length: 48 }, () => ({
        x: Math.floor(rand() * gridW), y: Math.floor(rand() * 48), p: rand() * Math.PI * 2
    }));
    const trees = Array.from({ length: 24 }, (_, i) => ({
        x: i * 7 + Math.floor((rand() - 0.5) * 3), h: 16 + Math.floor(rand() * 20)
    }));
    const embers = Array.from({ length: 26 }, () => ({
        ox: (rand() - 0.5) * 14, oy: rand(), speed: 0.25 + rand() * 0.45, sway: rand() * Math.PI * 2
    }));
    const fireflies = Array.from({ length: 14 }, () => ({
        x: rand() * gridW, y: 46 + rand() * 30, p: rand() * Math.PI * 2
    }));

    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const px = w / gridW;
        const py = h / gridH;
        const rect = (gx, gy, gw, gh, color) => {
            ctx.fillStyle = color;
            ctx.fillRect(Math.floor(gx * px), Math.floor(gy * py), Math.ceil(gw * px), Math.ceil(gh * py));
        };

        // 森林夜空
        for (let i = 0; i < 6; i++) {
            rect(0, (gridH * i) / 6, gridW, gridH / 6 + 1, `hsl(${(hue + 210) % 360}, 36%, ${6 + i * 2.2}%)`);
        }

        // 星星
        for (const s of stars) {
            if (Math.sin(time * 1.9 + s.p) > -0.3) {
                rect(s.x, s.y, 1, 1, 'rgba(240, 246, 255, 0.85)');
            }
        }

        // 像素松树剪影
        const horizon = gridH - 18;
        for (const t of trees) {
            if (Math.abs(t.x - gridW * 0.5) < 22) continue;
            const tiers = 3;
            for (let k = 0; k < tiers; k++) {
                const tw = 12 - k * 3;
                const ty = horizon - t.h * 0.45 - k * 7;
                rect(t.x - tw * 0.5, ty, tw, 8, `hsl(${(hue + 140) % 360}, 28%, ${8 + k * 2}%)`);
            }
        }

        // 地面与火光漫反射
        rect(0, horizon, gridW, 18, `hsl(${(hue + 150) % 360}, 24%, 7%)`);
        const cx = gridW * 0.5;
        const cy = gridH - 14;
        const flicker = 0.88 + 0.12 * Math.sin(time * 9.5) + 0.06 * Math.sin(time * 17.3);
        const glow = ctx.createRadialGradient(cx * px, cy * py, 0, cx * px, cy * py, 52 * px * flicker);
        glow.addColorStop(0, `hsla(${hue}, 95%, 56%, 0.42)`);
        glow.addColorStop(0.45, `hsla(${(hue + 350) % 360}, 85%, 44%, 0.14)`);
        glow.addColorStop(1, 'transparent');
        ctx.fillStyle = glow;
        ctx.fillRect(0, 0, w, h);

        // 木柴
        rect(cx - 10, cy + 1, 20, 3, '#4a2d1b');
        rect(cx - 8, cy - 1, 16, 2, '#623a22');

        // 跳动的像素火焰层
        const jump = Math.round(Math.sin(time * 12) * 1.4);
        rect(cx - 6, cy - 8, 12, 8, `hsl(${(hue + 345) % 360}, 95%, 48%)`);
        rect(cx - 5, cy - 13 - jump, 10, 8, `hsl(${hue}, 98%, 55%)`);
        rect(cx - 3, cy - 17 + jump, 6, 6, `hsl(${(hue + 18) % 360}, 100%, 66%)`);
        rect(cx - 2, cy - 9, 4, 6, '#fff4c2');

        // 上升火星
        for (const e of embers) {
            const prog = (e.oy + time * e.speed) % 1;
            const ex = cx + e.ox * (0.4 + prog * 0.9) + Math.sin(time * 4 + e.sway) * 2;
            const ey = cy - 8 - prog * 34;
            const alpha = Math.max(0, 1 - prog);
            rect(ex, ey, 1, 1, `hsla(${(hue + 22) % 360}, 100%, 72%, ${alpha.toFixed(2)})`);
        }

        // 萤火虫
        for (const f of fireflies) {
            const fx = f.x + Math.sin(time * 0.8 + f.p) * 4;
            const fy = f.y + Math.cos(time * 1.1 + f.p) * 2;
            const alpha = 0.25 + 0.75 * Math.max(0, Math.sin(time * 2.2 + f.p));
            rect(fx, fy, 1, 1, `rgba(218, 255, 165, ${alpha.toFixed(2)})`);
        }
    };
}
