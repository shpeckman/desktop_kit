# spec/gtk/ui/shortcuts_spec.cr
require "../harness"

private def shortcuts(window : DesktopKit::Window) : DesktopKit::ShortcutsDialog
  window.@shortcuts_dialog.not_nil!
end

describe "keyboard shortcuts dialog" do
  before_all { GtkHarness.start }

  it "lists the bindings per scope and key table" do
    app = TestApp.new
    run_steps(app) do
      app.keymap.bindings = [
        DesktopKit::Binding.new("ctrl+shift+t", DesktopKit::Action::NewTab.new),
        DesktopKit::Binding.new("ctrl+q", DesktopKit::Action::Quit.new),
        DesktopKit::Binding.new("ctrl+a>r", DesktopKit::Action::NewSplit.new(:right)),
        DesktopKit::Binding.new("ctrl+alt+o", DesktopKit::Action::ResizeSplit.new(:up, 10_u32)),
      ]
      app.keymap.tables = {"resize" => [DesktopKit::Binding.new("escape", DesktopKit::Action::DeactivateKeyTable.new)]}
      window = app.new_window
      settle
      trigger(window, DesktopKit::Action::ShowShortcuts.new)
      dialog = shortcuts(window)
      DesktopKit::C.adw_application_window_get_visible_dialog(window.widget).should eq dialog.dialog.to_unsafe
      dialog.groups.map(&.[0]).should eq ["Application", "Window", "Split", "resize"]
      groups = dialog.groups.to_h
      groups["Application"].map { |entry| {entry.title, entry.shortcut} }.should eq [{"Quit", "Ctrl+Q"}]
      groups["Window"].map(&.title).should eq ["New Tab"]
      groups["Split"].map { |entry| {entry.title, entry.shortcut} }.should eq [
        {"Split Right", "Ctrl+A R"}, {"Resize split (up, 10)", "Ctrl+Alt+O"},
      ]
      groups["resize"].map(&.title).should eq ["Deactivate key table"]
    end
  end

  it "closes on a press outside the dialog, not on one inside" do
    app = TestApp.new
    run_steps(app) do
      window = app.new_window
      settle
      trigger(window, DesktopKit::Action::ShowShortcuts.new)
      dialog = shortcuts(window)
      eventually { dialog.dialog.width > 0 }.should be_true
      settle(500.milliseconds)
      gesture = dialog.@outside_press
      DesktopKit::C.g_signal_emit_by_name(gesture, "pressed", 1, dialog.dialog.width / 2.0, dialog.dialog.height / 2.0)
      settle
      dialog.closed?.should be_false
      DesktopKit::C.g_signal_emit_by_name(gesture, "pressed", 1, 2.0, 2.0)
      eventually { dialog.closed? }.should be_true
    end
  end

  it "replaces an open dialog" do
    app = TestApp.new
    run_steps(app) do
      app.keymap.bindings = [DesktopKit::Binding.new("ctrl+shift+t", DesktopKit::Action::NewTab.new)]
      window = app.new_window
      settle
      trigger(window, DesktopKit::Action::ShowShortcuts.new)
      first = shortcuts(window)
      trigger(window, DesktopKit::Action::ShowShortcuts.new)
      first.closed?.should be_true
      shortcuts(window).should_not be(first)
      shortcuts(window).closed?.should be_false
    end
  end
end
