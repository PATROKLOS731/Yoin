#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uEnergy;
uniform vec3 uColorA;
uniform vec3 uColorB;
uniform vec3 uColorC;
uniform float uBass;
uniform float uMid;
uniform float uTreble;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

vec2 warpField(vec2 p, float t, float bass, float mid) {
  float w1 = sin(p.y * (1.7 + mid * 0.95) + t * 0.85) * (0.16 + bass * 0.24);
  float w2 = cos(p.x * (1.5 + bass * 0.85) - t * 0.72) * (0.16 + mid * 0.20);
  vec2 q = p + vec2(w1, w2);
  float w3 = sin(q.x * 2.4 - q.y * 1.9 + t * 1.1) * (0.07 + bass * 0.13);
  return q + vec2(w3, -w3 * 0.7);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float bass = clamp(uBass, 0.0, 1.0);
  float mid = clamp(uMid, 0.0, 1.0);
  float treble = clamp(uTreble, 0.0, 1.0);

  float t = uTime * (0.24 + uEnergy * 0.24 + bass * 0.14);

  vec2 p = uv * 2.0 - 1.0;
  p.x *= uSize.x / max(uSize.y, 1.0);

  vec2 wp = warpField(p, t, bass, mid);

  // Three drifting plasma orbs whose radius and glow surge with live FFT
  vec2 c1 = vec2(sin(t * 0.65) * 0.62, cos(t * 0.48) * 0.50 - 0.14);
  vec2 c2 = vec2(cos(t * 0.52) * 0.70, sin(t * 0.61) * 0.54 + 0.22);
  vec2 c3 = vec2(sin(t * 0.37 + 2.1) * 0.54, cos(t * 0.43 + 1.4) * 0.58);

  float spread = 1.15 - bass * 0.28;
  float d1 = exp(-dot(wp - c1, wp - c1) * spread);
  float d2 = exp(-dot(wp - c2, wp - c2) * (spread + 0.12));
  float d3 = exp(-dot(wp - c3, wp - c3) * (spread + 0.28));

  // Silk interference ribbons (mid) + shimmering caustics (treble)
  float silk = 0.5 + 0.5 * sin(wp.x * 2.6 + cos(wp.y * 2.2 - t * 1.15) + t * 0.8);
  float ribbon = pow(silk, 2.2) * (0.24 + mid * 0.58);
  float shimmer = pow(0.5 + 0.5 * sin(wp.x * 5.2 - wp.y * 4.4 + t * 2.1), 4.0) * treble * 0.24;

  // Expanding bass-kick halo ring
  float r = length(p);
  float ring = exp(-pow((r - (0.40 + bass * 0.54)) * 4.0, 2.0)) * bass * 0.28;

  vec3 obsidian = vec3(0.018, 0.022, 0.038);
  vec3 col = obsidian;
  col += uColorA * d1 * (0.50 + uEnergy * 0.18 + bass * 0.38);
  col += uColorB * d2 * (0.44 + uEnergy * 0.16 + mid * 0.34);
  col += uColorC * d3 * (0.36 + uEnergy * 0.14 + treble * 0.28) * (0.62 + 0.38 * silk);

  col += mix(uColorA, uColorB, 0.5) * ribbon * 0.30;
  col += mix(uColorB, uColorC, 0.5) * ring;
  col += (uColorC * 0.6 + vec3(0.4)) * shimmer;

  // Subtle chromatic edge split on heavy bass kicks
  float edge = smoothstep(0.52, 1.48, r) * bass * 0.16;
  col.r += edge * uColorA.r * 0.55;
  col.b += edge * uColorB.b * 0.55;

  // Soft studio vignette for crisp foreground legibility
  float vig = 1.0 - smoothstep(0.24, 1.58, length(uv - vec2(0.5, 0.44)) * 1.32);
  col *= (0.40 + 0.72 * vig);

  // Subtle film-grain dithering removes OLED gradient banding
  float grain = (hash12(frag + fract(uTime) * 17.0) - 0.5) * 0.016;
  col = clamp(col + grain, 0.0, 1.0);

  fragColor = vec4(col, 1.0);
}
