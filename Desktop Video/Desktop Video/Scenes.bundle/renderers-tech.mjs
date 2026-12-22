// 科技与极简场景：fluid（WebGL 流体着色器，带 Canvas2D 回退）、chronos（极简时钟）、cybergrid（霓虹网格）

export function createFluidWebGL(canvas) {
    const gl = canvas.getContext('webgl', { alpha: false, antialias: false, preserveDrawingBuffer: true });
    if (!gl) return null;

    const vertSrc = `
        attribute vec2 aPos;
        varying vec2 vUv;
        void main() {
            vUv = aPos * 0.5 + 0.5;
            gl_Position = vec4(aPos, 0.0, 1.0);
        }
    `;
    const fragSrc = `
        precision mediump float;
        varying vec2 vUv;
        uniform float uTime;
        uniform float uHue;
        uniform vec2 uRes;

        float hash(vec2 p) {
            return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
        }
        float noise(vec2 p) {
            vec2 i = floor(p);
            vec2 f = fract(p);
            vec2 u = f * f * (3.0 - 2.0 * f);
            return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
                       mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
        }
        float fbm(vec2 p) {
            float v = 0.0;
            float a = 0.5;
            mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
            for (int i = 0; i < 5; i++) {
                v += a * noise(p);
                p = rot * p * 2.02;
                a *= 0.5;
            }
            return v;
        }
        vec3 hsl2rgb(float h, float s, float l) {
            vec3 rgb = clamp(abs(mod(h * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
            return l + s * (rgb - 0.5) * (1.0 - abs(2.0 * l - 1.0));
        }
        void main() {
            vec2 p = (vUv - 0.5) * vec2(uRes.x / max(uRes.y, 1.0), 1.0) * 2.3;
            float t = uTime * 0.28;
            vec2 q = vec2(fbm(p + vec2(0.0, t)), fbm(p + vec2(5.2, 1.3) - t * 0.7));
            vec2 r = vec2(fbm(p + 2.4 * q + vec2(1.7, 9.2) + t * 0.45),
                          fbm(p + 2.4 * q + vec2(8.3, 2.8) - t * 0.5));
            float f = fbm(p + 2.6 * r);
            float h = fract(uHue / 360.0 + f * 0.34 + length(q) * 0.14);
            float sat = 0.62 + 0.28 * f;
            float lit = 0.10 + 0.56 * smoothstep(0.18, 0.92, f);
            vec3 col = hsl2rgb(h, sat, lit);
            col += hsl2rgb(fract(h + 0.14), 0.9, 0.72) * pow(clamp(length(r) * 0.65, 0.0, 1.0), 3.2) * 0.24;
            gl_FragColor = vec4(col, 1.0);
        }
    `;

    const compile = (type, src) => {
        const shader = gl.createShader(type);
        gl.shaderSource(shader, src);
        gl.compileShader(shader);
        if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) return null;
        return shader;
    };
    const vs = compile(gl.VERTEX_SHADER, vertSrc);
    const fs = compile(gl.FRAGMENT_SHADER, fragSrc);
    if (!vs || !fs) return null;

    const prog = gl.createProgram();
    gl.attachShader(prog, vs);
    gl.attachShader(prog, fs);
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) return null;

    const buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);

    const aPos = gl.getAttribLocation(prog, 'aPos');
    gl.useProgram(prog);
    gl.enableVertexAttribArray(aPos);
    gl.vertexAttribPointer(aPos, 2, gl.FLOAT, false, 0, 0);

    const uTime = gl.getUniformLocation(prog, 'uTime');
    const uHue = gl.getUniformLocation(prog, 'uHue');
    const uRes = gl.getUniformLocation(prog, 'uRes');

    return {
        resize(width, height) {
            canvas.width = width;
            canvas.height = height;
            gl.viewport(0, 0, width, height);
        },
        draw(time, settings) {
            gl.uniform1f(uTime, time);
            gl.uniform1f(uHue, settings.hue);
            gl.uniform2f(uRes, canvas.width, canvas.height);
            gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
        }
    };
}

export function createFluidFallbackRenderer() {
    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        ctx.fillStyle = `hsl(${(hue + 20) % 360}, 52%, 10%)`;
        ctx.fillRect(0, 0, w, h);
        ctx.save();
        ctx.globalCompositeOperation = 'lighter';
        for (let i = 0; i < 6; i++) {
            const x = w * (0.5 + 0.34 * Math.sin(time * 0.42 + i * 1.1));
            const y = h * (0.5 + 0.28 * Math.cos(time * 0.33 + i * 1.5));
            const r = Math.max(w, h) * 0.44;
            const g = ctx.createRadialGradient(x, y, 0, x, y, r);
            g.addColorStop(0, `hsla(${(hue + i * 24) % 360}, 92%, 58%, 0.34)`);
            g.addColorStop(1, 'transparent');
            ctx.fillStyle = g;
            ctx.fillRect(x - r, y - r, r * 2, r * 2);
        }
        ctx.restore();
    };
}

export function createChronosRenderer() {
    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const now = new Date();
        const hours = String(now.getHours()).padStart(2, '0');
        const minutes = String(now.getMinutes()).padStart(2, '0');
        const seconds = now.getSeconds() + now.getMilliseconds() / 1000;

        // 柔和极简背景渐变
        const bg = ctx.createRadialGradient(w * 0.5, h * 0.46, 0, w * 0.5, h * 0.5, Math.max(w, h) * 0.72);
        bg.addColorStop(0, `hsl(${hue}, 42%, 18%)`);
        bg.addColorStop(0.55, `hsl(${(hue + 22) % 360}, 36%, 10%)`);
        bg.addColorStop(1, `hsl(${(hue + 40) % 360}, 38%, 5%)`);
        ctx.fillStyle = bg;
        ctx.fillRect(0, 0, w, h);

        const cx = w * 0.5;
        const cy = h * 0.5;
        const radius = Math.min(w, h) * 0.30;

        // 外圈细刻度轨道
        ctx.strokeStyle = `hsla(${hue}, 30%, 82%, 0.16)`;
        ctx.lineWidth = Math.max(1.5, radius * 0.015);
        ctx.beginPath();
        ctx.arc(cx, cy, radius, 0, Math.PI * 2);
        ctx.stroke();

        // 呼吸内圈
        const innerR = radius * (0.86 + 0.015 * Math.sin(time * 0.8));
        ctx.strokeStyle = `hsla(${(hue + 18) % 360}, 65%, 70%, 0.12)`;
        ctx.lineWidth = Math.max(1, radius * 0.008);
        ctx.beginPath();
        ctx.arc(cx, cy, innerR, 0, Math.PI * 2);
        ctx.stroke();

        // 秒针进度弧
        const startAngle = -Math.PI * 0.5;
        const endAngle = startAngle + (seconds / 60) * Math.PI * 2;
        ctx.strokeStyle = `hsla(${hue}, 88%, 74%, 0.90)`;
        ctx.lineWidth = Math.max(2.5, radius * 0.022);
        ctx.lineCap = 'round';
        ctx.beginPath();
        ctx.arc(cx, cy, radius, startAngle, endAngle);
        ctx.stroke();

        // 轨道光点
        const dotX = cx + Math.cos(endAngle) * radius;
        const dotY = cy + Math.sin(endAngle) * radius;
        ctx.fillStyle = '#ffffff';
        ctx.beginPath();
        ctx.arc(dotX, dotY, Math.max(3, radius * 0.028), 0, Math.PI * 2);
        ctx.fill();

        // 居中时间文字
        const fontSize = Math.round(radius * 0.56);
        ctx.fillStyle = 'rgba(248, 250, 255, 0.94)';
        ctx.font = `300 ${fontSize}px -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif`;
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText(`${hours}:${minutes}`, cx, cy - radius * 0.03);

        // 日期副标题
        const dateStr = now.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' });
        ctx.fillStyle = `hsla(${hue}, 40%, 84%, 0.62)`;
        ctx.font = `400 ${Math.round(radius * 0.12)}px -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif`;
        ctx.fillText(dateStr, cx, cy + radius * 0.34);
    };
}

export function createCyberGridRenderer() {
    const stars = Array.from({ length: 80 }, (_, i) => ({
        x: ((i * 73) % 100) / 100,
        y: ((i * 41) % 52) / 100,
        r: 0.5 + (i % 3) * 0.45
    }));

    return (ctx, w, h, time, settings) => {
        const hue = settings.hue;
        const horizon = h * 0.54;

        // 复古科幻天空
        const sky = ctx.createLinearGradient(0, 0, 0, horizon);
        sky.addColorStop(0, `hsl(${(hue + 24) % 360}, 62%, 7%)`);
        sky.addColorStop(0.65, `hsl(${(hue + 14) % 360}, 68%, 16%)`);
        sky.addColorStop(1, `hsl(${(hue + 340) % 360}, 82%, 34%)`);
        ctx.fillStyle = sky;
        ctx.fillRect(0, 0, w, horizon);

        ctx.fillStyle = 'rgba(255, 255, 255, 0.72)';
        for (const s of stars) {
            ctx.beginPath();
            ctx.arc(s.x * w, s.y * h, s.r, 0, Math.PI * 2);
            ctx.fill();
        }

        // 条纹落日
        const sunR = Math.min(w, h) * 0.22;
        const sunX = w * 0.5;
        const sunY = horizon - sunR * 0.18;
        ctx.save();
        ctx.beginPath();
        ctx.arc(sunX, sunY, sunR, 0, Math.PI * 2);
        ctx.clip();
        const sunGrad = ctx.createLinearGradient(sunX, sunY - sunR, sunX, sunY + sunR);
        sunGrad.addColorStop(0, `hsl(${(hue + 52) % 360}, 100%, 72%)`);
        sunGrad.addColorStop(0.55, `hsl(${(hue + 12) % 360}, 98%, 60%)`);
        sunGrad.addColorStop(1, `hsl(${(hue + 320) % 360}, 92%, 52%)`);
        ctx.fillStyle = sunGrad;
        ctx.fillRect(sunX - sunR, sunY - sunR, sunR * 2, sunR * 2);
        // 横条纹镂空
        ctx.fillStyle = `hsl(${(hue + 16) % 360}, 65%, 14%)`;
        for (let i = 0; i < 6; i++) {
            const sy = sunY + sunR * (0.08 + i * 0.15);
            const sh = sunR * (0.025 + i * 0.014);
            ctx.fillRect(sunX - sunR, sy, sunR * 2, sh);
        }
        ctx.restore();

        // 透视霓虹网格地面
        const ground = ctx.createLinearGradient(0, horizon, 0, h);
        ground.addColorStop(0, `hsl(${(hue + 20) % 360}, 58%, 12%)`);
        ground.addColorStop(1, `hsl(${(hue + 32) % 360}, 66%, 5%)`);
        ctx.fillStyle = ground;
        ctx.fillRect(0, horizon, w, h - horizon);

        ctx.strokeStyle = `hsla(${(hue + 165) % 360}, 96%, 62%, 0.72)`;
        ctx.lineWidth = Math.max(1, Math.min(w, h) * 0.0022);
        // 纵向透视线
        const vLines = 18;
        for (let i = -vLines; i <= vLines; i++) {
            const topX = w * 0.5 + i * (w * 0.025);
            const botX = w * 0.5 + i * (w * 0.18);
            ctx.beginPath();
            ctx.moveTo(topX, horizon);
            ctx.lineTo(botX, h);
            ctx.stroke();
        }
        // 横向滚动线
        const rows = 16;
        const offset = (time * 0.6) % 1;
        for (let i = 0; i < rows; i++) {
            const t = (i + offset) / rows;
            const y = horizon + Math.pow(t, 2.2) * (h - horizon);
            ctx.strokeStyle = `hsla(${(hue + 165) % 360}, 96%, 62%, ${(0.18 + t * 0.72).toFixed(2)})`;
            ctx.beginPath();
            ctx.moveTo(0, y);
            ctx.lineTo(w, y);
            ctx.stroke();
        }

        // 地平线辉光
        const lineGlow = ctx.createLinearGradient(0, horizon - 4, 0, horizon + 6);
        lineGlow.addColorStop(0, 'transparent');
        lineGlow.addColorStop(0.5, `hsla(${(hue + 335) % 360}, 100%, 72%, 0.85)`);
        lineGlow.addColorStop(1, 'transparent');
        ctx.fillStyle = lineGlow;
        ctx.fillRect(0, horizon - 4, w, 10);
    };
}
