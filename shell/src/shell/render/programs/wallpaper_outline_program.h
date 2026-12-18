#pragma once

// yoake: the Outline wallpaper transition (shell/YOAKE.md, "Outline wallpaper transition").
//
// A thin line draws the new wallpaper's subject, the subject fills in from it, and the rest of the picture spreads
// out of the subject. When each pixel changes comes from two maps made for the new picture (TransitionParams'
// outline fields, loaded by shell/wallpaper/wallpaper_outline.h); this program only reads them.

#include "render/backend/render_extension.h"
#include "render/core/shader_program.h"
#include "shell/render/wallpaper_types.h"

#include <GLES2/gl2.h>

class RenderBackend;

class WallpaperOutlineProgram final : public RenderExtension {
public:
  void ensureInitialized();
  void destroy() override;
  void abandon() noexcept override;
  void draw(const WallpaperDrawParams& params) const;

private:
  ShaderProgram m_program;
  GLint m_positionLoc = -1;
  GLint m_surfaceSizeLoc = -1;
  GLint m_quadSizeLoc = -1;
  GLint m_transformLoc = -1;
  GLint m_source1Loc = -1;
  GLint m_source2Loc = -1;
  GLint m_fieldLoc = -1;
  GLint m_lineLoc = -1;
  GLint m_sourceKind1Loc = -1;
  GLint m_sourceKind2Loc = -1;
  GLint m_sourceColor1Loc = -1;
  GLint m_sourceColor2Loc = -1;
  GLint m_progressLoc = -1;
  GLint m_fillModeLoc = -1;
  GLint m_imageSize1Loc = -1;
  GLint m_imageSize2Loc = -1;
  GLint m_screenWidthLoc = -1;
  GLint m_screenHeightLoc = -1;
  GLint m_fillColorLoc = -1;
  GLint m_spanOffsetLoc = -1;
  GLint m_spanMonitorSizeLoc = -1;
  GLint m_spanTotalSizeLoc = -1;
  GLint m_fieldSizeLoc = -1;
  GLint m_lineSizeLoc = -1;
  GLint m_inkLoc = -1;
  GLint m_seedLoc = -1;
};

// The hook in drawWallpaper(): draws params when its transition is Outline and returns true; false for every other
// transition. An Outline draw without its maps (or at either end) draws the plain cross-fade instead.
bool drawWallpaperOutline(RenderBackend& backend, const WallpaperDrawParams& params);
