#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uEnergy;
uniform vec3 uColorA;
uniform vec3 uColorB;
uniform vec3 uColorC;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));
  float t = uTime * (0.22 + uEnergy * 0.28);

  vec2 p = uv * 2.0 - 1.0;
  p.x *= uSize.x / max(uSize.y, 1.0);

  // Three drifting organic light orbs
  vec2 c1 = vec2(sin(t * 0.65) * 0.65, cos(t * 0.48) * 0.55 - 0.15);
  vec2 c2 = vec2(cos(t * 0.52) * 0.72, sin(t * 0.61) * 0.58 + 0.25);
  vec2 c3 = vec2(sin(t * 0.37 + 2.1) * 0.55, cos(t * 0.43 + 1.4) * 0.62);

  float d1 = exp(-dot(p - c1, p - c1) * 1.15);
  float d2 = exp(-dot(p - c2, p - c2) * 1.25);
  float d3 = exp(-dot(p - c3, p - c3) * 1.45);

  float silk = 0.5 + 0.5 * sin(p.x * 2.1 + cos(p.y * 1.8 - t) + t * 0.7);

  vec3 obsidian = vec3(0.022, 0.026, 0.045);
  vec3 col = obsidian;
  col += uColorA * d1 * (0.48 + uEnergy * 0.20);
  col += uColorB * d2 * (0.42 + uEnergy * 0.18);
  col += uColorC * d3 * (0.34 + uEnergy * 0.16) * (0.65 + 0.35 * silk);

  // Soft studio vignette + top ambient sheen
  float vig = 1.0 - smoothstep(0.25, 1.55, length(uv - vec2(0.5, 0.42)) * 1.35);
  col *= (0.42 + 0.68 * vig);

  // Subtle film-grain dithering removes OLED gradient banding
  float grain = (hash12(frag) - 0.5) * 0.016;
  col = clamp(col + grain, 0.0, 1.0);

  fragColor = vec4(col, 1.0);
}