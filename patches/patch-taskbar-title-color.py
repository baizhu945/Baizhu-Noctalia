#!/usr/bin/env python3
"""Expose window-title color as a per-taskbar setting with the native default."""

import json
from pathlib import Path


def replace(path: str, old: str, new: str) -> None:
    target = Path(path)
    text = target.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"{path}: expected one match for {old.splitlines()[0]!r}")
    target.write_text(text.replace(old, new))


replace(
    "src/shell/bar/widgets/taskbar_widget.h",
    "  bool showWindowTitle = false;\n  int windowTitleMaxWidth = 100;",
    """  bool showWindowTitle = false;
  ColorSpec windowTitleColor = colorSpecFromRole(ColorRole::OnSurface);
  int windowTitleMaxWidth = 100;""",
)
replace(
    "src/shell/bar/widgets/taskbar_widget_definition.cpp",
    "                      field<&Options::windowTitleMaxWidth>({\n",
    """                      field<&Options::windowTitleColor>({
                          .key = "window_title_color",
                          .presentation = presentation(
                              "taskbar.windows",
                              all({
                                  {"show_window_title", {"true"}},
                                  {"group_by_workspace", {"false"}},
                              })
                          ),
                      }),
                      field<&Options::windowTitleMaxWidth>({
""",
)
replace(
    "src/shell/bar/widgets/taskbar_widget.cpp",
    """          .fontWeight = fontWeight,
          .fontFamily = fontFamily,
          .maxWidth = windowTitleWidth,
""",
    """          .fontWeight = fontWeight,
          .fontFamily = fontFamily,
          .color = m_configOptions.windowTitleColor,
          .maxWidth = windowTitleWidth,
""",
)
for locale, label, description in (
    ("en", "Window Title Color", "Text color of window titles in this taskbar. The default is on_surface."),
    ("zh-Hans", "窗口标题颜色", "单独设置此任务栏的窗口标题文字颜色。默认使用主题的 on_surface 颜色。"),
):
    anchor = '        "window-title-max-width": {\n'
    replace(
        f"assets/translations/{locale}.json",
        anchor,
        '        "window-title-color": {\n'
        f'          "description": {json.dumps(description, ensure_ascii=False)},\n'
        f'          "label": {json.dumps(label, ensure_ascii=False)}\n'
        '        },\n' + anchor,
    )

replace(
    "tests/widget_definition_test.cpp",
    "  TEST_CHECK(resolvedTaskbar.showRunning);\n  WidgetConfig pinnedOnlyTaskbar;",
    """  TEST_CHECK(resolvedTaskbar.showRunning);
  spacedTaskbar.settings["color"] = std::string("secondary");
  TEST_CHECK(
      taskbarWidgetDefinition().resolve(&spacedTaskbar, "taskbar-a").windowTitleColor
      == colorSpecFromRole(ColorRole::OnSurface)
  );
  WidgetConfig coloredTaskbar = spacedTaskbar;
  coloredTaskbar.settings["window_title_color"] = std::string("primary");
  TEST_CHECK(
      taskbarWidgetDefinition().resolve(&coloredTaskbar, "taskbar-b").windowTitleColor
      == colorSpecFromRole(ColorRole::Primary)
  );
  coloredTaskbar.settings["window_title_color"] = std::string("#123456");
  TEST_CHECK(
      taskbarWidgetDefinition().resolve(&coloredTaskbar, "taskbar-b").windowTitleColor == fixedColorSpec(hex("#123456"))
  );
  WidgetConfig pinnedOnlyTaskbar;""",
)
replace(
    "tests/widget_definition_test.cpp",
    '      && settingVisible("window_title_max_width", false)\n',
    '      && settingVisible("window_title_max_width", false)\n'
    '      && settingVisible("window_title_color", false)\n',
)
replace(
    "tests/widget_definition_test.cpp",
    '      && !settingVisible("show_running", true)\n',
    '      && !settingVisible("show_running", true)\n'
    '      && !settingVisible("window_title_color", true)\n',
)
