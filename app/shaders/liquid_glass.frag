#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

// Vidro do visual HyperOS: a borda curva o que está atrás, como uma lente, e
// uma luz corre por ela. O miolo só desfoca de leve.

uniform vec2 u_size; // preenchido pelo Flutter: tamanho da imagem de trás
uniform vec2 u_screen; // tamanho da tela, em pixels
uniform vec2 u_origin; // canto do vidro na tela, em pixels
uniform vec2 u_box; // tamanho do vidro, em pixels
uniform float u_radius;
uniform float u_scale; // pixels por ponto da tela
uniform float u_blur; // desfoque do miolo, em pontos da tela
uniform vec4 u_tint;

uniform sampler2D u_back;

out vec4 frag_color;

float edge(vec2 p, vec2 half_box, float r) {
  vec2 q = abs(p) - half_box + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec3 back(vec2 p) {
  vec2 uv = clamp(p / u_size, vec2(0.001), vec2(0.999));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(u_back, uv).rgb;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  // A imagem de trás costuma ser a tela inteira; senão, é só o pedaço do vidro.
  vec2 off = abs(u_size - u_screen);
  vec2 origin = max(off.x, off.y) < 3.0 ? u_origin : (u_size - u_box) * 0.5;
  vec2 half_box = u_box * 0.5;
  vec2 p = frag - origin - half_box;

  float r = min(u_radius, min(half_box.x, half_box.y));
  float depth = -edge(p, half_box, r); // distância até a borda, para dentro
  vec2 e = vec2(1.0, 0.0);
  vec2 normal = vec2(
    edge(p + e.xy, half_box, r) - edge(p - e.xy, half_box, r),
    edge(p + e.yx, half_box, r) - edge(p - e.yx, half_box, r)
  );
  normal /= max(length(normal), 0.0001);

  // Perfil de lente: forte na borda, nada no miolo.
  float bezel = min(20.0 * u_scale, min(half_box.x, half_box.y) * 0.85);
  float t = clamp(depth / bezel, 0.0, 1.0);
  float bend = 1.0 - sqrt(max(0.0, 1.0 - (1.0 - t) * (1.0 - t)));
  vec2 shift = -normal * bend * bezel * 1.5;

  // Desfoque leve, em espiral; na borda, quase nenhum: é onde se vê a curva.
  float blur = mix(1.2, u_blur, smoothstep(0.0, 1.0, t)) * u_scale;
  vec3 sum = vec3(0.0);
  for (int i = 0; i < 28; i++) {
    float k = float(i);
    float a = k * 2.399963;
    sum += back(frag + shift + vec2(cos(a), sin(a)) * sqrt((k + 0.5) / 28.0) * blur);
  }
  vec3 color = sum / 28.0;

  // As cores se separam um pouco onde a luz mais dobra.
  vec2 split = normal * bend * 2.5 * u_scale;
  float fringe = bend * 0.7;
  color.r = mix(color.r, back(frag + shift + split).r, fringe);
  color.b = mix(color.b, back(frag + shift - split).b, fringe);

  float grey = dot(color, vec3(0.299, 0.587, 0.114));
  color = clamp(mix(vec3(grey), color, 1.25), 0.0, 1.0);
  color = mix(color, u_tint.rgb, u_tint.a);

  // Luz vinda de cima à esquerda, com o reflexo dela no canto oposto.
  float facing = dot(normal, normalize(vec2(-0.5, -0.85)));
  float rim = 1.0 - smoothstep(0.0, 1.7 * u_scale, depth);
  float glow = 1.0 - smoothstep(0.0, 9.0 * u_scale, depth);
  float light = pow(max(facing, 0.0), 1.5) + 0.45 * pow(max(-facing, 0.0), 2.0);
  color += rim * (0.12 + 0.80 * light) + glow * 0.16 * light;

  frag_color = vec4(clamp(color, 0.0, 1.0), 1.0);
}
