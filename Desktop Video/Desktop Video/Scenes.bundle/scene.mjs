// 统一帧时钟驱动全部 12 款内置动态场景（包括 Vanta WAVES 与 WebGL 流体着色器）。
import { createAuroraRenderer, createRainRenderer, createCloudsRenderer, createInkRenderer } from './renderers-nature.mjs';
import { createPixelCityRenderer, createPixelCampfireRenderer } from './renderers-pixel.mjs';
import { createFluidWebGL, createFluidFallbackRenderer, createChronosRenderer, createCyberGridRenderer } from './renderers-tech.mjs';

const settings = {};
let paused = false, request, last, next = 0, time = 0;
const stage = document.querySelector('main');
const kind = location.hostname;
let waves, fluidGL, ctx, canvas, customDraw;
const dots = Array.from({ length: 480 }, () => [Math.random(), Math.random(), Math.random()]);

function resize() {
    const ratio = Math.min(devicePixelRatio || 1, (settings.density || 100) / 100);
    const width = Math.max(1, Math.round(innerWidth * ratio));
    const height = Math.max(1, Math.round(innerHeight * ratio));
    if (waves) {
        waves.options.scale = waves.options.scaleMobile = (devicePixelRatio || 1) / ratio;
        waves.resize();
        if (waves.renderer?.domElement) {
            waves.renderer.domElement.width = width;
            waves.renderer.domElement.height = height;
            waves.renderer.setSize(innerWidth, innerHeight, false);
            waves.renderer.setPixelRatio(ratio);
        }
    } else if (fluidGL) {
        fluidGL.resize(width, height);
    } else if (ctx && canvas) {
        canvas.width = width;
        canvas.height = height;
        ctx.setTransform(width / Math.max(1, innerWidth), 0, 0, height / Math.max(1, innerHeight), 0, 0);
    }
}

function drawSilkOrStars() {
    const hue = settings.hue;
    const w = innerWidth, h = innerHeight;
    ctx.fillStyle = '#05091d';
    ctx.fillRect(0, 0, w, h);
    ctx.globalCompositeOperation = 'lighter';
    const stars = kind === 'stars';
    const radius = Math.max(w, h) * (stars ? 0.46 : 0.65);
    for (let i = 0; i < 4; i++) {
        const x = w * (0.5 + 0.38 * Math.sin(time * 0.23 + i * 1.7));
        const y = h * (0.5 + 0.32 * Math.cos(time * 0.37 + i * 2));
        const gradient = ctx.createRadialGradient(x, y, 0, x, y, radius);
        gradient.addColorStop(0, `hsla(${hue + i * 34 - 35},95%,55%,${stars ? 0.14 : 0.59})`);
        gradient.addColorStop(1, 'transparent');
        ctx.fillStyle = gradient;
        ctx.fillRect(x - radius, y - radius, radius * 2, radius * 2);
    }
    if (stars) {
        ctx.fillStyle = 'white';
        for (const [x, y, depth] of dots) {
            ctx.globalAlpha = 0.5 + 0.4 * Math.sin(time + x * 230);
            ctx.beginPath();
            ctx.arc(x * w, ((y + 1 - (time * 0.009 * depth) % 1) % 1) * h, 0.35 + depth, 0, 2 * Math.PI);
            ctx.fill();
        }
        ctx.globalAlpha = 1;
    }
    ctx.globalCompositeOperation = 'source-over';
}

function draw() {
    if (waves) {
        waves.t = time * 60;
        waves.plane.material.color.setHSL(settings.hue / 360, 0.74, 0.28);
        waves.onUpdate();
        waves.renderer.render(waves.scene, waves.camera);
        return;
    }
    if (fluidGL) {
        fluidGL.draw(time, settings);
        return;
    }
    if (customDraw && ctx) {
        customDraw(ctx, innerWidth, innerHeight, time, settings);
        return;
    }
    if (ctx) {
        drawSilkOrStars();
    }
}

function tick(now) {
    if (paused) return;
    if (now >= next - 0.5) {
        time += Math.min(100, now - (last ?? now)) * settings.speed / 35000;
        last = now;
        const period = 1000 / Math.max(1, settings.fps);
        next = now - next >= period ? now + period : next + period;
        draw();
        window.sceneFrames++;
    }
    request = requestAnimationFrame(tick);
}

window.sceneFrames = 0;
window.livelyPropertyListener = (name, value) => {
    if (settings[name] === value) return;
    settings[name] = value;
    if (name === 'density') resize();
};
window.setScenePaused = value => {
    paused = value;
    cancelAnimationFrame(request);
    last = undefined;
    next = 0;
    if (!paused) request = requestAnimationFrame(tick);
};

try {
    const schema = await (await fetch('./LivelyProperties.json')).json();
    for (const [key, property] of Object.entries(schema)) settings[key] = property.value;
    Object.assign(settings, window.sceneValues);

    if (kind === 'waves') {
        await import('./three.js');
        await import('./waves.js');
        waves = VANTA.WAVES({
            el: stage, mouseControls: false, touchControls: false, gyroControls: false,
            scale: devicePixelRatio, scaleMobile: devicePixelRatio, waveHeight: 18
        });
        cancelAnimationFrame(waves.req);
    } else if (kind === 'fluid') {
        canvas = stage.appendChild(document.createElement('canvas'));
        fluidGL = createFluidWebGL(canvas);
        if (!fluidGL) {
            ctx = canvas.getContext('2d');
            customDraw = createFluidFallbackRenderer();
        }
    } else {
        canvas = stage.appendChild(document.createElement('canvas'));
        ctx = canvas.getContext('2d');
        switch (kind) {
            case 'aurora':        customDraw = createAuroraRenderer(); break;
            case 'rain':          customDraw = createRainRenderer(); break;
            case 'clouds':        customDraw = createCloudsRenderer(); break;
            case 'ink':           customDraw = createInkRenderer(); break;
            case 'pixelcity':     customDraw = createPixelCityRenderer(); break;
            case 'pixelcampfire': customDraw = createPixelCampfireRenderer(); break;
            case 'chronos':       customDraw = createChronosRenderer(); break;
            case 'cybergrid':     customDraw = createCyberGridRenderer(); break;
            default:              customDraw = null; break; // silk, stars
        }
    }

    addEventListener('resize', resize);
    resize();
    draw();
    window.sceneFrames++;
    window.setScenePaused(!!window.scenePaused);
} catch (error) {
    stage.textContent = String(error);
    console.error(error);
}
