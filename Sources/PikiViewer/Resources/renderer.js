(() => {
  'use strict';

  const CROSSFADE_DURATION_MS = 95;
  const LOCAL_RIPPLE_DURATION_MS = 480;
  const REMOTE_RIPPLE_DURATION_MS = 760;

  const imageCache = new Map(); // cacheKey -> HTMLImageElement
  const simEntries = new Map(); // simId -> RenderEntry
  let tintScratchCanvas = null;

  function rgbaStr(c) {
    if (!c) return 'rgba(0,0,0,0)';
    const r = Math.round(Math.max(0, Math.min(1, c.r)) * 255);
    const g = Math.round(Math.max(0, Math.min(1, c.g)) * 255);
    const b = Math.round(Math.max(0, Math.min(1, c.b)) * 255);
    const a = Math.max(0, Math.min(1, c.a));
    return `rgba(${r},${g},${b},${a})`;
  }

  function roundedRectPath(ctx, x, y, w, h, r) {
    const cr = Math.min(Math.max(r || 0, 0), w / 2, h / 2);
    ctx.beginPath();
    if (cr <= 0.01) {
      ctx.rect(x, y, w, h);
    } else if (typeof ctx.roundRect === 'function') {
      ctx.roundRect(x, y, w, h, cr);
    } else {
      ctx.moveTo(x + cr, y);
      ctx.arcTo(x + w, y, x + w, y + h, cr);
      ctx.arcTo(x + w, y + h, x, y + h, cr);
      ctx.arcTo(x, y + h, x, y, cr);
      ctx.arcTo(x, y, x + w, y, cr);
      ctx.closePath();
    }
  }

  function cssFontWeight(weight) {
    const map = {
      ultraLight: 100,
      thin: 200,
      light: 300,
      regular: 400,
      medium: 500,
      semibold: 600,
      bold: 700,
      heavy: 800,
      black: 900,
    };
    return map[weight] || 400;
  }

  function wrapCanvasLines(ctx, text, maxWidth, lineLimit) {
    const paragraphs = String(text).split('\n');
    const lines = [];
    for (const para of paragraphs) {
      if (!maxWidth || maxWidth <= 0 || ctx.measureText(para).width <= maxWidth + 0.5) {
        lines.push(para);
        continue;
      }
      const words = para.split(/(\s+)/);
      let current = '';
      for (const token of words) {
        const cand = current ? current + token : token.trimStart();
        if (ctx.measureText(cand).width <= maxWidth + 0.5) {
          current = cand;
        } else {
          if (current) lines.push(current);
          current = token.trimStart();
        }
      }
      if (current) lines.push(current);
    }
    if (lineLimit && lineLimit > 0 && lines.length > lineLimit) {
      const sliced = lines.slice(0, lineLimit);
      let last = sliced[sliced.length - 1];
      if (maxWidth > 0) {
        while (last.length > 0 && ctx.measureText(last + '…').width > maxWidth) {
          last = last.slice(0, -1);
        }
        sliced[sliced.length - 1] = last.trimEnd() + '…';
      }
      return sliced;
    }
    return lines;
  }

  function createOffscreenCanvas(pxW, pxH) {
    const c = document.createElement('canvas');
    c.width = pxW;
    c.height = pxH;
    return c;
  }

  function drawTintedImage(ctx, img, dx, dy, dw, dh, tintColor) {
    const w = Math.max(1, Math.ceil(dw));
    const h = Math.max(1, Math.ceil(dh));
    if (!tintScratchCanvas) {
      tintScratchCanvas = document.createElement('canvas');
    }
    if (tintScratchCanvas.width < w || tintScratchCanvas.height < h) {
      tintScratchCanvas.width = Math.max(tintScratchCanvas.width, w);
      tintScratchCanvas.height = Math.max(tintScratchCanvas.height, h);
    }
    const sctx = tintScratchCanvas.getContext('2d');
    sctx.save();
    sctx.setTransform(1, 0, 0, 1, 0, 0);
    sctx.clearRect(0, 0, w, h);
    sctx.drawImage(img, 0, 0, dw, dh);
    sctx.globalCompositeOperation = 'source-in';
    sctx.fillStyle = rgbaStr(tintColor);
    sctx.fillRect(0, 0, dw, dh);
    sctx.restore();

    ctx.drawImage(tintScratchCanvas, 0, 0, dw, dh, dx, dy, dw, dh);
  }

  function paintDisplayListToContext(ctx, dl, dpr, onAsyncImageReady) {
    const ptW = dl.width || 402;
    const ptH = dl.height || 874;

    ctx.save();
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    // System background clear
    ctx.fillStyle = dl.colorScheme === 'dark' ? '#121214' : '#ffffff';
    ctx.fillRect(0, 0, ptW, ptH);

    const opacityStack = [1];

    for (const cmd of (dl.commands || [])) {
      if (cmd.fillRect) {
        const { rect, color, cornerRadius } = cmd.fillRect;
        ctx.fillStyle = rgbaStr(color);
        roundedRectPath(ctx, rect.x, rect.y, rect.width, rect.height, cornerRadius);
        ctx.fill();
      } else if (cmd.strokeRect) {
        const { rect, color, lineWidth, cornerRadius } = cmd.strokeRect;
        ctx.strokeStyle = rgbaStr(color);
        ctx.lineWidth = lineWidth;
        roundedRectPath(ctx, rect.x, rect.y, rect.width, rect.height, cornerRadius);
        ctx.stroke();
      } else if (cmd.linearGradient) {
        const { rect, colors, startPoint, endPoint, cornerRadius } = cmd.linearGradient;
        if (colors && colors.length > 0) {
          const x0 = rect.x + (startPoint?.x || 0) * rect.width;
          const y0 = rect.y + (startPoint?.y || 0) * rect.height;
          const x1 = rect.x + (endPoint?.x ?? 1) * rect.width;
          const y1 = rect.y + (endPoint?.y ?? 1) * rect.height;
          const grad = ctx.createLinearGradient(x0, y0, x1, y1);
          if (colors.length === 1) {
            grad.addColorStop(0, rgbaStr(colors[0]));
            grad.addColorStop(1, rgbaStr(colors[0]));
          } else {
            colors.forEach((c, idx) => grad.addColorStop(idx / (colors.length - 1), rgbaStr(c)));
          }
          ctx.fillStyle = grad;
          roundedRectPath(ctx, rect.x, rect.y, rect.width, rect.height, cornerRadius);
          ctx.fill();
        }
      } else if (cmd.shadow) {
        const { rect, color, radius, x, y, cornerRadius } = cmd.shadow;
        ctx.save();
        ctx.shadowColor = rgbaStr(color);
        ctx.shadowBlur = Math.max(0, radius * 1.4);
        ctx.shadowOffsetX = x || 0;
        ctx.shadowOffsetY = y || 0;
        ctx.fillStyle = rgbaStr(color);
        roundedRectPath(ctx, rect.x, rect.y, rect.width, rect.height, cornerRadius);
        ctx.fill();
        ctx.restore();
      } else if (cmd.text) {
        const { rect, text, fontFamily, fontSize, weight, italic, color, alignment, lineLimit } = cmd.text;
        const fam = fontFamily
          ? `"${fontFamily}", -apple-system, BlinkMacSystemFont, sans-serif`
          : `-apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", sans-serif`;
        ctx.font = `${italic ? 'italic ' : ''}${cssFontWeight(weight)} ${fontSize}px ${fam}`;
        ctx.fillStyle = rgbaStr(color);
        ctx.textBaseline = 'top';
        ctx.textAlign = alignment === 'center' ? 'center' : (alignment === 'trailing' ? 'right' : 'left');

        const lineHeight = fontSize * 1.24;
        // Single-line anti-wrap guard: keep single-line labels crisp on one line
        const isSingleLineBox = rect.height <= fontSize * 1.85 && !String(text).includes('\n');
        const lines = isSingleLineBox
          ? [String(text)]
          : wrapCanvasLines(ctx, text, rect.width * 1.05, lineLimit);
        const totalH = lines.length * lineHeight;
        const startY = rect.height > totalH + 1 ? rect.y + (rect.height - totalH) / 2 : rect.y;
        const anchorX = alignment === 'center'
          ? rect.x + rect.width / 2
          : (alignment === 'trailing' ? rect.x + rect.width : rect.x);

        lines.forEach((ln, idx) => {
          if (isSingleLineBox && ctx.measureText(ln).width > rect.width + 2) {
            ctx.fillText(ln, anchorX, startY + idx * lineHeight, Math.max(1, rect.width));
          } else {
            ctx.fillText(ln, anchorX, startY + idx * lineHeight);
          }
        });
      } else if (cmd.image) {
        const { rect, base64PNG, contentMode, tintColor } = cmd.image;
        if (base64PNG) {
          const key = base64PNG.slice(0, 64) + ':' + base64PNG.length;
          let img = imageCache.get(key);
          if (!img) {
            img = new Image();
            img.onload = () => {
              if (onAsyncImageReady) onAsyncImageReady();
            };
            img.src = 'data:image/png;base64,' + base64PNG;
            imageCache.set(key, img);
          }
          if (img.complete && img.naturalWidth > 0) {
            ctx.save();
            ctx.beginPath();
            ctx.rect(rect.x, rect.y, rect.width, rect.height);
            ctx.clip();
            const mode = (contentMode || 'aspectFit').toLowerCase();
            let dw = rect.width;
            let dh = rect.height;
            let dx = rect.x;
            let dy = rect.y;
            if (mode === 'fill' || mode === 'aspectfill') {
              const s = Math.max(rect.width / img.naturalWidth, rect.height / img.naturalHeight);
              dw = img.naturalWidth * s;
              dh = img.naturalHeight * s;
              dx = rect.x + (rect.width - dw) / 2;
              dy = rect.y + (rect.height - dh) / 2;
            } else if (mode !== 'stretch' && mode !== 'scaletofill') {
              const s = Math.min(rect.width / img.naturalWidth, rect.height / img.naturalHeight);
              dw = img.naturalWidth * s;
              dh = img.naturalHeight * s;
              dx = rect.x + (rect.width - dw) / 2;
              dy = rect.y + (rect.height - dh) / 2;
            }
            if (tintColor) {
              drawTintedImage(ctx, img, dx, dy, dw, dh, tintColor);
            } else {
              ctx.drawImage(img, dx, dy, dw, dh);
            }
            ctx.restore();
          }
        }
      } else if (cmd.pushClip) {
        const { rect, cornerRadius } = cmd.pushClip;
        ctx.save();
        roundedRectPath(ctx, rect.x, rect.y, rect.width, rect.height, cornerRadius);
        ctx.clip();
      } else if (cmd.popClip !== undefined) {
        ctx.restore();
      } else if (cmd.pushOpacity) {
        const val = typeof cmd.pushOpacity._0 === 'number' ? cmd.pushOpacity._0 : 1;
        const next = opacityStack[opacityStack.length - 1] * Math.max(0, Math.min(1, val));
        opacityStack.push(next);
        ctx.globalAlpha = next;
      } else if (cmd.popOpacity !== undefined) {
        if (opacityStack.length > 1) opacityStack.pop();
        ctx.globalAlpha = opacityStack[opacityStack.length - 1];
      }
    }

    ctx.restore();
  }

  function easeOutCubic(t) {
    return 1 - Math.pow(1 - t, 3);
  }

  function drawRipples(ctx, ripples, dpr, now) {
    ctx.save();
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    for (const ripple of ripples) {
      const elapsed = now - ripple.startTime;
      const rawT = Math.max(0, Math.min(1, elapsed / ripple.duration));
      const eased = easeOutCubic(rawT);
      const alpha = 1 - rawT;

      const rgb = ripple.isRemote ? '34, 197, 94' : '59, 130, 246';
      const baseRadius = ripple.isRemote ? 8 : 7;
      const maxRadius = ripple.isRemote ? 34 : 26;
      const radius = baseRadius + (maxRadius - baseRadius) * eased;

      // Soft translucent fill
      ctx.beginPath();
      ctx.arc(ripple.x, ripple.y, radius, 0, Math.PI * 2);
      ctx.fillStyle = `rgba(${rgb}, ${(0.22 * alpha).toFixed(3)})`;
      ctx.fill();

      // Primary crisp ring
      ctx.lineWidth = ripple.isRemote ? 2.2 : 2;
      ctx.strokeStyle = `rgba(${rgb}, ${(0.95 * alpha).toFixed(3)})`;
      ctx.stroke();

      // Secondary trailing ring for remote agent pulses
      if (ripple.isRemote && rawT > 0.14) {
        const t2 = Math.min(1, (rawT - 0.14) / 0.86);
        const r2 = 5 + 22 * easeOutCubic(t2);
        const a2 = (1 - t2) * 0.72;
        ctx.beginPath();
        ctx.arc(ripple.x, ripple.y, r2, 0, Math.PI * 2);
        ctx.lineWidth = 1.5;
        ctx.strokeStyle = `rgba(${rgb}, ${a2.toFixed(3)})`;
        ctx.stroke();
      }

      // Inner tap point dot
      const dotAlpha = Math.max(0, 1 - rawT * 1.45);
      if (dotAlpha > 0.01) {
        ctx.beginPath();
        ctx.arc(ripple.x, ripple.y, ripple.isRemote ? 4.2 : 3.5, 0, Math.PI * 2);
        ctx.fillStyle = `rgba(${rgb}, ${dotAlpha.toFixed(3)})`;
        ctx.fill();
      }
    }

    ctx.restore();
  }

  function getOrCreateEntry(simId) {
    let entry = simEntries.get(simId);
    if (!entry) {
      entry = {
        simId,
        canvas: null,
        displayList: null,
        dpr: 2,
        pxW: 0,
        pxH: 0,
        lastRevision: null,
        rasterKey: null,
        pendingRasterKey: null,
        hasRasterFrame: false,
        currBuffer: null,
        prevBuffer: null,
        crossfadeStart: 0,
        ripples: [],
        rafId: null,
      };
      simEntries.set(simId, entry);
    }
    return entry;
  }

  function compositeEntry(entry, now) {
    const canvas = entry.canvas;
    if (!canvas || !canvas.isConnected || !entry.currBuffer) return false;

    if (canvas.width !== entry.pxW || canvas.height !== entry.pxH) {
      canvas.width = entry.pxW;
      canvas.height = entry.pxH;
    }

    const ctx = canvas.getContext('2d');
    ctx.save();
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.clearRect(0, 0, entry.pxW, entry.pxH);

    let needsMoreFrames = false;

    // Subtle frame crossfade between revisions
    if (entry.prevBuffer && entry.crossfadeStart > 0) {
      const elapsed = now - entry.crossfadeStart;
      if (elapsed < CROSSFADE_DURATION_MS) {
        const t = easeOutCubic(Math.max(0, elapsed / CROSSFADE_DURATION_MS));
        ctx.globalAlpha = 1;
        ctx.drawImage(entry.prevBuffer, 0, 0);
        ctx.globalAlpha = t;
        ctx.drawImage(entry.currBuffer, 0, 0);
        ctx.globalAlpha = 1;
        needsMoreFrames = true;
      } else {
        entry.prevBuffer = null;
        entry.crossfadeStart = 0;
        ctx.drawImage(entry.currBuffer, 0, 0);
      }
    } else {
      ctx.drawImage(entry.currBuffer, 0, 0);
    }

    // Active tap ripples
    if (entry.ripples.length > 0) {
      entry.ripples = entry.ripples.filter(r => (now - r.startTime) < r.duration);
      if (entry.ripples.length > 0) {
        drawRipples(ctx, entry.ripples, entry.dpr, now);
        needsMoreFrames = true;
      }
    }

    ctx.restore();
    return needsMoreFrames;
  }

  function scheduleLoop(entry) {
    if (entry.rafId !== null) return;
    const step = (now) => {
      entry.rafId = null;
      const keepGoing = compositeEntry(entry, now);
      if (keepGoing) {
        entry.rafId = window.requestAnimationFrame(step);
      }
    };
    entry.rafId = window.requestAnimationFrame(step);
  }

  function render(simId, canvas, displayList) {
    if (!canvas || !displayList) return;
    const entry = getOrCreateEntry(simId);
    entry.canvas = canvas;
    entry.displayList = displayList;

    const dpr = Math.max(window.devicePixelRatio || 2, displayList.scale || 2);
    const ptW = displayList.width || 402;
    const ptH = displayList.height || 874;
    const pxW = Math.round(ptW * dpr);
    const pxH = Math.round(ptH * dpr);
    const dimensionsChanged = entry.pxW !== pxW || entry.pxH !== pxH;
    const rasterScale = Math.min(3, Math.max(2, Math.round(displayList.scale || 2)));
    const frameKey = `${displayList.revision}-${ptW}x${ptH}-${displayList.colorScheme || 'light'}-${rasterScale}`;

    entry.dpr = dpr;
    entry.pxW = pxW;
    entry.pxH = pxH;
    entry.lastRevision = displayList.revision;

    if (!entry.currBuffer || entry.currBuffer.width !== pxW || entry.currBuffer.height !== pxH) {
      entry.currBuffer = createOffscreenCanvas(pxW, pxH);
      entry.hasRasterFrame = false;
      entry.prevBuffer = null;
      entry.crossfadeStart = 0;
    }

    // Paint DisplayList immediately as an instant placeholder ONLY before the first PikiRaster frame arrives
    if (!entry.hasRasterFrame) {
      const bctx = entry.currBuffer.getContext('2d');
      paintDisplayListToContext(bctx, displayList, dpr, null);
      compositeEntry(entry, performance.now());
    }

    // Fetch authoritative PikiRaster Retina PNG frame (100% parity with `piki screenshot`: TrueType fonts + .xcassets SVGs)
    if (entry.rasterKey !== frameKey && entry.pendingRasterKey !== frameKey) {
      entry.pendingRasterKey = frameKey;
      const img = new Image();
      img.onload = () => {
        if (entry.pendingRasterKey !== frameKey) return;
        entry.pendingRasterKey = null;
        entry.rasterKey = frameKey;

        // Crossfade from previous PikiRaster frame if dimensions match
        if (!dimensionsChanged && entry.hasRasterFrame && entry.currBuffer &&
            entry.currBuffer.width === entry.pxW && entry.currBuffer.height === entry.pxH) {
          if (!entry.prevBuffer || entry.prevBuffer.width !== entry.pxW || entry.prevBuffer.height !== entry.pxH) {
            entry.prevBuffer = createOffscreenCanvas(entry.pxW, entry.pxH);
          }
          const pctx = entry.prevBuffer.getContext('2d');
          pctx.setTransform(1, 0, 0, 1, 0, 0);
          pctx.clearRect(0, 0, entry.pxW, entry.pxH);
          pctx.drawImage(entry.currBuffer, 0, 0);
          entry.crossfadeStart = performance.now();
        } else {
          entry.prevBuffer = null;
          entry.crossfadeStart = 0;
        }

        const bctx = entry.currBuffer.getContext('2d');
        bctx.setTransform(1, 0, 0, 1, 0, 0);
        bctx.clearRect(0, 0, entry.pxW, entry.pxH);
        bctx.drawImage(img, 0, 0, entry.pxW, entry.pxH);
        entry.hasRasterFrame = true;

        const keepGoing = compositeEntry(entry, performance.now());
        if (keepGoing) {
          scheduleLoop(entry);
        }
        window.dispatchEvent(new CustomEvent('piki:frame-updated', { detail: { simId, frameKey } }));
      };
      img.onerror = () => {
        if (entry.pendingRasterKey === frameKey) {
          entry.pendingRasterKey = null;
        }
        // Fallback to DisplayList canvas paint if raster frame endpoint failed
        if (entry.currBuffer) {
          paintDisplayListToContext(entry.currBuffer.getContext('2d'), displayList, entry.dpr, null);
          compositeEntry(entry, performance.now());
        }
      };
      img.src = `/api/sim/${encodeURIComponent(simId)}/screenshot.png?rev=${encodeURIComponent(frameKey)}&scale=${rasterScale}`;
    } else {
      const keepGoing = compositeEntry(entry, performance.now());
      if (keepGoing) {
        scheduleLoop(entry);
      }
    }
  }

  function getFrameCanvas(simId) {
    const entry = simEntries.get(simId);
    return entry && entry.currBuffer ? entry.currBuffer : null;
  }

  function triggerRipple(simId, ptX, ptY, isRemote = false) {
    const entry = getOrCreateEntry(simId);
    entry.ripples.push({
      x: ptX,
      y: ptY,
      startTime: performance.now(),
      duration: isRemote ? REMOTE_RIPPLE_DURATION_MS : LOCAL_RIPPLE_DURATION_MS,
      isRemote: Boolean(isRemote),
    });
    scheduleLoop(entry);
  }

  function clearSim(simId) {
    const entry = simEntries.get(simId);
    if (entry && entry.rafId !== null) {
      window.cancelAnimationFrame(entry.rafId);
    }
    simEntries.delete(simId);
  }

  window.PikiRenderer = {
    render,
    triggerRipple,
    clearSim,
    getFrameCanvas,
  };
})();
