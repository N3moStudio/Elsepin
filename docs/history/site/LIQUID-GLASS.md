# Liquid glass on the web

[Project history](../README.md) · Original website notes · [Website terms](../../../NEW-ADDITIONS-LICENSE.md)

`public/liquid-glass.js` paints an area’s backdrop and refracts that same image through up to 12 rounded HTML elements. Text, links, controls and their accessible names stay in the document. A road, contour line or patch of light that crosses the edge of a lens makes the bend easy to see.

## Plain HTML

Serve the script and artwork alongside the page. Use the same centered cover image in the stage’s CSS to provide the initial view before JavaScript starts. Set the stage’s dimensions and give the glass element its intended CSS radius.

```html
<style>
  .map-stage {
    min-height: 18rem;
    display: grid;
    place-items: center;
    border-radius: 1.5rem;
    background: #102333 url("./city-map.svg") center / cover;
  }
  .map-link {
    padding: .85rem 1.3rem;
    border-radius: 999px;
    background: #172735;
    color: white;
    font: 600 1rem/1.5 system-ui;
  }
  .map-link:focus-visible { outline: 3px solid white; outline-offset: 3px; }
</style>
<section id="map-stage" class="map-stage" aria-label="Elsepin map preview">
  <a data-glass class="map-link" href="./guide.html">Open the setup guide</a>
</section>
<script src="./liquid-glass.js"></script>
<script>
  const glass = ElsepinGlass.create('#map-stage', { background: './city-map.svg' });
</script>
```

For a soft moving glow, omit the options or set `background` to `'glow'`. Image URLs resolve against the page’s base URL. Same-origin images work directly. Cross-origin images need an `Access-Control-Allow-Origin` header for WebGL sampling. Give SVG artwork explicit intrinsic dimensions to preserve detail when it becomes a texture.

## Tuning the material

| Option | Default | Effect |
| --- | --- | --- |
| `background` | `'glow'` | An animated teal and dusk glow, or a URL for a centered cover image. |
| `rimWidth` | `38` | Width of the curved edge in CSS pixels, capped at the smaller half-dimension of the lens. |
| `bend` | `1.4` | Distance the edge bends the backdrop inward. |
| `dispersion` | `0.22` | Red and blue separation along the refracted edge. Zero gives a neutral lens. |
| `zoom` | `1.06` | Magnification at the center. One gives natural size. |
| `highlight` | `0.9` | Strength of the light-facing rim and its fainter opposite reflection. |

```js
glass.set({ bend: 1.7, dispersion: 0.12 });
glass.set({ background: 'glow' });
glass.refresh(); // Re-read the elements and any newly started Web Animations.
glass.destroy(); // Release the context, listeners, observers, layers and styling.
```

## React

Load `liquid-glass.js` before mounting the component, or import the file once as a browser-side side effect. The component can reuse the CSS above. `destroy()` releases the stage so it can mount again, including during React Strict Mode’s development checks.

```jsx
import { useEffect, useRef } from 'react';

export function MapStage() {
  const stage = useRef(null);
  useEffect(() => {
    const glass = window.ElsepinGlass.create(stage.current, {
      background: './city-map.svg',
    });
    return () => glass.destroy();
  }, []);

  return (
    <section ref={stage} className="map-stage" aria-label="Elsepin map preview">
      <a data-glass className="map-link" href="./guide.html">Open the setup guide</a>
    </section>
  );
}
```

## Layout and rendering

- Choose separate, axis-aligned glass elements. Their four CSS corner radii can have horizontal and vertical lengths or percentages. Keep layers between a lens and its area transparent. Include details that should refract in the backdrop artwork itself.
- The first 12 visible pieces within the area receive shader lenses in DOM order. Extra pieces keep frosted CSS surfaces. Keep content away from the thin highlighted rim and use light labels with visible keyboard focus.
- CSS transitions, animations, edits, image loads, scrolling and resizing wake a still image. After starting a transform through `element.animate()`, call `refresh()` to register the animation. The canvas uses at most 1.5 device pixels per CSS pixel. Rendering pauses outside the viewport and in hidden tabs.
- Reduced motion freezes the glow and directional light. Reduced transparency uses solid control surfaces. Forced colors uses the system palette. WebGL2 initialization failure, image upload failure and context loss use the CSS backdrop and frosted surfaces. A restored context resumes the GPU effect.

The DivveFlow demo and the supplied Liquid Glass Kit informed the edge profile and lighting. [DivveFlow dev components](https://divveflow.uk/dev)
