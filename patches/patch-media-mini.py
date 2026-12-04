#!/usr/bin/env python3
"""Keep V4 MediaMini's wave and skip capabilities on Noctalia 5.6's native APIs."""

from pathlib import Path


def replace(path: str, old: str, new: str, label: str) -> None:
    target = Path(path)
    text = target.read_text()
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected one match in {path}, found {count}")
    target.write_text(text.replace(old, new))


# Extend the native mediaPlayer() snapshot only with the capabilities needed
# by the menu. Upstream owns player selection, position projection and locking.
replace(
    "src/scripting/script_api_context.h",
    """    double rate = 1.0;
    std::chrono::steady_clock::time_point sampledAt;
""",
    """    double rate = 1.0;
    std::chrono::steady_clock::time_point sampledAt;
    bool canGoPrevious = false;
    bool canGoNext = false;
""",
    "media player skip capability fields",
)

replace(
    "src/app/application_services.cpp",
    """                .rate = player->rate,
                .sampledAt = std::chrono::steady_clock::now(),
""",
    """                .rate = player->rate,
                .sampledAt = std::chrono::steady_clock::now(),
                .canGoPrevious = player->canGoPrevious,
                .canGoNext = player->canGoNext,
""",
    "mirror media player skip capabilities",
)

replace(
    "src/scripting/luau_host.cpp",
    "//     positionMs, lengthMs, rate }",
    "//     positionMs, lengthMs, rate, canGoPrevious, canGoNext }",
    "document media player skip capability keys",
)

replace(
    "src/scripting/luau_host.cpp",
    """    lua_createtable(L, 0, 13);
    setTableString(L, "busName", player->busName);
""",
    """    lua_createtable(L, 0, 15);
    setTableString(L, "busName", player->busName);
""",
    "reserve media player capability slots",
)

replace(
    "src/scripting/luau_host.cpp",
    '    setTableNumber(L, "rate", player->rate);\n',
    """    setTableNumber(L, "rate", player->rate);
    setTableBool(L, "canGoPrevious", player->canGoPrevious);
    setTableBool(L, "canGoNext", player->canGoNext);
""",
    "expose media player skip capabilities",
)

# V4 NWaveSpectrum with spectrumMirrored=false: linear frequency mapping,
# cubic-Hermite interpolation, centered amplitude fill and a ~1.5px AA edge.
replace(
    "src/shell/render/shell_render_styles.h",
    """  float graphFillOpacity = 0.15F;
  float aaSize = 0.5F;
};
""",
    """  float graphFillOpacity = 0.15F;
  float aaSize = 0.5F;
  bool waveSpectrum = false;
};
""",
    "graph wave style",
)

replace(
    "src/shell/render/graph_node.h",
    "  void setAaSize(float size) {\n",
    """  void setWaveSpectrum(bool wave) {
    if (m_style.waveSpectrum == wave) {
      return;
    }
    m_style.waveSpectrum = wave;
    markPaintDirty();
  }

  void setAaSize(float size) {
""",
    "graph node wave setter",
)

replace(
    "src/shell/visuals/graph.h",
    "  void setFillOpacity(float opacity);\n",
    """  void setFillOpacity(float opacity);
  void setWaveSpectrum(bool wave);
""",
    "graph control wave declaration",
)

replace(
    "src/shell/visuals/graph.cpp",
    "void Graph::setScroll(float progress) {\n",
    """void Graph::setWaveSpectrum(bool wave) {
  if (m_node != nullptr) {
    m_node->setWaveSpectrum(wave);
  }
}

void Graph::setScroll(float progress) {
""",
    "graph control wave implementation",
)

replace(
    "src/scripting/ui/ui_tree_reconciler.cpp",
    '          "color", "color2", "lineWidth", "fillOpacity", "onPointerMove", "onPointerLeave"\n',
    '          "color", "color2", "lineWidth", "fillOpacity", "wave", "onPointerMove", "onPointerLeave"\n',
    "graph wave prop",
)

replace(
    "src/scripting/ui/ui_tree_reconciler.cpp",
    "      const float graphWidth = width != nullptr ? scaled(*width) : graph->width();\n",
    """      const bool* wave = boolProp(desired, "wave");
      graph->setWaveSpectrum(wave != nullptr && *wave);
      const float graphWidth = width != nullptr ? scaled(*width) : graph->width();
""",
    "apply or reset graph wave prop",
)

replace(
    "src/shell/render/programs/graph_program.h",
    "  GLint m_graphFillOpacityLoc = -1;\n",
    """  GLint m_graphFillOpacityLoc = -1;
  GLint m_waveSpectrumLoc = -1;
""",
    "graph wave uniform member",
)

replace(
    "src/shell/render/programs/graph_program.cpp",
    "uniform float u_graph_fill_opacity;\n",
    """uniform float u_graph_fill_opacity;
uniform float u_wave_spectrum;
""",
    "graph wave shader uniform",
)

replace(
    "src/shell/render/programs/graph_program.cpp",
    "float segDistSq(vec2 p, vec2 a, vec2 b) {\n",
    """float evalWave(float dataIdx, int ch) {
    float i = floor(dataIdx);
    float t = dataIdx - i;
    return clamp(cubicHermite(
        fetchData(i - 1.0, ch),
        fetchData(i, ch),
        fetchData(i + 1.0, ch),
        fetchData(i + 2.0, ch),
        t
    ), 0.0, 1.0);
}

float segDistSq(vec2 p, vec2 a, vec2 b) {
""",
    "graph wave curve evaluator",
)

replace(
    "src/shell/render/programs/graph_program.cpp",
    "    vec2 uv = v_texcoord;\n",
    """    vec2 uv = v_texcoord;
    if (u_wave_spectrum > 0.5) {
        if (u_count1 < 2.0) {
            gl_FragColor = vec4(0.0);
            return;
        }
        float dataIdx = uv.x * (u_count1 - 1.0);
        float amplitude = evalWave(dataIdx, 0);
        float halfAmp = amplitude * 0.5;
        float distFromMid = abs(uv.y - 0.5);
        float edge = 1.5 / max(u_res_y, 1.0);
        float mask = 1.0 - smoothstep(halfAmp - edge, halfAmp + edge, distFromMid);
        float a = mask * u_line_color1.a;
        gl_FragColor = vec4(u_line_color1.rgb * a, a);
        return;
    }

""",
    "draw V4 wave instead of line graph in wave mode",
)

replace(
    "src/shell/render/programs/graph_program.cpp",
    '  m_graphFillOpacityLoc = glGetUniformLocation(id, "u_graph_fill_opacity");\n',
    """  m_graphFillOpacityLoc = glGetUniformLocation(id, "u_graph_fill_opacity");
  m_waveSpectrumLoc = glGetUniformLocation(id, "u_wave_spectrum");
""",
    "graph wave uniform location",
)

replace(
    "src/shell/render/programs/graph_program.cpp",
    "  m_graphFillOpacityLoc = -1;\n",
    """  m_graphFillOpacityLoc = -1;
  m_waveSpectrumLoc = -1;
""",
    "graph wave uniform reset",
)

replace(
    "src/shell/render/programs/graph_program.cpp",
    "  glUniform1f(m_graphFillOpacityLoc, style.graphFillOpacity);\n",
    """  glUniform1f(m_graphFillOpacityLoc, style.graphFillOpacity);
  glUniform1f(m_waveSpectrumLoc, style.waveSpectrum ? 1.0F : 0.0F);
""",
    "upload graph wave uniform",
)
