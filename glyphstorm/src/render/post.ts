/** Post-traitement maison : rendu HDR, bloom à deux échelles, étalonnage, vignette. */
import * as THREE from "three";

const QUAD_VERT = /* glsl */ `varying vec2 vUv; void main() { vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }`;

export class Post {
  private main: THREE.WebGLRenderTarget;
  private readonly bright: THREE.WebGLRenderTarget[] = [];
  private readonly temp: THREE.WebGLRenderTarget[] = [];
  private readonly scene = new THREE.Scene();
  private readonly cam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
  private readonly quad: THREE.Mesh;
  private readonly down: THREE.ShaderMaterial;
  private readonly blur: THREE.ShaderMaterial;
  readonly composite: THREE.ShaderMaterial;
  bloom = true;

  constructor(private readonly renderer: THREE.WebGLRenderer, samples: number) {
    const opt = { type: THREE.HalfFloatType, depthBuffer: false, minFilter: THREE.LinearFilter, magFilter: THREE.LinearFilter };
    this.main = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType, samples });
    for (let i = 0; i < 2; i++) {
      this.bright.push(new THREE.WebGLRenderTarget(4, 4, opt));
      this.temp.push(new THREE.WebGLRenderTarget(4, 4, opt));
    }
    const mat = (fragmentShader: string, uniforms: Record<string, THREE.IUniform>): THREE.ShaderMaterial =>
      new THREE.ShaderMaterial({ vertexShader: QUAD_VERT, fragmentShader, uniforms, depthTest: false, depthWrite: false });
    this.down = mat(
      /* glsl */ `varying vec2 vUv; uniform sampler2D tSrc; uniform vec2 uPx; uniform float uCut;
      void main() {
        vec3 c = vec3(0.0);
        for (int i = 0; i < 4; i++) {
          vec2 o = vec2(i < 2 ? -1.0 : 1.0, mod(float(i), 2.0) < 0.5 ? -1.0 : 1.0);
          vec3 s = min(texture2D(tSrc, vUv + o * uPx).rgb, vec3(7.0));
          float l = max(s.r, max(s.g, s.b));
          c += s * smoothstep(uCut, uCut + 0.8, l + (1.0 - step(0.001, uCut)) * 9.0);
        }
        gl_FragColor = vec4(c * 0.25, 1.0);
      }`,
      { tSrc: { value: null }, uPx: { value: new THREE.Vector2() }, uCut: { value: 0.75 } },
    );
    this.blur = mat(
      /* glsl */ `varying vec2 vUv; uniform sampler2D tSrc; uniform vec2 uDir;
      void main() {
        vec3 c = texture2D(tSrc, vUv).rgb * 0.227;
        c += (texture2D(tSrc, vUv + uDir * 1.385).rgb + texture2D(tSrc, vUv - uDir * 1.385).rgb) * 0.316;
        c += (texture2D(tSrc, vUv + uDir * 3.231).rgb + texture2D(tSrc, vUv - uDir * 3.231).rgb) * 0.0703;
        gl_FragColor = vec4(c, 1.0);
      }`,
      { tSrc: { value: null }, uDir: { value: new THREE.Vector2() } },
    );
    this.composite = mat(
      /* glsl */ `varying vec2 vUv; uniform sampler2D tMain, tA, tB;
      uniform float uBloom, uFocusFx, uHurt, uFlash, uGray, uShock; uniform vec3 uFlashCol;
      vec3 aces(vec3 x) { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }
      void main() {
        vec2 d = vUv - 0.5;
        float r2 = dot(d, d);
        vec3 c;
        float ca = uShock * 0.012 * r2 * 4.0;
        if (ca > 0.0001) c = vec3(texture2D(tMain, vUv - d * ca).r, texture2D(tMain, vUv).g, texture2D(tMain, vUv + d * ca).b);
        else c = texture2D(tMain, vUv).rgb;
        c += (texture2D(tA, vUv).rgb * 0.3 + texture2D(tB, vUv).rgb * 0.26) * uBloom;
        c = aces(c * 0.92);
        float g = dot(c, vec3(0.3, 0.55, 0.15));
        // Concentration : le monde perd ses couleurs et s'assombrit, le tracé reste vif (il est dessiné après).
        c = mix(c, vec3(g) * vec3(0.62, 0.66, 1.0), uFocusFx * 0.5 + uGray * 0.8);
        c *= 1.0 - uFocusFx * 0.22;
        c = pow(c, vec3(1.0 / 2.2));
        c = mix(c, c * c * (3.0 - 2.0 * c), 0.28);
        float vig = smoothstep(0.16, 0.62, r2);
        c *= 1.0 - vig * (0.5 + uFocusFx * 0.3);
        c = mix(c, vec3(0.75, 0.05, 0.12), uHurt * smoothstep(0.07, 0.5, r2) * 0.75);
        c = mix(c, uFlashCol, uFlash);
        // Tramage léger contre les bandes de dégradé.
        c += (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
        gl_FragColor = vec4(c, 1.0);
      }`,
      {
        tMain: { value: null }, tA: { value: null }, tB: { value: null }, uBloom: { value: 1 }, uFocusFx: { value: 0 },
        uHurt: { value: 0 }, uFlash: { value: 0 }, uGray: { value: 0 }, uShock: { value: 0 }, uFlashCol: { value: new THREE.Color(1, 1, 1) },
      },
    );
    this.quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.composite);
    this.quad.frustumCulled = false;
    this.scene.add(this.quad);
  }

  setSamples(samples: number): void {
    if (this.main.samples === samples) return;
    const { width, height } = this.main;
    this.main.dispose();
    this.main = new THREE.WebGLRenderTarget(width, height, { type: THREE.HalfFloatType, samples });
  }

  setSize(w: number, h: number): void {
    this.main.setSize(w, h);
    this.bright.forEach((t, i) => {
      const k = i === 0 ? 4 : 10;
      const tw = Math.max(2, Math.round(w / k));
      const th = Math.max(2, Math.round(h / k));
      t.setSize(tw, th);
      this.temp[i]!.setSize(tw, th);
    });
  }

  private pass(mat: THREE.ShaderMaterial, target: THREE.WebGLRenderTarget | null): void {
    this.quad.material = mat;
    this.renderer.setRenderTarget(target);
    this.renderer.render(this.scene, this.cam);
  }

  /** Compile d'avance tous les shaders de la scène, même ceux des objets encore cachés, pour éviter un à-coup en pleine partie. */
  warm(scene: THREE.Scene, camera: THREE.Camera): void {
    this.renderer.setRenderTarget(this.main);
    this.renderer.compile(scene, camera);
    this.renderer.setRenderTarget(null);
  }

  render(scene: THREE.Scene, camera: THREE.Camera, overlay: THREE.Scene | null, overlayCam: THREE.Camera | null): void {
    const r = this.renderer;
    r.autoClear = true;
    r.setRenderTarget(this.main);
    r.render(scene, camera);
    const u = this.composite.uniforms;
    if (this.bloom) {
      let src: THREE.Texture = this.main.texture;
      let sw = this.main.width;
      let sh = this.main.height;
      this.bright.forEach((t, i) => {
        this.down.uniforms.tSrc!.value = src;
        this.down.uniforms.uPx!.value.set(1 / sw, 1 / sh);
        this.down.uniforms.uCut!.value = i === 0 ? 1.05 : 0;
        this.pass(this.down, t);
        for (let k = 0; k < 2; k++) {
          const s = 1 + k * 1.3;
          this.blur.uniforms.tSrc!.value = t.texture;
          this.blur.uniforms.uDir!.value.set(s / t.width, 0);
          this.pass(this.blur, this.temp[i]!);
          this.blur.uniforms.tSrc!.value = this.temp[i]!.texture;
          this.blur.uniforms.uDir!.value.set(0, s / t.height);
          this.pass(this.blur, t);
        }
        src = t.texture;
        sw = t.width;
        sh = t.height;
      });
    }
    u.tMain!.value = this.main.texture;
    u.tA!.value = this.bright[0]!.texture;
    u.tB!.value = this.bright[1]!.texture;
    u.uBloom!.value = this.bloom ? 1 : 0;
    this.pass(this.composite, null);
    if (overlay && overlayCam) {
      r.autoClear = false;
      r.render(overlay, overlayCam);
      r.autoClear = true;
    }
  }
}
