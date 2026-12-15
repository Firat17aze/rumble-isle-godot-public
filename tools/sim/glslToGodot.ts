/**
 * A live THREE.ShaderMaterial (GLSL) as a Godot spatial shader, so the effects' own water, wind and
 * ink shaders draw as written. Handles what the effect shaders use: uniforms of any number type and
 * textures, varyings written in the vertex main, one float attribute (CUSTOM0.r), gl_FragColor,
 * discard. Colours stay linear (Godot's post does the tone mapping, as for every other material here).
 */
import * as THREE from "three";

export interface TranslatedShader {
  code: string;
  /** Number uniforms in order, with how many floats each one sends every frame. */
  uniforms: [name: string, size: number][];
  /** Texture uniforms. */
  textures: [name: string, texture: THREE.Texture][];
}

export function uniformSize(value: unknown): number {
  if (typeof value === "number" || typeof value === "boolean") return 1;
  const v = value as { isVector2?: boolean; isVector3?: boolean; isVector4?: boolean; isColor?: boolean };
  return v?.isVector2 ? 2 : v?.isVector3 || v?.isColor ? 3 : v?.isVector4 ? 4 : 0;
}

export function writeUniform(value: unknown, out: Float32Array, at: number): number {
  if (typeof value === "number" || typeof value === "boolean") {
    out[at++] = Number(value);
    return at;
  }
  const v = value as { isColor?: boolean; r: number; g: number; b: number; x: number; y: number; z?: number; w?: number };
  if (v.isColor) {
    out[at++] = v.r;
    out[at++] = v.g;
    out[at++] = v.b;
    return at;
  }
  out[at++] = v.x;
  out[at++] = v.y;
  if (v.z !== undefined) out[at++] = v.z;
  if (v.w !== undefined) out[at++] = v.w;
  return at;
}

/** The body of `void main() { ... }` and the source around it. */
function splitMain(source: string): { before: string; body: string } {
  const start = source.search(/void\s+main\s*\(\s*(void)?\s*\)\s*\{/);
  const open = source.indexOf("{", start);
  let depth = 0;
  let end = open;
  for (; end < source.length; end += 1) {
    if (source[end] === "{") depth += 1;
    else if (source[end] === "}" && --depth === 0) break;
  }
  return { before: source.slice(0, start) + source.slice(end + 1), body: source.slice(open + 1, end) };
}

const clean = (source: string): string => source.replace(/^\s*#include.*$/gm, "").replace(/^\s*precision .*$/gm, "");

export function translateShader(material: THREE.ShaderMaterial): TranslatedShader {
  const uniforms: TranslatedShader["uniforms"] = [];
  const textures: TranslatedShader["textures"] = [];
  for (const [name, uniform] of Object.entries(material.uniforms)) {
    if ((uniform.value as THREE.Texture | null)?.isTexture) textures.push([name, uniform.value as THREE.Texture]);
    else uniforms.push([name, uniformSize(uniform.value)]);
  }
  const vertex = splitMain(clean(material.vertexShader));
  const fragment = splitMain(clean(material.fragmentShader));
  const declared = new Set<string>();
  const declarations: string[] = [];
  /** Declarations go to the top once (both halves may name the same uniform or varying). */
  const declare = (source: string): string =>
    source.replace(/^\s*(uniform|varying|attribute)\s+(?:(?:highp|mediump|lowp)\s+)?(\w+)\s+(\w+)\s*;/gm, (_all, kind: string, type: string, name: string) => {
      if (declared.has(name)) return "";
      declared.add(name);
      if (kind === "varying") declarations.push(`varying ${type} ${name};`);
      else if (kind === "uniform") {
        const texture = textures.find(([n]) => n === name)?.[1];
        const hints = texture
          ? ` : filter_linear, ${texture.wrapS === THREE.RepeatWrapping || texture.wrapT === THREE.RepeatWrapping ? "repeat_enable" : "repeat_disable"}${texture.colorSpace === THREE.SRGBColorSpace ? ", source_color" : ""}`
          : "";
        declarations.push(`uniform ${type} ${name}${hints};`);
      }
      return "";
    });
  const attribute = /attribute\s+float\s+(\w+)\s*;/.exec(vertex.before)?.[1];
  const vertexBefore = declare(vertex.before);
  const fragmentBefore = declare(fragment.before);
  const vertexCode = (source: string): string => {
    let s = source
      .replace(/\bprojectionMatrix\b/g, "PROJECTION_MATRIX")
      .replace(/\bmodelViewMatrix\b/g, "MODELVIEW_MATRIX")
      .replace(/\bmodelMatrix\b/g, "MODEL_MATRIX")
      .replace(/\bviewMatrix\b/g, "VIEW_MATRIX")
      .replace(/\bnormalMatrix\b/g, "MODELVIEW_NORMAL_MATRIX")
      .replace(/\bcameraPosition\b/g, "CAMERA_POSITION_WORLD")
      .replace(/\bposition\b/g, "VERTEX")
      .replace(/\bnormal\b/g, "NORMAL")
      .replace(/\buv\b/g, "UV")
      .replace(/\bgl_Position\b/g, "POSITION");
    if (attribute) s = s.replace(new RegExp(`\\b${attribute}\\b`, "g"), "CUSTOM0.r");
    return s;
  };
  const fragmentCode = (source: string): string =>
    source.replace(/\btexture2D\b/g, "texture").replace(/\bgl_FragColor\b/g, "frag_color").replace(/\bgl_FrontFacing\b/g, "FRONT_FACING");
  const premultiplied = material.blending === THREE.CustomBlending && material.blendSrc === THREE.OneFactor;
  const modes = [
    "unshaded",
    "shadows_disabled",
    "fog_disabled",
    material.side === THREE.DoubleSide ? "cull_disabled" : material.side === THREE.BackSide ? "cull_front" : "cull_back",
    "blend_premul_alpha",
    material.depthWrite ? "depth_draw_always" : "depth_draw_never",
    ...(material.depthTest ? [] : ["depth_test_disabled"])
  ];
  // polygonOffset: a hair toward the camera (reversed depth: larger is nearer).
  const pull = material.polygonOffset ? "\n\tPOSITION.z += 0.00004 * POSITION.w;" : "";
  // Blended in display colours, as live's canvas does (display_blend.gdshaderinc).
  const blend = material.blending === THREE.AdditiveBlending ? "fx_add" : premultiplied ? "fx_premultiplied" : "fx_over";
  const shown = material.fragmentShader.includes("tonemapping_fragment") && material.toneMapped ? "fx_display(frag_color.rgb)" : "fx_encode(frag_color.rgb)";
  const code = `shader_type spatial;
render_mode ${modes.join(", ")};
#include "res://shaders/display_blend.gdshaderinc"
#define saturate(a) clamp(a, 0.0, 1.0)
${declarations.join("\n")}
${vertexCode(vertexBefore)}
void vertex() {
${vertexCode(vertex.body)}${pull}
}
${fragmentCode(fragmentBefore)}
void fragment() {
	vec4 frag_color = vec4(0.0);
${fragmentCode(fragment.body)}
	vec4 land = ${blend}(${shown}, clamp(frag_color.a, 0.0, 1.0));
	ALBEDO = land.rgb;
	ALPHA = land.a;
	PREMUL_ALPHA_FACTOR = 1.0;
}
`;
  return { code, uniforms, textures };
}
