#include "shell/render/programs/wallpaper_outline_program.h"

#include "config/config_types.h"
#include "render/backend/render_backend.h"
#include "shell/render/programs/wallpaper_program.h"
#include "shell/render/programs/wallpaper_sampling_glsl.h"

#include <stdexcept>
#include <string>

namespace {

  constexpr char kVertexShader[] = R"(
precision highp float;
attribute vec2 a_position;
uniform vec2 u_surface_size;
uniform vec2 u_quad_size;
uniform mat3 u_transform;
varying vec2 v_texcoord;

vec2 to_ndc(vec2 pixel_pos) {
    vec2 normalized = pixel_pos / u_surface_size;
    return vec2(normalized.x * 2.0 - 1.0, 1.0 - normalized.y * 2.0);
}

void main() {
    v_texcoord = a_position;
    vec3 pixel = u_transform * vec3(a_position * u_quad_size, 1.0);
    gl_Position = vec4(to_ndc(pixel.xy), 0.0, 1.0);
}
)";

  constexpr char kFragmentPrefix[] = R"(#extension GL_OES_standard_derivatives : require
precision highp float;

uniform sampler2D u_source1;
uniform sampler2D u_source2;
uniform sampler2D u_field;
uniform sampler2D u_line;
uniform float u_sourceKind1;
uniform float u_sourceKind2;
uniform vec4 u_sourceColor1;
uniform vec4 u_sourceColor2;
uniform float u_progress;
uniform vec2 u_imageSize1;
uniform vec2 u_imageSize2;
uniform vec4 u_fillColor;
uniform vec2 u_fieldSize;
uniform vec2 u_lineSize;
uniform vec4 u_ink;
uniform float u_seed;

varying vec2 v_texcoord;
)";

  // The maps live in the new picture's own space (the whole image, long side up to ~1280 px):
  //   field R  distance outside the subject (unused here)
  //         G  depth inside the subject, 0 on its outline: the order the subject fills in
  //         B  signed distance to the outline, +-16 map px around it, 0.5 on it
  //   line  R  where along the outline each point is (0 = no line there): the pen's order
  //         G, B  the order the rest of the picture arrives in, a smooth 16-bit value (G high byte, B low)
  // Every phase is a function of linear time; Noctalia's progress is eased (EaseInOutCubic), so it is undone first.
  constexpr char kFragmentMain[] = R"(
const float SD_RANGE = 16.0;
const float LINE_W = 1.5;   // px
const float CELL = 4.0;     // px, the cells the fronts step through

float escena(float x) { x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + u_seed * 13.17) * 43758.5453); }
float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

float linearTime(float p) {
    p = clamp(p, 0.0, 1.0);
    if (p < 0.5) {
        return pow(p / 4.0, 1.0 / 3.0);
    }
    return 1.0 - pow(2.0 * (1.0 - p), 1.0 / 3.0) * 0.5;
}

vec4 sampleSource(sampler2D tex, vec2 uv, vec2 size, float kind, vec4 color) {
    if (kind > 0.5) {
        return color;
    }
    vec2 t = calculateWallpaperUV(uv, size.x, size.y);
    if (u_fillMode > 3.5 && u_fillMode < 4.5) {
        return texture2D(tex, t);
    }
    if (wallpaperUVOutside(t)) {
        return u_fillColor;
    }
    return texture2D(tex, t);
}

vec2 mapUv(vec2 uv) {
    vec2 t = calculateWallpaperUV(uv, u_imageSize2.x, u_imageSize2.y);
    if (u_fillMode > 3.5 && u_fillMode < 4.5) {
        t = fract(t);
    }
    return clamp(t, vec2(0.0), vec2(1.0));
}

// The 16-bit surface in line G/B, interpolated by hand: the sampler would blend the two bytes separately.
float s16(vec2 texel) {
    texel = clamp(texel, vec2(0.0), u_lineSize - 1.0);
    vec4 f = texture2D(u_line, (texel + 0.5) / u_lineSize);
    return (floor(f.g * 255.0 + 0.5) * 256.0 + floor(f.b * 255.0 + 0.5)) / 65535.0;
}
float surface(vec2 tuv) {
    vec2 p = tuv * u_lineSize - 0.5;
    vec2 i = floor(p);
    vec2 f = p - i;
    return mix(mix(s16(i), s16(i + vec2(1.0, 0.0)), f.x),
               mix(s16(i + vec2(0.0, 1.0)), s16(i + vec2(1.0, 1.0)), f.x), f.y);
}

void main() {
    vec2 uv = v_texcoord;
    float t = linearTime(u_progress);
    vec2 screen = vec2(u_screenWidth, u_screenHeight);

    vec4 oldC = sampleSource(u_source1, uv, u_imageSize1, u_sourceKind1, u_sourceColor1);
    vec4 newC = sampleSource(u_source2, uv, u_imageSize2, u_sourceKind2, u_sourceColor2);

    // Map px -> screen px: how much of the picture's width this output shows.
    float cropW = abs(calculateWallpaperUV(vec2(1.0, 0.5), u_imageSize2.x, u_imageSize2.y).x
                      - calculateWallpaperUV(vec2(0.0, 0.5), u_imageSize2.x, u_imageSize2.y).x);
    float pxPerMapPx = u_screenWidth / max(cropW * u_fieldSize.x, 1e-3);

    vec4 f = texture2D(u_field, mapUv(uv));
    float sdPx = (f.b * 2.0 - 1.0) * SD_RANGE * pxPerMapPx;
    float aa = max(fwidth(sdPx), 1e-3);
    float inside = clamp(0.5 - sdPx / aa, 0.0, 1.0);

    // The stage steps back a little: a fifth darker, a quarter greyer.
    float back = escena(t / 0.18);
    vec4 stage = oldC;
    stage.rgb = mix(stage.rgb, vec3(luma(stage.rgb)), 0.25 * back) * (1.0 - 0.2 * back);

    // Each cell decides by its centre, so the fronts are crisp and stepped; the silhouette itself stays smooth.
    vec2 grid = screen / CELL;
    vec2 cell = floor(uv * grid);
    vec2 cuv = (cell + 0.5) / grid;

    // The subject fills in from its outline (starting while the line is still finishing); its 8-bit depth gets a
    // per-cell jitter of two levels, or the first level (every cell on the outline) would flip in one frame.
    float tIn = escena((t - 0.22) / 0.41) * 1.02 - 0.01;
    float gIn = texture2D(u_field, mapUv(cuv)).g + hash(cell) * (2.0 / 255.0);
    vec4 cIn = gIn <= tIn ? newC : stage;
    // ...then the rest of the picture spreads out of it.
    float tOut = escena((t - 0.45) / 0.50) * 1.02 - 0.01;
    vec4 cOut = surface(mapUv(cuv)) <= tOut ? newC : stage;
    vec4 c = mix(cOut, cIn, inside);

    // The line: thin and quiet, in the picture's lightest tone, drawn like a pen stroke along every contour; it
    // leaves once the subject is in.
    float drawn = escena((t - 0.02) / 0.33);
    float lp = texture2D(u_line, mapUv(uv)).r;
    float leave = 1.0 - escena((t - 0.45) / 0.25);
    if (lp > 0.0 && lp <= drawn && leave > 0.0) {
        float d = abs(sdPx) - LINE_W * 0.5;
        float core = clamp(0.5 - d / aa, 0.0, 1.0);
        c.rgb = mix(c.rgb, u_ink.rgb, core * 0.75 * leave);
    }
    gl_FragColor = clamp(c, 0.0, 1.0);
}
)";

  bool usable(const WallpaperDrawParams& p) {
    const TransitionParams& tp = p.params;
    const bool toReady = p.to.kind == WallpaperSourceKind::Color || p.to.texture.valid();
    return tp.outlineField.valid()
        && tp.outlineLine.valid()
        && tp.outlineFieldWidth > 0.0F
        && tp.outlineFieldHeight > 0.0F
        && tp.outlineLineWidth > 0.0F
        && tp.outlineLineHeight > 0.0F
        && toReady
        && p.to.kind == WallpaperSourceKind::Image
        && p.to.imageWidth > 0.0F
        && p.to.imageHeight > 0.0F
        && p.progress > 0.0F
        && p.progress < 1.0F;
  }

} // namespace

void WallpaperOutlineProgram::ensureInitialized() {
  if (m_program.isValid()) {
    return;
  }

  const std::string fragment =
      std::string(kFragmentPrefix) + std::string(wallpaper_shader::kSamplingSource) + kFragmentMain;
  m_program.create(kVertexShader, fragment.c_str());

  const GLuint id = m_program.id();
  m_positionLoc = glGetAttribLocation(id, "a_position");
  m_surfaceSizeLoc = glGetUniformLocation(id, "u_surface_size");
  m_quadSizeLoc = glGetUniformLocation(id, "u_quad_size");
  m_transformLoc = glGetUniformLocation(id, "u_transform");
  m_source1Loc = glGetUniformLocation(id, "u_source1");
  m_source2Loc = glGetUniformLocation(id, "u_source2");
  m_fieldLoc = glGetUniformLocation(id, "u_field");
  m_lineLoc = glGetUniformLocation(id, "u_line");
  m_sourceKind1Loc = glGetUniformLocation(id, "u_sourceKind1");
  m_sourceKind2Loc = glGetUniformLocation(id, "u_sourceKind2");
  m_sourceColor1Loc = glGetUniformLocation(id, "u_sourceColor1");
  m_sourceColor2Loc = glGetUniformLocation(id, "u_sourceColor2");
  m_progressLoc = glGetUniformLocation(id, "u_progress");
  m_fillModeLoc = glGetUniformLocation(id, "u_fillMode");
  m_imageSize1Loc = glGetUniformLocation(id, "u_imageSize1");
  m_imageSize2Loc = glGetUniformLocation(id, "u_imageSize2");
  m_screenWidthLoc = glGetUniformLocation(id, "u_screenWidth");
  m_screenHeightLoc = glGetUniformLocation(id, "u_screenHeight");
  m_fillColorLoc = glGetUniformLocation(id, "u_fillColor");
  m_spanOffsetLoc = glGetUniformLocation(id, "u_spanOffset");
  m_spanMonitorSizeLoc = glGetUniformLocation(id, "u_spanMonitorSize");
  m_spanTotalSizeLoc = glGetUniformLocation(id, "u_spanTotalSize");
  m_fieldSizeLoc = glGetUniformLocation(id, "u_fieldSize");
  m_lineSizeLoc = glGetUniformLocation(id, "u_lineSize");
  m_inkLoc = glGetUniformLocation(id, "u_ink");
  m_seedLoc = glGetUniformLocation(id, "u_seed");

  if (m_positionLoc < 0
      || m_surfaceSizeLoc < 0
      || m_quadSizeLoc < 0
      || m_transformLoc < 0
      || m_source1Loc < 0
      || m_source2Loc < 0
      || m_fieldLoc < 0
      || m_lineLoc < 0
      || m_progressLoc < 0) {
    throw std::runtime_error("failed to query wallpaper outline shader locations");
  }
}

void WallpaperOutlineProgram::destroy() { m_program.destroy(); }

void WallpaperOutlineProgram::abandon() noexcept { m_program.abandon(); }

void WallpaperOutlineProgram::draw(const WallpaperDrawParams& p) const {
  if (!m_program.isValid() || p.quadWidth <= 0.0F || p.quadHeight <= 0.0F) {
    return;
  }
  if (p.from.kind == WallpaperSourceKind::Image && p.from.texture == 0) {
    return;
  }
  const TransitionParams& tp = p.params;

  static constexpr GLfloat kQuad[] = {
      0.0F, 0.0F, 1.0F, 0.0F, 0.0F, 1.0F, 0.0F, 1.0F, 1.0F, 0.0F, 1.0F, 1.0F,
  };

  glUseProgram(m_program.id());
  glUniform2f(m_surfaceSizeLoc, p.surfaceWidth, p.surfaceHeight);
  glUniform2f(m_quadSizeLoc, p.quadWidth, p.quadHeight);
  glUniformMatrix3fv(m_transformLoc, 1, GL_FALSE, p.transform.m.data());

  // As WallpaperProgram: Repeat wraps the shared wallpaper textures in the sampler for this draw only.
  const bool repeat = p.fillMode > 3.5F && p.fillMode < 4.5F;
  const auto bind = [repeat](GLenum unit, TextureId texture, bool wallpaper) {
    glActiveTexture(unit);
    glBindTexture(GL_TEXTURE_2D, static_cast<GLuint>(texture.value()));
    if (repeat && wallpaper) {
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
    }
  };
  bind(GL_TEXTURE0, p.from.texture, true);
  bind(GL_TEXTURE1, p.to.texture, true);
  bind(GL_TEXTURE2, tp.outlineField, false);
  bind(GL_TEXTURE3, tp.outlineLine, false);
  glUniform1i(m_source1Loc, 0);
  glUniform1i(m_source2Loc, 1);
  glUniform1i(m_fieldLoc, 2);
  glUniform1i(m_lineLoc, 3);

  const auto set1 = [](GLint loc, float v) {
    if (loc >= 0) {
      glUniform1f(loc, v);
    }
  };
  const auto set2 = [](GLint loc, float a, float b) {
    if (loc >= 0) {
      glUniform2f(loc, a, b);
    }
  };
  const auto set4 = [](GLint loc, const Color& c) {
    if (loc >= 0) {
      glUniform4f(loc, c.r, c.g, c.b, c.a);
    }
  };
  set1(m_sourceKind1Loc, p.from.kind == WallpaperSourceKind::Color ? 1.0F : 0.0F);
  set1(m_sourceKind2Loc, p.to.kind == WallpaperSourceKind::Color ? 1.0F : 0.0F);
  set4(m_sourceColor1Loc, p.from.color);
  set4(m_sourceColor2Loc, p.to.color);
  set1(m_progressLoc, p.progress);
  set1(m_fillModeLoc, p.fillMode);
  set2(m_imageSize1Loc, p.from.imageWidth, p.from.imageHeight);
  set2(m_imageSize2Loc, p.to.imageWidth, p.to.imageHeight);
  set1(m_screenWidthLoc, p.quadWidth);
  set1(m_screenHeightLoc, p.quadHeight);
  set4(m_fillColorLoc, p.fillColor);
  set2(m_spanOffsetLoc, p.span.offsetX, p.span.offsetY);
  set2(m_spanMonitorSizeLoc, p.span.monitorWidth, p.span.monitorHeight);
  set2(m_spanTotalSizeLoc, p.span.totalWidth, p.span.totalHeight);
  set2(m_fieldSizeLoc, tp.outlineFieldWidth, tp.outlineFieldHeight);
  set2(m_lineSizeLoc, tp.outlineLineWidth, tp.outlineLineHeight);
  set4(m_inkLoc, tp.outlineInk);
  set1(m_seedLoc, tp.angle);

  const auto posAttr = static_cast<GLuint>(m_positionLoc);
  glVertexAttribPointer(posAttr, 2, GL_FLOAT, GL_FALSE, 0, kQuad);
  glEnableVertexAttribArray(posAttr);
  glDrawArrays(GL_TRIANGLES, 0, 6);
  glDisableVertexAttribArray(posAttr);

  if (repeat) {
    for (const GLenum unit : {GL_TEXTURE1, GL_TEXTURE0}) {
      glActiveTexture(unit);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    }
  }
  glActiveTexture(GL_TEXTURE0);
}

bool drawWallpaperOutline(RenderBackend& backend, const WallpaperDrawParams& params) {
  if (params.transition != WallpaperTransition::Outline) {
    return false;
  }
  if (!usable(params)) {
    // No maps (or either end of the change): the plain cross-fade, which shows exactly `from` at 0 and `to` at 1.
    WallpaperDrawParams fade = params;
    fade.transition = WallpaperTransition::Fade;
    auto& program = backend.extension<WallpaperProgram>();
    program.ensureInitialized();
    program.draw(fade);
    return true;
  }
  auto& program = backend.extension<WallpaperOutlineProgram>();
  program.ensureInitialized();
  program.draw(params);
  return true;
}
