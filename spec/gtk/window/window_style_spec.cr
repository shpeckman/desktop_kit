# spec/gtk/window/window_style_spec.cr
require "../harness"
require "base64"

lib WindowStyleSpecLib
  fun gtk_widget_has_css_class(widget : Void*, css_class : UInt8*) : Int32
  fun adw_tab_page_get_icon(page : Void*) : Void*
  fun g_icon_to_string(icon : Void*) : UInt8*
  fun adw_tab_view_get_shortcuts(view : Void*) : UInt32
end

private def css_class?(widget : DesktopKit::Widget, name : String) : Bool
  WindowStyleSpecLib.gtk_widget_has_css_class(widget, name) != 0
end

private def host(surface : DesktopKit::Surface) : DesktopKit::Widget
  surface.@host
end

private def icon_string(icon : Void*) : String
  pointer = WindowStyleSpecLib.g_icon_to_string(icon)
  String.new(pointer).tap { DesktopKit::C.g_free(pointer) }
end

# A red 1x1 PNG.
private ICON_PNG = Base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")

# Writes the icon to a file in the temporary directory and returns its path.
private def icon_file : Path
  Path[Dir.tempdir, "desktop-kit-icon.png"].tap { |path| File.write(path, ICON_PNG) }
end

describe DesktopKit::WindowStyle do
  it "rejects opacities outside 0..1" do
    expect_raises(ArgumentError, "opacity 1.5 outside 0..1") { DesktopKit::WindowStyle.new(opacity: 1.5) }
    expect_raises(ArgumentError, "unfocused_opacity -0.1 outside 0..1") { DesktopKit::WindowStyle.new(unfocused_opacity: -0.1) }
  end

  it "has no style sheet by default" do
    DesktopKit::WindowStyle.new.to_css.should be_empty
    DesktopKit::WindowStyle.new.override_css.should be_empty
    style = DesktopKit::WindowStyle.new(cards: true, opacity: 0.8, unfocused_opacity: 0.5)
    style.override_css.should contain "alpha(@window_bg_color, 0.8)"
    style.override_css.should contain "paned > separator"
    DesktopKit::WindowStyle.new(opacity: 0.8).override_css.should_not contain "paned > separator"
    css = style.to_css
    css.should_not contain "@window_bg_color"
    css.should_not contain "paned > separator"
    css.should contain "border-radius"
    css.should contain ".surface:not(.active) { opacity: 0.5; }"
  end

  it "rejects a negative gap or radius" do
    expect_raises(ArgumentError, "gap -1 is negative") { DesktopKit::WindowStyle.new(gap: -1) }
    expect_raises(ArgumentError, "radius -2 is negative") { DesktopKit::WindowStyle.new(radius: -2) }
  end

  it "shapes the cards by gap and radius and leaves the window's corners to the theme" do
    DesktopKit::WindowStyle.new(gap: 8, radius: 10).to_css.should be_empty
    css = DesktopKit::WindowStyle.new(cards: true, gap: 8, radius: 10).to_css
    css.should contain ".surface { margin: 8px; border-radius: 10px;"
    css.should contain "tabview { margin: 8px; }"
    css.should_not contain "window.desktop-kit-window {"
  end
end

describe "window style" do
  before_all { GtkHarness.start }

  it "marks the active surface" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      tab = window.tabs.first
      first = tab.surfaces.first
      settle
      css_class?(host(first), "active").should be_true
      trigger(window, DesktopKit::Action::NewSplit.new(:right))
      settle
      second = tab.surfaces.last
      css_class?(host(first), "active").should be_false
      css_class?(host(second), "active").should be_true
      trigger(window, DesktopKit::Action::GotoSplit.new(:previous))
      settle
      css_class?(host(first), "active").should be_true
      css_class?(host(second), "active").should be_false
    end
  end

  it "shows the active surface's icon on its tab" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      tab = window.tabs.first
      surface = tab.surfaces.first
      settle
      page = DesktopKit::C.adw_tab_view_get_selected_page(window.@tab_view)
      WindowStyleSpecLib.adw_tab_page_get_icon(page).null?.should be_true
      surface.icon = "utilities-terminal"
      surface.icon.should eq "utilities-terminal"
      WindowStyleSpecLib.adw_tab_page_get_icon(page).null?.should be_false
      trigger(window, DesktopKit::Action::NewSplit.new(:right))
      settle
      WindowStyleSpecLib.adw_tab_page_get_icon(page).null?.should be_true
      trigger(window, DesktopKit::Action::GotoSplit.new(:previous))
      settle
      WindowStyleSpecLib.adw_tab_page_get_icon(page).null?.should be_false
      surface.icon = nil
      WindowStyleSpecLib.adw_tab_page_get_icon(page).null?.should be_true
    end
  end

  it "shows icons from image files" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      surface = window.tabs.first.surfaces.first
      settle
      page = DesktopKit::C.adw_tab_view_get_selected_page(window.@tab_view)
      path = icon_file
      surface.icon = path
      surface.icon.should eq path
      icon_string(WindowStyleSpecLib.adw_tab_page_get_icon(page)).should eq path.to_s
      surface.icon = "utilities-terminal"
      icon_string(WindowStyleSpecLib.adw_tab_page_get_icon(page)).should eq "utilities-terminal"
    end
  end

  it "passes the tab keys to the content" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      WindowStyleSpecLib.adw_tab_view_get_shortcuts(window.@tab_view).should eq 0
    end
  end

  it "calls on_window for each new window" do
    app = WindowHookApp.new
    run_steps(app) do
      app.new_window
      trigger(app.windows.first, DesktopKit::Action::NewWindow.new)
      settle
      app.hooked.size.should eq 2
    end
  end
end

class WindowHookApp < TestApp
  getter hooked = [] of DesktopKit::Window

  protected def on_window(window : DesktopKit::Window) : Nil
    @hooked << window
  end
end
